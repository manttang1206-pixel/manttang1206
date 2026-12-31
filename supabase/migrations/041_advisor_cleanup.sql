-- Supabase 보안 점검(advisor) 정리 (2026-12-31)
--  · 트리거 전용 함수는 직접 부를 일이 없어요 → 누구도 RPC로 못 부르게 (트리거는 그대로 동작)
--  · 앱은 늘 익명 로그인 뒤 부르니까(authenticated), 로그인 안 한 요청(anon)은 고객용 함수를 못 부르게
--    (is_admin은 표 보안 규칙 안에서 쓰여서 그대로 둬요)
--  · search_path가 고정 안 된 함수 2개 고정
do $$ declare f text; begin
  foreach f in array array['billing_reset_fail()','member_welcome_push()','reviews_guard()','trg_inquiry_answered()',
    'trg_order_shipped()','touch_updated_at()','order_paid_alert()','inquiry_owner_alert()','inquiry_guard()','client_logs_cap()'] loop
    if to_regprocedure('public.' || f) is not null then
      execute format('revoke all on function public.%s from public, anon, authenticated', f);
    end if;
  end loop;
  foreach f in array array['check_coupon(text)','claim_coupon(text)','claim_referral(text)','my_card()',
    'my_quote(integer,boolean)','my_referrals()','public_reviews(integer)'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;
alter function public.touch_updated_at() set search_path = public;
alter function public.norm_coupon(text) set search_path = public;
