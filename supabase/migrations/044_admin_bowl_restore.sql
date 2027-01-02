-- 완밥 피드: 관리자가 [다시 보이기] 하면 신고 기록도 지워요
-- (hidden=false만 바꾸면 신고 수가 남아 다음 신고 한 번에 다시 숨겨지고, '신고된 글만' 목록에서도 안 빠져요)
create or replace function public.admin_bowl_restore(pid uuid)
returns void
language plpgsql
security definer
set search_path to 'public'
as $$
begin
  if not public.is_admin() then raise exception 'admin only'; end if;
  delete from public.bowl_reports where post_id = pid;
  update public.bowl_posts set reports = 0, hidden = false where id = pid;
end $$;
revoke all on function public.admin_bowl_restore(uuid) from public, anon;
grant execute on function public.admin_bowl_restore(uuid) to authenticated;
