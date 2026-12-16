-- 앱에서 생긴 오류·진단 기록 (고객 폰에서 무슨 일이 있었는지 확인용)
create table if not exists public.client_logs (
  id bigserial primary key,
  customer_id uuid default auth.uid(),
  kind text not null,
  msg text,
  ua text,
  created_at timestamptz not null default now()
);
create index if not exists client_logs_created_idx on public.client_logs(created_at desc);
alter table public.client_logs enable row level security;
drop policy if exists client_logs_insert on public.client_logs;
create policy client_logs_insert on public.client_logs for insert to authenticated with check (customer_id = auth.uid());
drop policy if exists client_logs_admin on public.client_logs;
create policy client_logs_admin on public.client_logs for select using (public.is_admin());
revoke all on public.client_logs from anon;
grant insert (kind, msg, ua) on public.client_logs to authenticated;
-- 30일 지난 기록은 매일 지워요
select cron.unschedule('client-logs-cleanup') where exists (select 1 from cron.job where jobname = 'client-logs-cleanup');
select cron.schedule('client-logs-cleanup', '40 18 * * *', $$ delete from public.client_logs where created_at < now() - interval '30 days' $$);
