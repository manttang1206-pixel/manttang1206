-- 초대한 친구가 탈퇴하면 목록에 '탈*님'으로 나오던 것 → 이름 대신 null (앱이 '탈퇴한 친구'로 보여줘요)
create or replace function public.my_referrals()
 returns table(name_masked text, stamps integer, reward integer, joined_at timestamp with time zone)
 language sql stable security definer set search_path to 'public'
as $$
  select case when c.deleted_at is null then left(c.name,1) || '*' end, c.stamps, r.first_order_reward + r.member_reward, r.created_at
  from public.referrals r join public.customers c on c.id = r.invitee_id
  where r.inviter_id = auth.uid() order by r.created_at desc;
$$;
