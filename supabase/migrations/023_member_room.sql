-- 회원 전용 오픈채팅 주소 + 참여코드: 3봉 회원에게만 서버에서 알려줘요
-- 값은 이 파일(공개 저장소)에 적지 않고 DB 표 member_room_info 에만 둬요.
-- 바꿀 때 (Supabase SQL 편집기): update public.member_room_info set url='https://open.kakao.com/o/…', code='새코드';
create table if not exists public.member_room_info (
  id int primary key default 1 check (id = 1),
  url text not null,
  code text not null
);
alter table public.member_room_info enable row level security;
revoke all on public.member_room_info from anon, authenticated, public;

create or replace function public.member_room() returns json
language plpgsql stable security definer set search_path = public as $$
begin
  if not exists (select 1 from public.customers where id = auth.uid() and stamps >= 3 and deleted_at is null) then
    return null;
  end if;
  return (select json_build_object('url', url, 'code', code) from public.member_room_info where id = 1);
end $$;
revoke all on function public.member_room() from public, anon;
grant execute on function public.member_room() to authenticated;
