-- 폰이 처음 알림에 등록되면 "알림이 켜졌어요" 알림을 한 번 보내요 (연결 확인용)
create or replace function public.register_push(tok text, plat text) returns void
language plpgsql security definer set search_path = public as $$
declare first_time boolean;
begin
  if auth.uid() is null or not exists (select 1 from public.customers where id = auth.uid()) then return; end if;
  if tok is null or length(tok) < 20 or length(tok) > 4096 then raise exception 'bad token'; end if;
  first_time := not exists (select 1 from public.push_tokens where token = tok and customer_id = auth.uid());
  insert into public.push_tokens(token, customer_id, platform, updated_at)
  values (tok, auth.uid(), case when plat in ('android','ios','web') then plat else 'android' end, now())
  on conflict (token) do update set customer_id = excluded.customer_id, platform = excluded.platform, updated_at = now();
  if first_time then
    perform public.push_send(auth.uid(), 'welcome', left(md5(tok), 12), '알림이 켜졌어요 🔔',
      '배송 출발, 정기배송 결제 예정, 사료가 떨어질 때 바로 알려드릴게요.', '');
  end if;
end $$;
revoke all on function public.register_push(text, text) from public, anon;
grant execute on function public.register_push(text, text) to authenticated;
