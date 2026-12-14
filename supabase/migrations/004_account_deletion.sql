-- =====================================================================
-- 회원 탈퇴 (애플 앱스토어 필수)
-- 주문·결제 기록은 전자상거래법(5년)에 따라 남기고, 나머지는 지우거나 알아볼 수 없게 바꿔요.
-- =====================================================================
alter table public.customers add column if not exists deleted_at timestamptz;

create or replace function public.delete_my_account() returns json
language plpgsql security definer set search_path = public as $$
declare me uuid := auth.uid();
begin
  if me is null then raise exception 'not signed in'; end if;
  delete from public.pets where customer_id = me;
  delete from public.subscriptions where customer_id = me;
  delete from public.billing where customer_id = me;
  delete from public.dormant_reasons where customer_id = me;
  update public.customers set
    name = '탈퇴 회원', phone = '', email = null, zip = null, addr = null, addr2 = null,
    marketing = false, consent = jsonb_build_object('deleted_at', now()),
    invite_code = null, credit = 0, tickets = 0, deleted_at = now()
  where id = me;
  return json_build_object('ok', true);
end $$;
grant execute on function public.delete_my_account() to authenticated;

-- 탈퇴 회원은 관리자 목록에서 빼요 (주문 탭에는 기록이 남아요)
create or replace view public.admin_customer_list_active with (security_invoker = on) as
select * from public.admin_customer_list where id not in (select id from public.customers where deleted_at is not null);

-- 탈퇴할 때 내 반려견 사진도 지울 수 있게
drop policy if exists pet_photos_own_delete on storage.objects;
create policy pet_photos_own_delete on storage.objects for delete to authenticated
  using (bucket_id = 'pet-photos' and (storage.foldername(name))[1] = auth.uid()::text);
