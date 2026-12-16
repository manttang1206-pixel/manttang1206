-- 가입하지 않은 빈 익명 로그인 정리 (앱만 열고 가입 안 한 경우, 계정 옮기기 후 남은 빈 로그인) — 30일 지난 것
-- 그리고 7일 지난 미결제(pending) 주문은 '취소'로 정리해요
create or replace function public.cleanup_daily() returns json
language plpgsql security definer set search_path = public, auth as $$
declare a int; o int;
begin
  delete from auth.users u where u.is_anonymous and u.created_at < now() - interval '30 days'
    and not exists (select 1 from public.customers c where c.id = u.id);
  get diagnostics a = row_count;
  update public.orders set status = 'canceled', updated_at = now()
    where status = 'pending' and created_at < now() - interval '7 days';
  get diagnostics o = row_count;
  delete from public.transfer_codes where expires_at < now();
  delete from public.transfer_attempts where at < now() - interval '1 day';
  return json_build_object('anon_deleted', a, 'pending_canceled', o);
end $$;
revoke all on function public.cleanup_daily() from public, anon, authenticated;
select cron.unschedule('cleanup-daily') where exists (select 1 from cron.job where jobname = 'cleanup-daily');
select cron.schedule('cleanup-daily', '50 18 * * *', 'select public.cleanup_daily()');
