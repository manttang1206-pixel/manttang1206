-- =====================================================================
-- 맨슐랭 환불: 결제 취소 후 그 주문으로 받은 혜택을 되돌려요 (서버 함수만 호출)
-- 여러 번 실행해도 안전해요.
-- =====================================================================
alter table public.orders add column if not exists refunded_at timestamptz;
alter table public.orders add column if not exists refund_reason text;

create or replace function public.revert_order(oid uuid, reason text) returns json
language plpgsql security definer set search_path = public as $$
declare o public.orders; c public.customers; d jsonb; after int; lost int; r public.referrals; other int;
begin
  select * into o from public.orders where id = oid for update;
  if o.id is null then raise exception 'no order'; end if;
  if o.status = 'refunded' then return json_build_object('already', true); end if;
  d := o.discounts;
  select * into c from public.customers where id = o.customer_id for update;
  if (d->>'applied') = 'true' then
    after := greatest(0, c.stamps - o.qty);
    -- 이 주문으로 생긴 10봉 무료를 회수 (이미 썼으면 0 아래로는 안 내려가요)
    lost := 0;
    for i in after+1 .. c.stamps loop
      if i >= 3 and i % 10 = 0 then lost := lost + 1; end if;
    end loop;
    update public.customers set
      stamps = after,
      free_bags = greatest(0, free_bags - lost + case when coalesce((d->>'free')::int,0) > 0 then 1 else 0 end),
      tickets = tickets + case when coalesce((d->>'coupon')::int,0) > 0 then 1 else 0 end,
      credit = credit + coalesce((d->>'credit')::int, 0),
      friend_discount_used = case when coalesce((d->>'friend')::int,0) > 0 then false else friend_discount_used end
    where id = c.id;
    -- 친구 초대 보상 회수
    select * into r from public.referrals where invitee_id = c.id for update;
    if r.id is not null then
      select count(*) into other from public.orders
        where customer_id = c.id and id <> o.id and status in ('paid','preparing','shipped','delivered');
      if r.first_order_reward > 0 and other = 0 then
        update public.customers set credit = greatest(0, credit - r.first_order_reward) where id = r.inviter_id;
        update public.referrals set first_order_reward = 0 where id = r.id;
      end if;
      if r.member_reward > 0 and c.stamps >= 3 and after < 3 then
        update public.customers set credit = greatest(0, credit - r.member_reward) where id = r.inviter_id;
        update public.referrals set member_reward = 0 where id = r.id;
      end if;
    end if;
    -- 마지막 주문일 다시 계산
    update public.customers set last_order_at = (select max(created_at) from public.orders
      where customer_id = c.id and id <> o.id and status in ('paid','preparing','shipped','delivered'))
    where id = c.id;
  end if;
  update public.orders set status = 'refunded', refunded_at = now(), refund_reason = reason,
    discounts = d || '{"applied":false}'::jsonb where id = o.id;
  return json_build_object('ok', true);
end $$;
revoke all on function public.revert_order(uuid, text) from public, anon, authenticated;
