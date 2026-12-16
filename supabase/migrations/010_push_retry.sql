-- register_push가 등록 성공 여부를 돌려줘요 (가입 직후 고객 행이 아직 없으면 false → 앱이 나중에 다시 시도)
drop function if exists public.register_push(text, text);
create function public.register_push(tok text, plat text) returns boolean
language plpgsql security definer set search_path = public as $$
declare first_time boolean;
begin
  if auth.uid() is null or not exists (select 1 from public.customers where id = auth.uid()) then return false; end if;
  if tok is null or length(tok) < 20 or length(tok) > 4096 then raise exception 'bad token'; end if;
  first_time := not exists (select 1 from public.push_tokens where token = tok and customer_id = auth.uid());
  insert into public.push_tokens(token, customer_id, platform, updated_at)
  values (tok, auth.uid(), case when plat in ('android','ios','web') then plat else 'android' end, now())
  on conflict (token) do update set customer_id = excluded.customer_id, platform = excluded.platform, updated_at = now();
  if first_time then
    perform public.push_send(auth.uid(), 'welcome', left(md5(tok), 12), '알림이 켜졌어요 🔔',
      '배송 출발, 정기배송 결제 예정, 사료가 떨어질 때 바로 알려드릴게요.', '');
  end if;
  return true;
end $$;
revoke all on function public.register_push(text, text) from public, anon;
grant execute on function public.register_push(text, text) to authenticated;
