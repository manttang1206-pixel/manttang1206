// 고객 셀프서비스: 배송 전 주문 취소, 영수증 보기
// 요청: { action: 'cancel' | 'receipt', orderId }  (고객 로그인 필요)
import { createClient } from "npm:@supabase/supabase-js@2.45.4";

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type, x-region",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (b: unknown, s = 200) => new Response(JSON.stringify(b), { status: s, headers: { ...CORS, "Content-Type": "application/json" } });
const toss = (path: string, init: RequestInit = {}, test = false) => {
  const keyName = test ? "TOSS_TEST_SECRET_KEY" : "TOSS_SECRET_KEY"; // 심사용 계정 주문은 테스트 키
  const secret = Deno.env.get(keyName);
  if (!secret) throw new Error(keyName + "가 없어요");
  return fetch("https://api.tosspayments.com/v1/" + path, {
    ...init,
    headers: { Authorization: "Basic " + btoa(secret + ":"), "Content-Type": "application/json", ...(init.headers || {}) },
  });
};

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  try {
    const url = Deno.env.get("SUPABASE_URL")!;
    const db = createClient(url, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
    const userClient = createClient(url, Deno.env.get("SUPABASE_ANON_KEY")!, { global: { headers: { Authorization: req.headers.get("Authorization") ?? "" } } });
    const { data: { user } } = await userClient.auth.getUser();
    if (!user) return json({ error: "로그인이 필요해요" }, 401);

    const { action, orderId } = await req.json();
    const { data: o } = await db.from("orders").select("id,customer_id,status,payment_key,amount,discounts")
      .eq("id", orderId).eq("customer_id", user.id).maybeSingle();
    if (!o) return json({ error: "주문을 찾을 수 없어요" }, 404);

    if (action === "receipt") {
      if (!o.payment_key) return json({ error: "영수증이 없는 주문이에요 (0원 결제)" }, 400);
      const r = await toss("payments/" + encodeURIComponent(o.payment_key), {}, !!o.discounts?.test);
      const t = await r.json();
      if (!r.ok) return json({ error: t.message || "영수증을 불러오지 못했어요" }, 400);
      return json({ url: t.receipt?.url || null });
    }

    if (action === "cancel") {
      if (o.status === "refunded") return json({ ok: true, already: true });
      // 상품 준비가 시작되기 전(결제 완료 상태)까지만 고객이 직접 취소할 수 있어요
      if (o.status !== "paid") return json({ error: "이미 상품을 준비하고 있어서 바로 취소할 수 없어요. 고객센터로 문의해 주세요" }, 400);
      const why = "고객 취소 (배송 전)";
      if (o.payment_key && o.amount > 0) {
        const r = await toss("payments/" + encodeURIComponent(o.payment_key) + "/cancel", {
          method: "POST", headers: { "Idempotency-Key": "cancel-" + o.id }, body: JSON.stringify({ cancelReason: why }),
        }, !!o.discounts?.test);
        const t = await r.json();
        if (!r.ok && t.code !== "ALREADY_CANCELED_PAYMENT") return json({ error: t.message || "결제 취소에 실패했어요" }, 400);
      }
      const { error } = await db.rpc("revert_order", { oid: o.id, reason: why });
      if (error) return json({ error: error.message }, 500);
      const { data: c } = await db.from("customers").select("stamps,tickets,credit,free_bags,first_order_at").eq("id", user.id).maybeSingle();
      return json({ ok: true, customer: c });
    }
    return json({ error: "알 수 없는 요청이에요" }, 400);
  } catch (e) {
    return json({ error: String((e as Error).message ?? e) }, 500);
  }
});
