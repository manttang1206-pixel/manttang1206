-- 회원 전용 오픈채팅 주소 + 참여코드: 3봉 회원에게만 서버에서 알려줘요 (앱 공개 파일에 두지 않음)
-- 바꿀 때: 아래 두 값을 고쳐서 다시 실행
create or replace function public.member_room() returns json
language plpgsql stable security definer set search_path = public as $$
begin
  if not exists (select 1 from public.customers where id = auth.uid() and stamps >= 3 and deleted_at is null) then
    return null;
  end if;
  return json_build_object('url', 'https://open.kakao.com/o/g232TP1i', 'code', '2222');
end $$;
revoke all on function public.member_room() from public, anon;
grant execute on function public.member_room() to authenticated;
