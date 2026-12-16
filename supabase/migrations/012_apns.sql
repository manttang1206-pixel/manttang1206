-- 아이폰 알림(APNs) 열쇠 보관: 애플 개발자 계정의 .p8 키를 vault 'apns_key'에 저장
-- 값 형식: {"key_id":"ABC123DEFG","team_id":"XYZ987TEAM","p8":"-----BEGIN PRIVATE KEY-----...","bundle":"kr.co.manchelin.app","sandbox":false}
create or replace function public.store_apns_key(code text, k jsonb) returns text
language plpgsql security definer set search_path = public, vault as $$
declare h public.key_handoff; sid uuid;
begin
  delete from public.key_handoff x where x.created_at < now() - interval '30 minutes';
  select * into h from public.key_handoff x where x.code = store_apns_key.code;
  if h.code is null then raise exception 'invalid code'; end if;
  if coalesce(k->>'key_id','') !~ '^[A-Z0-9]{10}$' or coalesce(k->>'team_id','') !~ '^[A-Z0-9]{10}$'
     or position('PRIVATE KEY' in coalesce(k->>'p8','')) = 0 then raise exception 'not an APNs key'; end if;
  delete from public.key_handoff x where x.code = h.code;
  k := jsonb_build_object('key_id', k->>'key_id', 'team_id', k->>'team_id', 'p8', k->>'p8',
         'bundle', coalesce(k->>'bundle', 'kr.co.manchelin.app'), 'sandbox', coalesce((k->>'sandbox')::boolean, false));
  select id into sid from vault.secrets where name = 'apns_key';
  if sid is null then perform vault.create_secret(k::text, 'apns_key');
  else perform vault.update_secret(sid, k::text); end if;
  return 'ok';
end $$;
revoke all on function public.store_apns_key(text, jsonb) from public;
grant execute on function public.store_apns_key(text, jsonb) to anon, authenticated;

create or replace function public.apns_key() returns text
language sql stable security definer set search_path = public, vault as $$
  select decrypted_secret from vault.decrypted_secrets where name = 'apns_key';
$$;
revoke all on function public.apns_key() from public, anon, authenticated;
grant execute on function public.apns_key() to service_role;
