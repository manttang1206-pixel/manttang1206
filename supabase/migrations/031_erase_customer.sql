-- =====================================================================
-- 회원 탈퇴 정리 (2026-12-31)
--  · 약관 제9조 "회원이 지우거나 탈퇴하면 바로 지워요" / 개인정보 처리방침 "회원 탈퇴 시 바로 지워요"에 맞게
--    지금까지 남던 후기(reviews)·앱 알림 기기 토큰(push_tokens)·계정 옮기기 코드·알림 설정·첫 주문 의견도 지워요.
--  · 주문·결제(5년)·1:1 문의(분쟁 3년) 기록은 전자상거래법에 따라 남겨요 (고객 이름·연락처는 지움).
--  · 고객이 앱 없이 전화·카톡으로 요청하면 관리자가 같은 방법으로 지울 수 있게 (account 함수 'erase', 관리자만).
-- =====================================================================
create or replace function public.erase_customer(cid uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if cid is null then raise exception 'no customer'; end if;
  delete from public.pets where customer_id = cid;            -- 몸무게 기록(pet_weights)도 함께 지워져요
  delete from public.subscriptions where customer_id = cid;
  delete from public.billing where customer_id = cid;
  delete from public.dormant_reasons where customer_id = cid;
  delete from public.bowl_posts where customer_id = cid;
  delete from public.bowl_cheers where customer_id = cid;
  delete from public.bowl_reports where customer_id = cid;
  delete from public.bowl_blocks where customer_id = cid or blocked = cid;
  delete from public.reviews where customer_id = cid;
  delete from public.push_tokens where customer_id = cid;
  delete from public.transfer_codes where customer_id = cid;
  update public.customers set
    name = '탈퇴 회원', phone = '', email = null, zip = null, addr = null, addr2 = null,
    marketing = false, consent = jsonb_build_object('deleted_at', now()), notify = '{}'::jsonb, feedback = null,
    invite_code = null, credit = 0, tickets = 0, free_bags = 0, deleted_at = coalesce(deleted_at, now())
  where id = cid;
end $$;
revoke all on function public.erase_customer(uuid) from public, anon, authenticated;
grant execute on function public.erase_customer(uuid) to service_role;

create or replace function public.delete_my_account() returns json
language plpgsql security definer set search_path = public as $$
declare me uuid := auth.uid();
begin
  if me is null then raise exception 'not signed in'; end if;
  perform public.erase_customer(me);
  return json_build_object('ok', true);
end $$;
grant execute on function public.delete_my_account() to authenticated;
-- 로그인 안 한 요청(anon)은 애초에 못 부르게
revoke all on function public.delete_my_account() from public, anon;
grant execute on function public.delete_my_account() to authenticated;
