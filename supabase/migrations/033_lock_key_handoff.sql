-- =====================================================================
-- 알림 키 넘겨받기 함수 잠그기 (2026-12-31)
--  FCM·APNs 키는 이미 금고(vault)에 들어가 있어요. 넘겨받기용 함수는 1회용 코드가 있어야만 동작하지만,
--  코드가 없을 때도 누구나 부를 수 있게 열려 있을 필요가 없어서 닫아 둬요. (다시 넘겨받을 때만 잠깐 열기)
-- =====================================================================
revoke all on function public.store_fcm_key(text, jsonb) from public, anon, authenticated;
revoke all on function public.store_apns_key(text, jsonb) from public, anon, authenticated;
