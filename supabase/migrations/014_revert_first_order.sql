-- 환불·취소 후 첫 주문일도 다시 계산해요 (유일한 주문을 취소하면 첫 주문 전 상태로)
CREATE OR REPLACE FUNCTION public.revert_order(oid uuid, reason text)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
    -- 첫 주문일·마지막 주문일 다시 계산 (남은 주문이 없으면 다시 첫 주문 전 상태)
    update public.customers set
      last_order_at = (select max(created_at) from public.orders
        where customer_id = c.id and id <> o.id and status in ('paid','preparing','shipped','delivered')),
      first_order_at = (select min(created_at) from public.orders
        where customer_id = c.id and id <> o.id and status in ('paid','preparing','shipped','delivered'))
    where id = c.id;
  end if;
  update public.orders set status = 'refunded', refunded_at = now(), refund_reason = reason,
    discounts = d || '{"applied":false}'::jsonb where id = o.id;
  return json_build_object('ok', true);
end $function$
;
