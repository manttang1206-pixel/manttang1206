-- =====================================================================
-- 맨슐랭 결제 (토스페이먼츠 자동결제) + 혜택 계산을 서버로
-- 여러 번 실행해도 안전해요.
-- =====================================================================

-- 혜택 상태: 서버만 바꿀 수 있게
alter table public.customers add column if not exists free_bags int not null default 0;          -- 10봉 카드로 받은 무료 봉
alter table public.customers add column if not exists coupon_expires_at timestamptz;              -- 명함 쿠폰 사용 기한
alter table public.customers add column if not exists friend_discount_used boolean not null default false;

-- 카드 열쇠(빌링키): 고객 앱에서는 절대 못 읽어요. 서버(Edge Function)만 사용
create table if not exists public.billing (
  customer_id uuid primary key references public.customers(id) on delete cascade,
  customer_key text not null,
  billing_key text not null,
  card_company text,
  card_number text,           -- 토스가 주는 가려진 번호 (예: 1234****5678****)
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
alter table public.billing enable row level security;   -- 정책 없음 = 고객 접근 불가
revoke all on public.billing from anon, authenticated;

-- 내 카드 정보 (가려진 것만)
create or replace function public.my_card()
returns table(card_company text, card_number text)
language sql stable security definer set search_path = public as $$
  select b.card_company, b.card_number from public.billing b where b.customer_id = auth.uid();
$$;
grant execute on function public.my_card() to authenticated;

-- ---------- 고객이 직접 바꿀 수 있는 칸을 제한 ----------
-- 스탬프·쿠폰·적립금·주문일은 서버만 바꿔요.
revoke insert, update on public.customers from anon, authenticated;
grant insert (id, name, phone, email, zip, addr, addr2, marketing, consent, source_coupon, source_ref, invite_code)
  on public.customers to authenticated;
grant update (name, phone, email, zip, addr, addr2, marketing, consent, invite_code)
  on public.customers to authenticated;

-- 주문은 서버(결제 성공 후)만 만들어요.
revoke insert on public.orders from anon, authenticated;
drop policy if exists orders_insert on public.orders;

-- 정기배송: 고객은 주기·수량·다음 날짜·해지만 바꿀 수 있어요 (결제 키는 billing 표에)
revoke insert, update on public.subscriptions from anon, authenticated;
grant insert (customer_id, weeks, qty, next_at, active) on public.subscriptions to authenticated;
grant update (weeks, qty, next_at, active) on public.subscriptions to authenticated;
alter table public.subscriptions drop column if exists billing_key;
alter table public.subscriptions add column if not exists last_charged_at timestamptz;
alter table public.subscriptions add column if not exists fail_count int not null default 0;

-- ---------- 명함 쿠폰 받기 (가입 때 한 번) ----------
-- 지금은 형식만 확인해요. 카페24 주문자 휴대폰 확인은 연동 후 추가.
create or replace function public.claim_coupon(code text) returns json
language plpgsql security definer set search_path = public as $$
declare c public.customers;
begin
  select * into c from public.customers where id = auth.uid() for update;
  if c.id is null then raise exception 'no customer'; end if;
  if c.coupon_expires_at is not null then
    return json_build_object('stamps', c.stamps, 'tickets', c.tickets, 'coupon_expires_at', c.coupon_expires_at);
  end if;
  if upper(code) !~ '^MJ-?[A-Z0-9]{4}-?[A-Z0-9]{4}$' then raise exception 'invalid coupon'; end if;
  update public.customers
     set source_coupon = upper(code), tickets = 3, stamps = greatest(stamps, 1),
         first_order_at = coalesce(first_order_at, now()), coupon_expires_at = now() + interval '60 days'
   where id = auth.uid() returning * into c;
  return json_build_object('stamps', c.stamps, 'tickets', c.tickets, 'coupon_expires_at', c.coupon_expires_at);
end $$;
grant execute on function public.claim_coupon(text) to authenticated;

-- ---------- 결제 금액 계산 (앱 표시와 서버 결제가 같은 계산을 써요) ----------
create or replace function public.quote_for(cid uuid, qty int, use_credit boolean)
returns json language plpgsql stable security definer set search_path = public as $$
declare
  c public.customers; member boolean; unit int; sub int; free int := 0; cpn int := 0; friend int := 0;
  comeback int := 0; credit int := 0; ship int; before int; amount int;
begin
  if qty < 1 or qty > 20 then raise exception 'bad qty'; end if;
  select * into c from public.customers where id = cid;
  if c.id is null then raise exception 'no customer'; end if;
  member := c.stamps >= 3;
  unit := case when member then 25000 else 39000 end;
  sub := unit * qty;
  if c.free_bags > 0 then free := unit; end if;
  if c.tickets > 0 and (c.coupon_expires_at is null or c.coupon_expires_at > now()) then cpn := 10000; end if;
  if c.referred_by is not null and not c.friend_discount_used and c.last_order_at is null then friend := 10000; end if;
  if c.last_order_at is not null and c.last_order_at < now() - interval '30 days' then comeback := 10000; end if;
  ship := case when qty >= 3 then 0 else 3500 end;
  before := greatest(0, sub - free - cpn - friend - comeback);
  if use_credit then credit := least(c.credit, before); end if;
  amount := before - credit + ship;
  return json_build_object('member', member, 'unit', unit, 'qty', qty, 'sub', sub, 'free', free, 'coupon', cpn,
    'friend', friend, 'comeback', comeback, 'credit', credit, 'credit_balance', c.credit, 'ship', ship, 'amount', amount,
    'tickets', c.tickets, 'stamps', c.stamps);
end $$;
revoke all on function public.quote_for(uuid,int,boolean) from public, anon, authenticated;

-- 고객 앱용: 내 견적
create or replace function public.my_quote(qty int, use_credit boolean default false) returns json
language sql stable security definer set search_path = public as $$
  select public.quote_for(auth.uid(), qty, use_credit);
$$;
grant execute on function public.my_quote(int, boolean) to authenticated;

-- ---------- 결제 성공 후 혜택 반영 (서버 함수만 호출) ----------
create or replace function public.apply_paid_order(oid uuid) returns json
language plpgsql security definer set search_path = public as $$
declare o public.orders; c public.customers; d jsonb; before int; after int; earned int; inviter uuid; r public.referrals;
begin
  select * into o from public.orders where id = oid for update;
  if o.id is null or o.status <> 'paid' then raise exception 'order not paid'; end if;
  if (o.discounts->>'applied') = 'true' then
    select * into c from public.customers where id = o.customer_id; return row_to_json(c);
  end if;
  d := o.discounts;
  select * into c from public.customers where id = o.customer_id for update;
  before := c.stamps; after := c.stamps + o.qty;
  -- 10봉마다 무료 1봉 (회원 이후)
  earned := 0;
  for i in before+1 .. after loop
    if i >= 3 and i % 10 = 0 then earned := earned + 1; end if;
  end loop;
  update public.customers set
    stamps = after,
    free_bags = free_bags - case when (d->>'free')::int > 0 then 1 else 0 end + earned,
    tickets = tickets - case when (d->>'coupon')::int > 0 then 1 else 0 end,
    credit = credit - coalesce((d->>'credit')::int, 0),
    friend_discount_used = friend_discount_used or coalesce((d->>'friend')::int,0) > 0,
    first_order_at = coalesce(first_order_at, now()),
    last_order_at = now()
  where id = c.id returning * into c;
  -- 친구 초대 보상
  inviter := c.referred_by;
  if inviter is not null then
    select * into r from public.referrals where invitee_id = c.id for update;
    if r.id is not null then
      if r.first_order_reward = 0 then
        update public.referrals set first_order_reward = 10000 where id = r.id;
        update public.customers set credit = credit + 10000 where id = inviter;
      end if;
      if before < 3 and after >= 3 and r.member_reward = 0 then
        update public.referrals set member_reward = 20000 where id = r.id;
        update public.customers set credit = credit + 20000 where id = inviter;
      end if;
    end if;
  end if;
  update public.orders set discounts = d || '{"applied":true}'::jsonb where id = o.id;
  return row_to_json(c);
end $$;
revoke all on function public.apply_paid_order(uuid) from public, anon, authenticated;

-- 관리자 목록에 카드 등록 여부 추가
drop view if exists public.admin_customer_list;
create view public.admin_customer_list with (security_invoker = on) as
select c.id, c.created_at, c.name, c.phone, c.email, c.zip, c.addr, c.addr2, c.marketing,
       c.source_coupon, c.source_ref, c.invite_code, c.stamps, c.tickets, c.credit, c.free_bags,
       c.first_order_at, c.last_order_at,
       (c.stamps >= 3) as is_member,
       case when c.source_coupon is not null then '명함 쿠폰'
            when c.source_ref is not null then '친구 초대'
            else '직접 가입' end as channel,
       coalesce((select count(*) from public.orders o where o.customer_id = c.id and o.status not in ('canceled','refunded','pending')),0) as order_count,
       coalesce((select sum(amount) from public.orders o where o.customer_id = c.id and o.status not in ('canceled','refunded','pending')),0) as total_paid,
       (select json_agg(json_build_object('id',p.id,'name',p.name,'breed',p.breed,'birth',p.birth,'kg',p.kg,'sex',p.sex,
               'neutered',p.neutered,'body',p.body,'activity',p.activity,'worries',p.worries,'allergies',p.allergies,
               'daily_grams',p.daily_grams,'photo_path',p.photo_path) order by p.sort)
          from public.pets p where p.customer_id = c.id) as pets,
       (select json_build_object('weeks',s.weeks,'qty',s.qty,'next_at',s.next_at,'active',s.active)
          from public.subscriptions s where s.customer_id = c.id) as subscription,
       (select d.reason from public.dormant_reasons d where d.customer_id = c.id order by d.created_at desc limit 1) as last_dormant_reason,
       exists(select 1 from public.billing b where b.customer_id = c.id) as has_card
from public.customers c;
