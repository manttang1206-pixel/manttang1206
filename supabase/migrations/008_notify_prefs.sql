-- 알림 종류별 켜기/끄기 (설정 화면)
alter table public.customers add column if not exists notify jsonb not null default '{}'::jsonb;
grant update (notify) on public.customers to authenticated;
grant insert (notify) on public.customers to authenticated;

create or replace function public.push_send(cid uuid, kind text, ref text, title text, body text, url text default '')
returns void language plpgsql security definer set search_path = public as $$
declare grp text := case kind when 'shipped' then 'delivery' when 'sub3' then 'sub' when 'runout5' then 'runout' when 'answer' then 'answer' else kind end;
begin
  if not exists (select 1 from public.push_tokens where customer_id = cid) then return; end if;
  if exists (select 1 from public.customers where id = cid and notify->>grp = 'false') then return; end if;
  insert into public.push_log(customer_id, kind, ref, title, body) values (cid, kind, coalesce(ref,''), title, body)
  on conflict (customer_id, kind, ref) do nothing;
  if not found then return; end if;
  perform net.http_post(
    url := 'https://ctmmbihxmbsjpecmxpal.supabase.co/functions/v1/push',
    headers := jsonb_build_object('Content-Type','application/json',
      'x-cron-secret',(select decrypted_secret from vault.decrypted_secrets where name='cron_secret')),
    body := jsonb_build_object('action','send','customerId',cid,'title',title,'body',body,'url',url),
    timeout_milliseconds := 20000);
end $$;
revoke all on function public.push_send(uuid, text, text, text, text, text) from public, anon, authenticated;
