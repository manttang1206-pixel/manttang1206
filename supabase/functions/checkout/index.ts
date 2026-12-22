// 다른 방법으로 결제 (카카오페이·네이버페이·토스페이·일반 카드): 토스 결제창을 쓰는 한 번 결제
// 1) action:'create'  (로그인 필요)  → 서버가 금액을 계산해 '결제 대기' 주문을 만들고 orderId·금액을 돌려줘요
// 2) action:'confirm' (로그인 없어도 됨) → 토스에서 돌아온 paymentKey로 결제를 승인하고 혜택을 반영해요
//    아이폰 홈 화면 앱은 토스에서 돌아올 때 앱 밖(사파리 창)으로 와서 로그인 정보가 없을 수 있어요.
//    승인은 '서버에 있는 결제 대기 주문의 금액'과 토스가 준 paymentKey가 맞아야만 돼요.
import { createClient } from "npm:@supabase/supabase-js@2.45.4";

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type, x-region",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (b: unknown, s = 200) => new Response(JSON.stringify(b), { status: s, headers: { ...CORS, "Content-Type": "application/json" } });
const PRODUCT = "맨슐랭 전연령 1.2kg";

// 토스 심사용 계정의 주문은 테스트 키로 결제해요 (카드 계약 승인 전에도 심사 담당자가 카드 결제창을 볼 수 있게)
const REVIEWER = "65c597eb-e515-4ecf-bd48-35ee6cec6f69";

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  const url = Deno.env.get("SUPABASE_URL")!;
  const db = createClient(url, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
  try {
    const body = await req.json();

    if (body.action === "create") {
      const userClient = createClient(url, Deno.env.get("SUPABASE_ANON_KEY")!, { global: { headers: { Authorization: req.headers.get("Authorization") ?? "" } } });
      const { data: { user } } = await userClient.auth.getUser();
      if (!user) return json({ error: "로그인이 필요해요" }, 401);
      const qty = Math.trunc(Number(body.qty));
      if (!(qty >= 1 && qty <= 20)) return json({ error: "수량을 확인해 주세요" }, 400);
      const { data: cust } = await db.from("customers").select("name,phone,email,zip,addr,addr2").eq("id", user.id).maybeSingle();
      if (!cust) return json({ error: "회원 정보를 찾을 수 없어요" }, 400);
      const { data: q, error: qe } = await db.rpc("quote_for", { cid: user.id, qty, use_credit: !!body.useCredit });
      if (qe) return json({ error: qe.message }, 400);
      const discounts = { free: q.free, coupon: q.coupon, friend: q.friend, comeback: q.comeback, credit: q.credit, method: String(body.method || "CARD").slice(0, 20), ...(user.id === REVIEWER ? { test: true } : {}) };
      const ins = await db.from("orders").insert({
        customer_id: user.id, qty, unit_price: q.unit, shipping: q.ship, amount: q.amount, discounts, status: "pending",
        addr_snapshot: { name: cust.name, phone: cust.phone, zip: cust.zip, addr: cust.addr, addr2: cust.addr2 },
      }).select("id").single();
      if (ins.error) return json({ error: ins.error.message }, 500);
      // 쿠폰으로 0원이 되면 결제창 없이 바로 완료
      if (q.amount === 0) {
        await db.from("orders").update({ status: "paid" }).eq("id", ins.data.id);
        const { data: c } = await db.rpc("apply_paid_order", { oid: ins.data.id });
        return json({ orderId: ins.data.id, amount: 0, done: true, customer: c });
      }
      return json({ orderId: ins.data.id, amount: q.amount, orderName: `${PRODUCT} ${qty}봉`, customerName: cust.name, customerEmail: cust.email });
    }

    if (body.action === "confirm") {
      const { paymentKey, orderId } = body;
      const amount = Math.trunc(Number(body.amount));
      if (!paymentKey || !orderId) return json({ error: "잘못된 요청이에요" }, 400);
      const { data: o } = await db.from("orders").select("id,status,amount,qty,discounts").eq("id", orderId).maybeSingle();
      if (!o) return json({ error: "주문을 찾을 수 없어요" }, 404);
      if (o.status === "paid") {
        const { data: c } = await db.rpc("apply_paid_order", { oid: o.id });
        return json({ ok: true, already: true, order: { id: o.id, qty: o.qty, amount: o.amount }, customer: c });
      }
      if (o.status !== "pending") return json({ error: "이미 처리된 주문이에요" }, 400);
      if (o.amount !== amount) return json({ error: "결제 금액이 주문과 달라요" }, 400);
      const keyName = o.discounts?.test ? "TOSS_TEST_SECRET_KEY" : "TOSS_SECRET_KEY";
      const secret = Deno.env.get(keyName);
      if (!secret) return json({ error: "결제 설정이 아직 안 됐어요 (" + keyName + ")" }, 500);
      const r = await fetch("https://api.tosspayments.com/v1/payments/confirm", {
        method: "POST",
        headers: { Authorization: "Basic " + btoa(secret + ":"), "Content-Type": "application/json", "Idempotency-Key": "confirm-" + o.id },
        body: JSON.stringify({ paymentKey, orderId, amount }),
      });
      const t = await r.json();
      if (!r.ok || t.status !== "DONE") {
        await db.from("orders").update({ status: "canceled" }).eq("id", o.id);
        return json({ error: t.message || "결제 승인에 실패했어요", code: t.code }, 402);
      }
      await db.from("orders").update({ status: "paid", payment_key: paymentKey }).eq("id", o.id);
      const { data: c, error: ae } = await db.rpc("apply_paid_order", { oid: o.id });
      if (ae) return json({ error: ae.message }, 500);
      return json({ ok: true, order: { id: o.id, qty: o.qty, amount: o.amount }, customer: c, method: t.easyPay?.provider || t.method });
    }

    if (body.action === "abandon") {
      // 결제창에서 취소하고 돌아온 경우: 결제 대기 주문을 닫아요
      if (body.orderId) await db.from("orders").update({ status: "canceled" }).eq("id", body.orderId).eq("status", "pending");
      return json({ ok: true });
    }
    return json({ error: "잘못된 요청이에요" }, 400);
  } catch (e) {
    return json({ error: String((e as Error).message ?? e) }, 500);
  }
});
