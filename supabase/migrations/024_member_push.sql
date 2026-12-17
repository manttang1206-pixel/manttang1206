-- 3봉을 채워 회원이 되는 순간 축하 알림 (한 사람당 한 번). 참여코드는 알림에 넣지 않고 앱에서 보여줘요.
create or replace function public.member_welcome_push() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if coalesce(old.stamps, 0) < 3 and new.stamps >= 3 then
    perform public.push_send(new.id, 'member', 'welcome', '🎉 맨슐랭 회원이 되었어요',
      '회원가와 10봉 1봉 무료가 열렸어요. 회원 전용 단톡방 참여코드도 앱에서 확인하세요', '?open=member');
  end if;
  return new;
end $$;
drop trigger if exists member_welcome_push on public.customers;
create trigger member_welcome_push after update of stamps on public.customers
  for each row execute function public.member_welcome_push();
