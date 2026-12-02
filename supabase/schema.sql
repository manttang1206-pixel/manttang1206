-- =====================================================================
-- 맨슐랭 데이터베이스 (Supabase / PostgreSQL)
-- 사용법: Supabase 대시보드 → SQL Editor → 이 파일 전체를 붙여넣고 Run
-- 여러 번 실행해도 안전하게 만들었어요.
-- =====================================================================

-- ---------- 관리자 ----------
create table if not exists public.admins (
  user_id uuid primary key references auth.users(id) on delete cascade,
  created_at timestamptz not null default now()
);

create or replace function public.is_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.admins where user_id = auth.uid());
$$;

-- ---------- 고객 (보호자) ----------
create table if not exists public.customers (
  id uuid primary key references auth.users(id) on delete cascade,
  name text not null,
  phone text not null,
  email text,
  zip text,
  addr text,
  addr2 text,
  marketing boolean not null default false,       -- 혜택·이벤트 알림 동의
  consent jsonb not null default '{}'::jsonb,     -- 필수 동의 기록 (시각 포함)
  source_coupon text,                              -- 가입 때 넣은 명함 쿠폰
  source_ref text,                                 -- 가입 때 넣은 초대 코드
  invite_code text unique,                         -- 이 고객의 초대 코드
  referred_by uuid references public.customers(id),
  stamps int not null default 0,                   -- 산 봉 수 (스탬프)
  tickets int not null default 0,                  -- 남은 명함 쿠폰 장수
  credit int not null default 0,                   -- 초대 쿠폰 잔액 (원)
  first_order_at timestamptz,
  last_order_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists customers_phone_idx on public.customers(phone);
create index if not exists customers_created_idx on public.customers(created_at desc);

-- ---------- 반려견 (한 보호자가 여러 마리 가능) ----------
create table if not exists public.pets (
  id uuid primary key default gen_random_uuid(),
  customer_id uuid not null references public.customers(id) on delete cascade,
  name text not null,
  breed text,
  birth date,
  kg numeric(5,1),
  sex text check (sex in ('m','f')),
  neutered boolean,
  body text,            -- thin / ok / chub
  activity text,        -- low / mid / high
  worries text[] not null default '{}',
  allergies text[] not null default '{}',
  daily_grams int,
  photo_path text,      -- 저장소 pet-photos 안의 경로
  sort int not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists pets_customer_idx on public.pets(customer_id);

-- ---------- 주문 ----------
create table if not exists public.orders (
  id uuid primary key default gen_random_uuid(),
  customer_id uuid not null references public.customers(id) on delete cascade,
  qty int not null check (qty > 0),
  unit_price int not null,
  shipping int not null default 0,
  discounts jsonb not null default '{}'::jsonb,   -- {coupon, free_bag, credit, comeback, friend}
  amount int not null,                             -- 실제 결제 금액
  is_subscription boolean not null default false,
  status text not null default 'paid'
    check (status in ('pending','paid','preparing','shipped','delivered','canceled','refunded')),
  courier text,
  tracking_no text,
  addr_snapshot jsonb,                             -- 주문 당시 배송지
  payment_key text,                                -- 토스 결제 키
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists orders_customer_idx on public.orders(customer_id, created_at desc);
create index if not exists orders_status_idx on public.orders(status, created_at desc);

-- ---------- 정기배송 ----------
create table if not exists public.subscriptions (
  customer_id uuid primary key references public.customers(id) on delete cascade,
  weeks int not null check (weeks between 1 and 16),
  qty int not null check (qty between 1 and 20),
  next_at date not null,
  active boolean not null default true,
  billing_key text,                                -- 토스 자동결제 키 (서버만 사용)
  updated_at timestamptz not null default now()
);

-- ---------- 주문을 쉬는 이유 ----------
create table if not exists public.dormant_reasons (
  id bigserial primary key,
  customer_id uuid not null references public.customers(id) on delete cascade,
  reason text not null,
  created_at timestamptz not null default now()
);

-- ---------- 친구 초대 기록 ----------
create table if not exists public.referrals (
  id bigserial primary key,
  inviter_id uuid not null references public.customers(id) on delete cascade,
  invitee_id uuid not null unique references public.customers(id) on delete cascade,
  first_order_reward int not null default 0,   -- 첫 주문 때 지급 (10,000)
  member_reward int not null default 0,        -- 회원 달성 때 지급 (20,000)
  created_at timestamptz not null default now()
);

-- ---------- updated_at 자동 갱신 ----------
create or replace function public.touch_updated_at() returns trigger language plpgsql as $$
begin new.updated_at = now(); return new; end $$;
do $$ declare t text; begin
  foreach t in array array['customers','pets','orders','subscriptions'] loop
    execute format('drop trigger if exists %I_touch on public.%I', t, t);
    execute format('create trigger %I_touch before update on public.%I for each row execute function public.touch_updated_at()', t, t);
  end loop;
end $$;

-- ---------- 보안 규칙 (본인 것만, 관리자는 전부) ----------
alter table public.admins enable row level security;
alter table public.customers enable row level security;
alter table public.pets enable row level security;
alter table public.orders enable row level security;
alter table public.subscriptions enable row level security;
alter table public.dormant_reasons enable row level security;
alter table public.referrals enable row level security;

drop policy if exists admins_self on public.admins;
create policy admins_self on public.admins for select using (user_id = auth.uid());

drop policy if exists customers_own on public.customers;
create policy customers_own on public.customers for all
  using (id = auth.uid() or public.is_admin())
  with check (id = auth.uid() or public.is_admin());

drop policy if exists pets_own on public.pets;
create policy pets_own on public.pets for all
  using (customer_id = auth.uid() or public.is_admin())
  with check (customer_id = auth.uid() or public.is_admin());

-- 주문: 고객은 자기 주문 보기·생성만, 상태·송장 변경은 관리자만
drop policy if exists orders_read on public.orders;
create policy orders_read on public.orders for select using (customer_id = auth.uid() or public.is_admin());
drop policy if exists orders_insert on public.orders;
create policy orders_insert on public.orders for insert with check (customer_id = auth.uid() or public.is_admin());
drop policy if exists orders_admin_update on public.orders;
create policy orders_admin_update on public.orders for update using (public.is_admin()) with check (public.is_admin());

drop policy if exists subs_own on public.subscriptions;
create policy subs_own on public.subscriptions for all
  using (customer_id = auth.uid() or public.is_admin())
  with check (customer_id = auth.uid() or public.is_admin());

drop policy if exists dormant_own on public.dormant_reasons;
create policy dormant_own on public.dormant_reasons for insert with check (customer_id = auth.uid());
drop policy if exists dormant_admin on public.dormant_reasons;
create policy dormant_admin on public.dormant_reasons for select using (public.is_admin());

drop policy if exists referrals_read on public.referrals;
create policy referrals_read on public.referrals for select
  using (inviter_id = auth.uid() or invitee_id = auth.uid() or public.is_admin());

-- ---------- 친구 초대 연결 (가입할 때 초대 코드로 초대한 사람을 찾아 기록) ----------
create or replace function public.claim_referral(code text) returns void
language plpgsql security definer set search_path = public as $$
declare inviter uuid;
begin
  select id into inviter from public.customers where invite_code = upper(code);
  if inviter is null or inviter = auth.uid() then return; end if;
  update public.customers set referred_by = inviter where id = auth.uid() and referred_by is null;
  insert into public.referrals(inviter_id, invitee_id) values (inviter, auth.uid()) on conflict (invitee_id) do nothing;
end $$;
grant execute on function public.claim_referral(text) to authenticated;

-- 초대한 친구 진행 상황 (이름은 첫 글자만)
create or replace function public.my_referrals()
returns table(name_masked text, stamps int, reward int, joined_at timestamptz)
language sql stable security definer set search_path = public as $$
  select left(c.name,1) || '*', c.stamps, r.first_order_reward + r.member_reward, r.created_at
  from public.referrals r join public.customers c on c.id = r.invitee_id
  where r.inviter_id = auth.uid() order by r.created_at desc;
$$;
grant execute on function public.my_referrals() to authenticated;

-- ---------- 반려견 사진 저장소 (비공개) ----------
insert into storage.buckets (id, name, public) values ('pet-photos','pet-photos', false)
on conflict (id) do nothing;

drop policy if exists pet_photos_own_write on storage.objects;
create policy pet_photos_own_write on storage.objects for insert to authenticated
  with check (bucket_id = 'pet-photos' and (storage.foldername(name))[1] = auth.uid()::text);
drop policy if exists pet_photos_own_update on storage.objects;
create policy pet_photos_own_update on storage.objects for update to authenticated
  using (bucket_id = 'pet-photos' and (storage.foldername(name))[1] = auth.uid()::text);
drop policy if exists pet_photos_read on storage.objects;
create policy pet_photos_read on storage.objects for select to authenticated
  using (bucket_id = 'pet-photos' and ((storage.foldername(name))[1] = auth.uid()::text or public.is_admin()));

-- ---------- 관리자 화면용 요약 ----------
create or replace view public.admin_customer_list with (security_invoker = on) as
select c.id, c.created_at, c.name, c.phone, c.email, c.zip, c.addr, c.addr2, c.marketing,
       c.source_coupon, c.source_ref, c.invite_code, c.stamps, c.tickets, c.credit,
       c.first_order_at, c.last_order_at,
       (c.stamps >= 3) as is_member,
       case when c.source_coupon is not null then '명함 쿠폰'
            when c.source_ref is not null then '친구 초대'
            else '직접 가입' end as channel,
       coalesce((select count(*) from public.orders o where o.customer_id = c.id and o.status not in ('canceled','refunded')),0) as order_count,
       coalesce((select sum(amount) from public.orders o where o.customer_id = c.id and o.status not in ('canceled','refunded')),0) as total_paid,
       (select json_agg(json_build_object('id',p.id,'name',p.name,'breed',p.breed,'birth',p.birth,'kg',p.kg,'sex',p.sex,
               'neutered',p.neutered,'body',p.body,'activity',p.activity,'worries',p.worries,'allergies',p.allergies,
               'daily_grams',p.daily_grams,'photo_path',p.photo_path) order by p.sort)
          from public.pets p where p.customer_id = c.id) as pets,
       (select json_build_object('weeks',s.weeks,'qty',s.qty,'next_at',s.next_at,'active',s.active)
          from public.subscriptions s where s.customer_id = c.id) as subscription,
       (select d.reason from public.dormant_reasons d where d.customer_id = c.id order by d.created_at desc limit 1) as last_dormant_reason
from public.customers c;
