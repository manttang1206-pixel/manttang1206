-- =====================================================================
-- 맨슐랭 고객 셀프서비스 + 고객센터 + 체중 기록 + 관리자 지표
-- 여러 번 실행해도 안전해요.
-- =====================================================================

-- ---------- 배송 전 주문의 배송지 바꾸기 ----------
-- 결제 완료(아직 상품 준비 전) 상태에서만 고객이 직접 바꿀 수 있어요.
create or replace function public.change_order_addr(oid uuid, a jsonb) returns json
language plpgsql security definer set search_path = public as $$
declare o public.orders; snap jsonb;
begin
  select * into o from public.orders where id = oid and customer_id = auth.uid() for update;
  if o.id is null then raise exception '주문을 찾을 수 없어요'; end if;
  if o.status <> 'paid' then raise exception '이미 상품을 준비하고 있어서 배송지를 바꿀 수 없어요. 고객센터로 문의해 주세요'; end if;
  if coalesce(trim(a->>'addr'),'') = '' or coalesce(trim(a->>'name'),'') = '' or coalesce(trim(a->>'phone'),'') = '' then
    raise exception '받는 분, 연락처, 주소를 모두 입력해 주세요';
  end if;
  snap := jsonb_build_object('name', left(a->>'name',40), 'phone', left(a->>'phone',20), 'zip', left(coalesce(a->>'zip',''),10),
    'addr', left(a->>'addr',200), 'addr2', left(coalesce(a->>'addr2',''),100));
  update public.orders set addr_snapshot = snap, updated_at = now() where id = o.id;
  return json_build_object('ok', true, 'addr', snap);
end $$;
revoke all on function public.change_order_addr(uuid, jsonb) from public, anon;
grant execute on function public.change_order_addr(uuid, jsonb) to authenticated;

-- 고객 앱에서 주문 상세를 보여주려고 필요한 칸 (기존 select 정책 그대로)

-- ---------- 반려견 체중 기록 ----------
create table if not exists public.pet_weights (
  id uuid primary key default gen_random_uuid(),
  pet_id uuid not null references public.pets(id) on delete cascade,
  customer_id uuid not null references public.customers(id) on delete cascade,
  kg numeric(5,1) not null check (kg > 0 and kg < 100),
  measured_on date not null default current_date,
  created_at timestamptz not null default now(),
  unique (pet_id, measured_on)
);
create index if not exists pet_weights_pet_idx on public.pet_weights(pet_id, measured_on desc);
alter table public.pet_weights enable row level security;
drop policy if exists pet_weights_own on public.pet_weights;
create policy pet_weights_own on public.pet_weights for all
  using (customer_id = auth.uid() or public.is_admin())
  with check (customer_id = auth.uid() and exists (select 1 from public.pets p where p.id = pet_id and p.customer_id = auth.uid()));

-- ---------- 1:1 문의 ----------
create table if not exists public.inquiries (
  id uuid primary key default gen_random_uuid(),
  customer_id uuid not null references public.customers(id) on delete cascade,
  category text not null default 'etc' check (category in ('order','delivery','return','product','pay','etc')),
  order_id uuid references public.orders(id) on delete set null,
  body text not null check (length(body) between 2 and 2000),
  answer text,
  answered_at timestamptz,
  created_at timestamptz not null default now()
);
create index if not exists inquiries_customer_idx on public.inquiries(customer_id, created_at desc);
create index if not exists inquiries_open_idx on public.inquiries(answered_at nulls first, created_at desc);
alter table public.inquiries enable row level security;
drop policy if exists inquiries_read on public.inquiries;
create policy inquiries_read on public.inquiries for select using (customer_id = auth.uid() or public.is_admin());
drop policy if exists inquiries_insert on public.inquiries;
create policy inquiries_insert on public.inquiries for insert with check (customer_id = auth.uid());
drop policy if exists inquiries_admin_update on public.inquiries;
create policy inquiries_admin_update on public.inquiries for update using (public.is_admin()) with check (public.is_admin());
revoke insert, update on public.inquiries from anon, authenticated;
grant insert (customer_id, category, order_id, body) on public.inquiries to authenticated;
grant update (answer, answered_at) on public.inquiries to authenticated;   -- 정책상 관리자만 통과

-- ---------- 관리자 지표 (매각·투자 때 보는 숫자) ----------
create or replace function public.admin_metrics() returns json
language plpgsql stable security definer set search_path = public as $$
declare res json;
begin
  if not public.is_admin() then raise exception 'admin only'; end if;
  with paid as (
    select o.* from public.orders o where o.status in ('paid','preparing','shipped','delivered')
  ), per as (
    select customer_id, count(*) n, sum(amount) rev, sum(qty) bags, min(created_at) first_at
    from paid group by customer_id
  ), cust as (
    select c.* from public.customers c where c.deleted_at is null
  ), months as (
    select to_char(date_trunc('month', created_at) at time zone 'Asia/Seoul', 'YYYY-MM') m,
           count(*) orders, sum(amount) rev, sum(qty) bags, count(distinct customer_id) buyers
    from paid where created_at > now() - interval '12 months' group by 1
  ), cohort as (
    select to_char(date_trunc('month', p.first_at at time zone 'Asia/Seoul'), 'YYYY-MM') m, count(*) buyers,
      count(*) filter (where exists (select 1 from paid x where x.customer_id = p.customer_id
        and x.created_at > p.first_at + interval '1 day' and x.created_at <= p.first_at + interval '60 days')) re60,
      count(*) filter (where p.n >= 2) re_any
    from per p group by 1
  )
  select json_build_object(
    'customers', (select count(*) from cust),
    'buyers', (select count(*) from per),
    'repeaters', (select count(*) from per where n >= 2),
    'members', (select count(*) from cust where stamps >= 3),
    'revenue', (select coalesce(sum(rev),0) from per),
    'orders', (select coalesce(sum(n),0) from per),
    'bags', (select coalesce(sum(bags),0) from per),
    'sub_active', (select count(*) from public.subscriptions where active),
    'sub_ever', (select count(*) from public.subscriptions),
    'sub_revenue', (select coalesce(sum(amount),0) from paid where is_subscription),
    'referred', (select count(*) from cust where referred_by is not null),
    'referred_buyers', (select count(*) from per p join cust c on c.id = p.customer_id where c.referred_by is not null),
    'referred_revenue', (select coalesce(sum(p.rev),0) from per p join cust c on c.id = p.customer_id where c.referred_by is not null),
    'refunds', (select count(*) from public.orders where status = 'refunded'),
    'dormant', (select count(*) from cust where last_order_at < now() - interval '45 days'),
    'open_inquiries', (select count(*) from public.inquiries where answered_at is null),
    'months', (select coalesce(json_agg(months order by m), '[]'::json) from months),
    'cohorts', (select coalesce(json_agg(cohort order by m), '[]'::json) from cohort)
  ) into res;
  return res;
end $$;
revoke all on function public.admin_metrics() from public, anon;
grant execute on function public.admin_metrics() to authenticated;
