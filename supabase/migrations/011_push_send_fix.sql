-- push_send: 매개변수 이름(kind 등)이 컬럼과 겹쳐서 생긴 오류 수정
CREATE OR REPLACE FUNCTION public.push_send(cid uuid, kind text, ref text, title text, body text, url text DEFAULT ''::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
#variable_conflict use_column
declare grp text := case push_send.kind when 'shipped' then 'delivery' when 'sub3' then 'sub' when 'runout5' then 'runout' when 'answer' then 'answer' else push_send.kind end;
begin
  if not exists (select 1 from public.push_tokens where customer_id = cid) then return; end if;
  if exists (select 1 from public.customers where id = cid and notify->>grp = 'false') then return; end if;
  insert into public.push_log(customer_id, kind, ref, title, body) values (cid, push_send.kind, coalesce(push_send.ref,''), push_send.title, push_send.body)
  on conflict (customer_id, kind, ref) do nothing;
  if not found then return; end if;
  perform net.http_post(
    url := 'https://ctmmbihxmbsjpecmxpal.supabase.co/functions/v1/push',
    headers := jsonb_build_object('Content-Type','application/json',
      'x-cron-secret',(select decrypted_secret from vault.decrypted_secrets where name='cron_secret')),
    body := jsonb_build_object('action','send','customerId',cid,'title',push_send.title,'body',push_send.body,'url',push_send.url),
    timeout_milliseconds := 20000);
end $function$
;
