// 딸깍 결제: 서버가 금액을 계산하고(quote_for), 등록된 카드로 토스 자동결제를 한 뒤 혜택을 반영해요.
// 요청: { qty, useCredit, subscribe?: { weeks } }
// 필요한 비밀값: TOSS_SECRET_KEY
import { createClient } from "npm:@supabase/supabase-js@2.45.4";
const REVIEWER = "65c597eb-e515-4ecf-bd48-35ee6cec6f69"; // 토스 심사용 계정: 테스트 키로만 결제돼요

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...CORS, "Content-Type": "application/json" } });
const PRODUCT = "맨슐랭 전연령 1.2kg";

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  const url = Deno.env.get("SUPABASE_URL")!;
  const db = createClient(url, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
  let orderId: string | null = null;
  try {
    const userClient = createClient(url, Deno.env.get("SUPABASE_ANON_KEY")!, {
      global: { headers: { Authorization: req.headers.get("Authorization") ?? "" } },
    });
    const { data: { user } } = await userClient.auth.getUser();
    if (!user) return json({ error: "로그인이 필요해요" }, 401);
    const isTest = user.id === REVIEWER;
    const secret = Deno.env.get(isTest ? "TOSS_TEST_SECRET_KEY" : "TOSS_SECRET_KEY");
    if (!secret) return json({ error: "결제 설정이 아직 안 됐어요" }, 500);

    const body = await req.json();
    const qty = Math.trunc(Number(body.qty));
    if (!(qty >= 1 && qty <= 20)) return json({ error: "수량을 확인해 주세요" }, 400);
    const useCredit = !!body.useCredit;
    const weeks = body.subscribe ? Math.trunc(Number(body.subscribe.weeks)) : 0;
    if (body.subscribe && !(weeks >= 1 && weeks <= 16)) return json({ error: "배송 주기를 확인해 주세요" }, 400);

    // 연속 클릭 막기: 1분 안에 처리 중인 주문이 있으면 거절
    const since = new Date(Date.now() - 60_000).toISOString();
    const busy = await db.from("orders").select("id").eq("customer_id", user.id).eq("status", "pending").gte("created_at", since).limit(1);
    if (busy.data?.length) return json({ error: "결제를 처리하고 있어요. 잠시만 기다려 주세요" }, 409);

    const [{ data: cust }, { data: bill }] = await Promise.all([
      db.from("customers").select("name,phone,email,zip,addr,addr2").eq("id", user.id).single(),
      db.from("billing").select("billing_key,customer_key").eq("customer_id", user.id).maybeSingle(),
    ]);
    if (!cust) return json({ error: "회원 정보를 찾을 수 없어요" }, 400);
    if (!bill) return json({ error: "카드를 먼저 등록해 주세요", code: "NO_CARD" }, 400);

    const { data: q, error: qe } = await db.rpc("quote_for", { cid: user.id, qty, use_credit: useCredit });
    if (qe) return json({ error: qe.message }, 400);

    const discounts = { free: q.free, coupon: q.coupon, friend: q.friend, comeback: q.comeback, credit: q.credit, method: "SAVED_CARD", ...(isTest ? { test: true } : {}) };
    const ins = await db.from("orders").insert({
      customer_id: user.id, qty, unit_price: q.unit, shipping: q.ship, amount: q.amount, discounts,
      is_subscription: weeks > 0, status: "pending",
      addr_snapshot: { name: cust.name, phone: cust.phone, zip: cust.zip, addr: cust.addr, addr2: cust.addr2 },
    }).select("id").single();
    if (ins.error) return json({ error: ins.error.message }, 500);
    orderId = ins.data.id;

    let paymentKey: string | null = null;
    if (q.amount > 0) {
      const r = await fetch("https://api.tosspayments.com/v1/billing/" + encodeURIComponent(bill.billing_key), {
        method: "POST",
        headers: { Authorization: "Basic " + btoa(secret + ":"), "Content-Type": "application/json", "Idempotency-Key": orderId },
        body: JSON.stringify({
          customerKey: bill.customer_key, amount: q.amount, orderId,
          orderName: `${PRODUCT} ${qty}봉`, customerName: cust.name, customerEmail: cust.email || undefined,
        }),
      });
      const t = await r.json();
      if (!r.ok || t.status !== "DONE") {
        await db.from("orders").update({ status: "canceled" }).eq("id", orderId);
        return json({ error: t.message || "결제에 실패했어요", code: t.code }, 402);
      }
      paymentKey = t.paymentKey;
    }

    await db.from("orders").update({ status: "paid", payment_key: paymentKey }).eq("id", orderId);
    const { data: c, error: ae } = await db.rpc("apply_paid_order", { oid: orderId });
    if (ae) return json({ error: ae.message }, 500);

    let subscription = null;
    if (weeks > 0) {
      const next = new Date(Date.now() + (weeks * 7 + 1) * 86400_000).toISOString().slice(0, 10);
      const s = await db.from("subscriptions").upsert({ customer_id: user.id, weeks, qty, next_at: next, active: true, last_charged_at: new Date().toISOString(), fail_count: 0 }).select().single();
      subscription = s.data;
    }
    return json({ order: { id: orderId, qty, amount: q.amount, discounts }, customer: c, subscription });
  } catch (e) {
    if (orderId) await db.from("orders").update({ status: "canceled" }).eq("id", orderId);
    return json({ error: String((e as Error).message ?? e) }, 500);
  }
});
