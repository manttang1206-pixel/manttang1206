// 계정 옮기기 (폰 변경·앱 재설치)
//  create : 로그인한 고객 → 자기 계정 코드(30분) / 관리자 + customerId → 그 고객 코드(24시간)
//  redeem : 누구나 code 입력 → 그 계정으로 로그인할 수 있는 1회용 토큰(token_hash)을 돌려줘요
//           앱은 sb.auth.verifyOtp({ token_hash, type: 'magiclink' }) 로 로그인해요 (이메일은 보내지 않아요)
import { createClient } from "npm:@supabase/supabase-js@2.45.4";

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type, x-region",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (b: unknown, s = 200) => new Response(JSON.stringify(b), { status: s, headers: { ...CORS, "Content-Type": "application/json" } });
const ABC = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"; // 헷갈리는 0·O·1·I 제외
const newCode = () => { const b = crypto.getRandomValues(new Uint8Array(8)); return Array.from(b, (x) => ABC[x % 32]).join(""); };

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  try {
    const url = Deno.env.get("SUPABASE_URL")!;
    const db = createClient(url, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false } });
    const b = await req.json().catch(() => ({}));

    if (b.action === "create") {
      const uc = createClient(url, Deno.env.get("SUPABASE_ANON_KEY")!, { global: { headers: { Authorization: req.headers.get("Authorization") ?? "" } } });
      const { data: { user } } = await uc.auth.getUser();
      if (!user) return json({ error: "로그인이 필요해요" }, 401);
      let cid = user.id, by = "self", hours = 0.5;
      if (b.customerId && b.customerId !== user.id) {
        const { data: a } = await db.from("admins").select("user_id").eq("user_id", user.id).maybeSingle();
        if (!a) return json({ error: "권한이 없어요" }, 403);
        cid = b.customerId; by = "admin"; hours = 24;
      }
      const { data: c } = await db.from("customers").select("id").eq("id", cid).is("deleted_at", null).maybeSingle();
      if (!c) return json({ error: "가입 정보가 없어요" }, 404);
      await db.from("transfer_codes").delete().eq("customer_id", cid); // 이전 코드는 무효
      const code = newCode(), expires = new Date(Date.now() + hours * 3600e3).toISOString();
      const { error } = await db.from("transfer_codes").insert({ code, customer_id: cid, created_by: by, expires_at: expires });
      if (error) throw error;
      return json({ code, expiresAt: expires });
    }

    // 관리자: 고객이 앱 없이(전화·카톡·이메일) 탈퇴를 요청했을 때, 앱의 [회원 탈퇴]와 똑같이 지워요
    if (b.action === "erase") {
      const uc = createClient(url, Deno.env.get("SUPABASE_ANON_KEY")!, { global: { headers: { Authorization: req.headers.get("Authorization") ?? "" } } });
      const { data: { user } } = await uc.auth.getUser();
      if (!user) return json({ error: "로그인이 필요해요" }, 401);
      const { data: a } = await db.from("admins").select("user_id").eq("user_id", user.id).maybeSingle();
      if (!a) return json({ error: "권한이 없어요" }, 403);
      const cid = String(b.customerId || "");
      if (!cid || cid === user.id) return json({ error: "지울 고객을 확인해 주세요" }, 400);
      const { data: isAdmin } = await db.from("admins").select("user_id").eq("user_id", cid).maybeSingle();
      if (isAdmin) return json({ error: "관리자 계정은 지울 수 없어요" }, 400);
      const { data: c } = await db.from("customers").select("id").eq("id", cid).is("deleted_at", null).maybeSingle();
      if (!c) return json({ error: "이미 탈퇴했거나 없는 고객이에요" }, 404);
      // 사진 파일(아이 사진·완밥 사진)부터 지우고 → 표 정리
      for (const bucket of ["pet-photos", "bowls", "inquiry-photos", "review-photos"]) {
        try {
          const { data: L } = await db.storage.from(bucket).list(cid, { limit: 1000 });
          if (L && L.length) await db.storage.from(bucket).remove(L.map((f) => cid + "/" + f.name));
        } catch (_) { /* 사진이 없으면 넘어가요 */ }
      }
      const { error } = await db.rpc("erase_customer", { cid });
      if (error) throw error;
      return json({ ok: true });
    }

    if (b.action === "redeem") {
      const ip = (req.headers.get("x-forwarded-for") || "").split(",")[0].trim() || "unknown";
      const since = new Date(Date.now() - 3600e3).toISOString();
      const { count } = await db.from("transfer_attempts").select("ip", { count: "exact", head: true }).eq("ip", ip).gte("at", since);
      if ((count ?? 0) >= 10) return json({ error: "잠시 후 다시 시도해 주세요 (1시간에 10번까지)" }, 429);
      const code = String(b.code || "").toUpperCase().replace(/[^A-Z0-9]/g, "");
      const { data: t } = await db.from("transfer_codes").select("*").eq("code", code).maybeSingle();
      if (!t || new Date(t.expires_at) < new Date()) {
        await db.from("transfer_attempts").insert({ ip });
        return json({ error: "코드가 맞지 않거나 시간이 지났어요" }, 400);
      }
      await db.from("transfer_codes").delete().eq("code", code); // 1번만
      // 익명 계정에 로그인용 내부 주소를 붙여요 (메일은 보내지 않아요)
      const { data: u, error: ue } = await db.auth.admin.getUserById(t.customer_id);
      if (ue || !u.user) throw new Error("계정을 찾을 수 없어요");
      let email = u.user.email;
      if (!email) {
        email = `u-${t.customer_id}@account.manchelin.co.kr`;
        const { error: e2 } = await db.auth.admin.updateUserById(t.customer_id, { email, email_confirm: true });
        if (e2) throw e2;
      }
      const { data: l, error: le } = await db.auth.admin.generateLink({ type: "magiclink", email });
      if (le) throw le;
      return json({ tokenHash: l.properties.hashed_token });
    }
    return json({ error: "알 수 없는 요청이에요" }, 400);
  } catch (e) {
    return json({ error: String((e as Error).message ?? e) }, 500);
  }
});
