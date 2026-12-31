-- =====================================================================
-- 지우기 권한 정리 (2026-12-31)
--  · 고객이 앱 밖에서(REST로) 자기 customers 줄을 통째로 지우면 주문·결제 기록(전자상거래법 5년 보관)까지
--    연쇄로 지워질 수 있었어요 → customers 직접 지우기 막기. 탈퇴는 delete_my_account()(이름만 지우고 주문 기록 보존)로만.
--  · 앱이 쓰지 않는 TRUNCATE 권한(행 단위 보호를 거치지 않음)은 로그인 여부와 상관없이 전부 회수.
--  · 지우기 정책이 없는 표(주문·문의·알림 기록 등)의 DELETE 권한도 회수해 이중으로 막기.
--    (앱이 실제로 지우는 표: pets, bowl_posts, reviews(관리자) — 그대로)
-- =====================================================================
revoke delete, truncate on public.customers from anon, authenticated;
revoke truncate on all tables in schema public from anon, authenticated;
revoke delete on public.orders, public.inquiries, public.push_log, public.referrals, public.admins,
  public.dormant_reasons, public.client_logs from anon, authenticated;
revoke delete on public.pets, public.pet_weights, public.subscriptions from anon;
