// 카드 등록 완료: 토스가 준 authKey로 자동결제 열쇠(빌링키)를 발급받아 서버에만 저장해요.
// 필요한 비밀값: TOSS_SECRET_KEY (Supabase → Edge Functions → Secrets)
import { createClient } from "npm:@supabase/supabase-js@2.45.4";
const REVIEWER = "65c597eb-e515-4ecf-bd48-35ee6cec6f69"; // 토스 심사용 계정: 테스트 키로만 결제돼요

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...CORS, "Content-Type": "application/json" } });

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  try {
    const url = Deno.env.get("SUPABASE_URL")!;
    const anon = Deno.env.get("SUPABASE_ANON_KEY")!;
    const service = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
    const db = createClient(url, service);
    const { authKey, customerKey } = await req.json();
    if (!authKey || !customerKey) return json({ error: "잘못된 요청이에요" }, 400);
    const keyName = customerKey === REVIEWER ? "TOSS_TEST_SECRET_KEY" : "TOSS_SECRET_KEY";
    const secret = Deno.env.get(keyName);
    if (!secret) return json({ error: "결제 설정이 아직 안 됐어요 (" + keyName + ")" }, 500);
    // 아이폰 홈 화면 앱은 토스에서 돌아올 때 앱 밖(사파리 창)으로 와서 로그인 정보가 없어요.
    // customerKey(=고객 id)로 회원을 찾고, 토스가 그 고객용으로 발급한 authKey로 확인해요.
    const userClient = createClient(url, anon, { global: { headers: { Authorization: req.headers.get("Authorization") ?? "" } } });
    const { data: { user } } = await userClient.auth.getUser();
    if (!(user && user.id === customerKey)) {
      const { data: c } = await db.from("customers").select("id").eq("id", customerKey).maybeSingle();
      if (!c) return json({ error: "회원 정보를 찾을 수 없어요" }, 400);
    }

    const r = await fetch("https://api.tosspayments.com/v1/billing/authorizations/issue", {
      method: "POST",
      headers: { Authorization: "Basic " + btoa(secret + ":"), "Content-Type": "application/json" },
      body: JSON.stringify({ authKey, customerKey }),
    });
    const t = await r.json();
    if (!r.ok) return json({ error: t.message || "카드 등록에 실패했어요", code: t.code }, 400);

    const card = { company: t.cardCompany ?? t.card?.issuerCode ?? null, number: t.cardNumber ?? t.card?.number ?? null };
    const up = await db.from("billing").upsert({
      customer_id: customerKey, customer_key: customerKey, billing_key: t.billingKey,
      card_company: card.company, card_number: card.number, updated_at: new Date().toISOString(),
    });
    if (up.error) return json({ error: up.error.message }, 500);
    return json({ card_company: card.company, card_number: card.number });
  } catch (e) {
    return json({ error: String((e as Error).message ?? e) }, 500);
  }
});
