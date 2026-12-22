// 관리자 환불: 토스 결제 취소 → 주문 상태 '환불' → 혜택 되돌리기
// 요청: { orderId, reason }  (관리자 로그인 필요)
import { createClient } from "npm:@supabase/supabase-js@2.45.4";

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type, x-region",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (b: unknown, s = 200) => new Response(JSON.stringify(b), { status: s, headers: { ...CORS, "Content-Type": "application/json" } });

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  try {
    const url = Deno.env.get("SUPABASE_URL")!;
    const db = createClient(url, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
    const userClient = createClient(url, Deno.env.get("SUPABASE_ANON_KEY")!, { global: { headers: { Authorization: req.headers.get("Authorization") ?? "" } } });
    const { data: { user } } = await userClient.auth.getUser();
    if (!user) return json({ error: "로그인이 필요해요" }, 401);
    const { data: admin } = await db.from("admins").select("user_id").eq("user_id", user.id).maybeSingle();
    if (!admin) return json({ error: "관리자만 환불할 수 있어요" }, 403);

    const { orderId, reason } = await req.json();
    const why = String(reason || "고객 요청").slice(0, 200);
    const { data: o } = await db.from("orders").select("id,status,payment_key,amount,discounts").eq("id", orderId).maybeSingle();
    if (!o) return json({ error: "주문을 찾을 수 없어요" }, 404);
    if (o.status === "refunded") return json({ ok: true, already: true });
    if (!["paid", "preparing", "shipped", "delivered"].includes(o.status)) return json({ error: "결제된 주문만 환불할 수 있어요" }, 400);

    if (o.payment_key && o.amount > 0) {
      const keyName = o.discounts?.test ? "TOSS_TEST_SECRET_KEY" : "TOSS_SECRET_KEY"; // 심사용 계정 주문은 테스트 키
      const secret = Deno.env.get(keyName);
      if (!secret) return json({ error: keyName + "가 없어요" }, 500);
      const r = await fetch(`https://api.tosspayments.com/v1/payments/${encodeURIComponent(o.payment_key)}/cancel`, {
        method: "POST",
        headers: { Authorization: "Basic " + btoa(secret + ":"), "Content-Type": "application/json", "Idempotency-Key": "refund-" + o.id },
        body: JSON.stringify({ cancelReason: why }),
      });
      const t = await r.json();
      // 이미 취소된 결제면 그대로 진행
      if (!r.ok && t.code !== "ALREADY_CANCELED_PAYMENT") return json({ error: t.message || "결제 취소에 실패했어요", code: t.code }, 400);
    }
    const { error } = await db.rpc("revert_order", { oid: o.id, reason: why });
    if (error) return json({ error: error.message }, 500);
    return json({ ok: true });
  } catch (e) {
    return json({ error: String((e as Error).message ?? e) }, 500);
  }
});
