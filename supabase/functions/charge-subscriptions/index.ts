// 정기배송 자동결제: 매일 아침 한 번 실행돼요 (pg_cron이 호출).
// 다음 배송일(next_at)이 오늘이거나 지난 정기배송을 등록 카드로 결제하고, 다음 날짜로 넘겨요.
// 실패하면 fail_count를 올리고 다음 날 다시 시도, 3번 연속 실패하면 정기배송을 멈춰요.
// 필요한 비밀값: TOSS_SECRET_KEY, CRON_SECRET (호출 확인용)
import { createClient } from "npm:@supabase/supabase-js@2.45.4";
const REVIEWER = "65c597eb-e515-4ecf-bd48-35ee6cec6f69"; // 토스 심사용 계정: 테스트 키로만 결제돼요

const PRODUCT = "맨슐랭 전연령 1.2kg";
const json = (b: unknown, s = 200) => new Response(JSON.stringify(b), { status: s, headers: { "Content-Type": "application/json" } });

Deno.serve(async (req) => {
  if (req.headers.get("x-cron-secret") !== Deno.env.get("CRON_SECRET")) return json({ error: "forbidden" }, 403);
  const secret = Deno.env.get("TOSS_SECRET_KEY");
  if (!secret) return json({ error: "TOSS_SECRET_KEY missing" }, 500);
  const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);

  // 한국 날짜 기준 오늘
  const today = new Date(Date.now() + 9 * 3600_000).toISOString().slice(0, 10);
  const { data: due, error } = await db.from("subscriptions").select("customer_id,weeks,qty,next_at,fail_count")
    .eq("active", true).lte("next_at", today).limit(200);
  if (error) return json({ error: error.message }, 500);

  const results: unknown[] = [];
  for (const s of due ?? []) {
    let orderId: string | null = null;
    try {
      // 오늘 이미 결제한 정기배송이면 건너뛰기
      const dayStart = today + "T00:00:00+09:00";
      const dup = await db.from("orders").select("id").eq("customer_id", s.customer_id).eq("is_subscription", true)
        .in("status", ["pending", "paid", "preparing", "shipped", "delivered"]).gte("created_at", dayStart).limit(1);
      if (dup.data?.length) { results.push({ customer: s.customer_id, skipped: "already charged today" }); continue; }

      const [{ data: cust }, { data: bill }] = await Promise.all([
        db.from("customers").select("name,phone,email,zip,addr,addr2").eq("id", s.customer_id).single(),
        db.from("billing").select("billing_key,customer_key").eq("customer_id", s.customer_id).maybeSingle(),
      ]);
      if (!cust || !bill) throw new Error(!bill ? "등록된 카드가 없어요" : "회원 정보 없음");

      // 정기배송은 초대 쿠폰을 자동으로 쓰지 않아요 (고객이 직접 고르게)
      const { data: q, error: qe } = await db.rpc("quote_for", { cid: s.customer_id, qty: s.qty, use_credit: false });
      if (qe) throw new Error(qe.message);
      const discounts = { free: q.free, coupon: q.coupon, friend: q.friend, comeback: q.comeback, credit: q.credit, method: "SUBSCRIPTION", ...(s.customer_id === REVIEWER ? { test: true } : {}) };
      const ins = await db.from("orders").insert({
        customer_id: s.customer_id, qty: s.qty, unit_price: q.unit, shipping: q.ship, amount: q.amount, discounts,
        is_subscription: true, status: "pending",
        addr_snapshot: { name: cust.name, phone: cust.phone, zip: cust.zip, addr: cust.addr, addr2: cust.addr2 },
      }).select("id").single();
      if (ins.error) throw new Error(ins.error.message);
      orderId = ins.data.id;

      let paymentKey: string | null = null;
      if (q.amount > 0) {
        const r = await fetch("https://api.tosspayments.com/v1/billing/" + encodeURIComponent(bill.billing_key), {
          method: "POST",
          headers: { Authorization: "Basic " + btoa((s.customer_id === REVIEWER ? (Deno.env.get("TOSS_TEST_SECRET_KEY") ?? secret) : secret) + ":"), "Content-Type": "application/json", "Idempotency-Key": orderId! },
          body: JSON.stringify({ customerKey: bill.customer_key, amount: q.amount, orderId, orderName: `${PRODUCT} ${s.qty}봉 (정기배송)`, customerName: cust.name }),
        });
        const t = await r.json();
        if (!r.ok || t.status !== "DONE") throw new Error(t.message || "결제 실패");
        paymentKey = t.paymentKey;
      }
      await db.from("orders").update({ status: "paid", payment_key: paymentKey }).eq("id", orderId);
      await db.rpc("apply_paid_order", { oid: orderId });

      const next = new Date(new Date(s.next_at + "T00:00:00Z").getTime() + s.weeks * 7 * 86400_000);
      // 밀린 경우(앱을 오래 안 켜서 지난 날짜) 오늘 기준으로 다시 잡아요
      const base = next.toISOString().slice(0, 10) <= today ? new Date(new Date(today + "T00:00:00Z").getTime() + s.weeks * 7 * 86400_000) : next;
      await db.from("subscriptions").update({ next_at: base.toISOString().slice(0, 10), last_charged_at: new Date().toISOString(), fail_count: 0 }).eq("customer_id", s.customer_id);
      results.push({ customer: s.customer_id, charged: q.amount, order: orderId });
      // 고객 알림 (설정에서 '정기배송 결제 알림'을 끄면 안 가요)
      await db.rpc("push_send", { cid: s.customer_id, kind: "sub", ref: "paid-" + orderId, title: "정기배송 결제 완료",
        body: `${s.qty}봉 · ${q.amount.toLocaleString("ko-KR")}원 결제했어요. 보통 1~2일 안에 출발해요`, url: "?open=order&id=" + orderId });
    } catch (e) {
      if (orderId) await db.from("orders").update({ status: "canceled" }).eq("id", orderId);
      const fails = (s.fail_count ?? 0) + 1;
      await db.from("subscriptions").update({ fail_count: fails, active: fails < 3 }).eq("customer_id", s.customer_id);
      results.push({ customer: s.customer_id, failed: String((e as Error).message ?? e), fail_count: fails, stopped: fails >= 3 });
      // 결제 실패는 꼭 알려요 (알림 설정과 상관없이 · 하루 한 번)
      await db.rpc("push_send", { cid: s.customer_id, kind: "billfail", ref: today,
        title: fails >= 3 ? "정기배송을 잠시 멈췄어요" : "정기배송 결제가 안 됐어요",
        body: fails >= 3 ? "3번 연속 결제가 안 됐어요. 카드를 바꾸고 정기배송을 다시 켜 주세요"
          : `카드 한도나 유효기간을 확인해 주세요. 내일 아침에 다시 결제해요 (${fails}/3)`,
        url: "?open=pay" }).then(() => {}, () => {});
    }
  }
  return json({ date: today, due: due?.length ?? 0, results });
});
