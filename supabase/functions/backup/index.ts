// 주간 데이터 백업: 주요 표를 JSON(gzip)으로 묶어 비공개 저장소 'backups'에 보관해요 (최근 12개 유지)
// 호출: DB 예약 작업(x-cron-secret)만
import { createClient } from "npm:@supabase/supabase-js@2.45.4";

// 비밀값(key_handoff)·단톡방 정보(member_room_info)·잠깐 쓰는 표(transfer_*)·진단 기록(client_logs)은 일부러 빼요
const TABLES = ["customers", "pets", "pet_weights", "orders", "subscriptions", "billing", "referrals",
  "inquiries", "dormant_reasons", "push_tokens", "push_log", "admins", "owner_alert",
  "reviews", "coupon_codes", "bowl_posts", "bowl_cheers", "bowl_reports", "bowl_blocks", "bowl_slots"];
const KEEP = 12;
const json = (b: unknown, s = 200) => new Response(JSON.stringify(b), { status: s, headers: { "Content-Type": "application/json" } });

Deno.serve(async (req) => {
  try {
    const secret = Deno.env.get("CRON_SECRET");
    if (!secret || req.headers.get("x-cron-secret") !== secret) return json({ error: "권한이 없어요" }, 403);
    const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);

    const out: Record<string, unknown[]> = {};
    const counts: Record<string, number> = {};
    for (const t of TABLES) {
      const rows: unknown[] = [];
      for (let from = 0; ; from += 1000) {
        const { data, error } = await db.from(t).select("*").range(from, from + 999);
        if (error) throw new Error(t + ": " + error.message);
        rows.push(...(data || []));
        if (!data || data.length < 1000) break;
      }
      out[t] = rows; counts[t] = rows.length;
    }
    const body = JSON.stringify({ created_at: new Date().toISOString(), counts, tables: out });
    const gz = await new Response(new Blob([body]).stream().pipeThrough(new CompressionStream("gzip"))).arrayBuffer();

    await db.storage.createBucket("backups", { public: false }).catch(() => {});
    const name = new Date().toISOString().slice(0, 16).replace(/[:T]/g, "-") + ".json.gz";
    const { error: ue } = await db.storage.from("backups").upload(name, gz, { contentType: "application/gzip", upsert: true });
    if (ue) throw new Error("저장 실패: " + ue.message);

    // 오래된 백업 정리
    const { data: list } = await db.storage.from("backups").list("", { limit: 100, sortBy: { column: "name", order: "desc" } });
    const old = (list || []).filter((f) => f.name.endsWith(".json.gz")).slice(KEEP).map((f) => f.name);
    if (old.length) await db.storage.from("backups").remove(old);

    return json({ ok: true, file: name, bytes: gz.byteLength, counts, removed: old.length });
  } catch (e) {
    return json({ error: String((e as Error).message ?? e) }, 500);
  }
});
