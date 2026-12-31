-- 앱 진단 기록(client_logs) 넘침 방지 (2026-12-31)
--  · 앱은 한 번 열 때 최대 30개만 보내지만, 서버엔 제한이 없어서 한 계정이 직접 수백만 건을 넣어 DB를 채울 수 있었음
--  · 한 계정 24시간 300건까지만 저장하고 넘치는 건 조용히 버려요 (오류 없이 → 앱 동작엔 영향 없음)
create index if not exists client_logs_cust_idx on public.client_logs (customer_id, created_at desc);
create or replace function public.client_logs_cap() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if (select count(*) from public.client_logs where customer_id = new.customer_id and created_at > now() - interval '24 hours') >= 300 then
    return null;
  end if;
  new.kind := left(coalesce(new.kind, ''), 40);
  new.msg := left(coalesce(new.msg, ''), 1000);
  new.ua := left(coalesce(new.ua, ''), 200);
  return new;
end $$;
revoke all on function public.client_logs_cap() from public, anon, authenticated;
drop trigger if exists client_logs_cap on public.client_logs;
create trigger client_logs_cap before insert on public.client_logs for each row execute function public.client_logs_cap();
