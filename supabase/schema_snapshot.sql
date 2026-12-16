-- 맨슐랭 데이터베이스 전체 구조 스냅샷 (자동 생성: 2026-12-16 22:28 KST)
-- 실제 운영 DB(Supabase, 서울)에서 뽑은 현재 상태예요. 고객 데이터는 들어 있지 않아요.
-- 새 Supabase 프로젝트에 옮길 때: 확장(pg_cron, pg_net, supabase_vault)을 켠 뒤 이 파일을 실행하고,
-- vault 비밀값(cron_secret, fcm_service_account)과 Edge Function 비밀값을 다시 넣어요. (docs: 운영_인수인계.md)
-- 이 스냅샷 다시 뽑기: tools/schema_snapshot.sql 을 SQL 편집기에서 실행 → 결과를 이 파일에 저장
-- 주의: 새 빈 DB에서 그대로 실행해 검증한 적은 아직 없어요. 옮길 때 오류가 나면 해당 줄만 고치면 돼요.

create table if not exists public.admins (
  user_id uuid not null,
  created_at timestamp with time zone not null default now(),
  constraint admins_pkey PRIMARY KEY (user_id)
);

create table if not exists public.billing (
  customer_id uuid not null,
  customer_key text not null,
  billing_key text not null,
  card_company text,
  card_number text,
  created_at timestamp with time zone not null default now(),
  updated_at timestamp with time zone not null default now(),
  constraint billing_pkey PRIMARY KEY (customer_id)
);

create table if not exists public.client_logs (
  id bigint not null default nextval('client_logs_id_seq'::regclass),
  customer_id uuid default auth.uid(),
  kind text not null,
  msg text,
  ua text,
  created_at timestamp with time zone not null default now(),
  constraint client_logs_pkey PRIMARY KEY (id)
);

create table if not exists public.customers (
  id uuid not null,
  name text not null,
  phone text not null,
  email text,
  zip text,
  addr text,
  addr2 text,
  marketing boolean not null default false,
  consent jsonb not null default '{}'::jsonb,
  source_coupon text,
  source_ref text,
  invite_code text,
  referred_by uuid,
  stamps integer not null default 0,
  tickets integer not null default 0,
  credit integer not null default 0,
  first_order_at timestamp with time zone,
  last_order_at timestamp with time zone,
  created_at timestamp with time zone not null default now(),
  updated_at timestamp with time zone not null default now(),
  free_bags integer not null default 0,
  coupon_expires_at timestamp with time zone,
  friend_discount_used boolean not null default false,
  deleted_at timestamp with time zone,
  notify jsonb not null default '{}'::jsonb,
  constraint customers_invite_code_key UNIQUE (invite_code),
  constraint customers_pkey PRIMARY KEY (id)
);

create table if not exists public.dormant_reasons (
  id bigint not null default nextval('dormant_reasons_id_seq'::regclass),
  customer_id uuid not null,
  reason text not null,
  created_at timestamp with time zone not null default now(),
  constraint dormant_reasons_pkey PRIMARY KEY (id)
);

create table if not exists public.inquiries (
  id uuid not null default gen_random_uuid(),
  customer_id uuid not null,
  category text not null default 'etc'::text,
  order_id uuid,
  body text not null,
  answer text,
  answered_at timestamp with time zone,
  created_at timestamp with time zone not null default now(),
  constraint inquiries_pkey PRIMARY KEY (id),
  constraint inquiries_body_check CHECK (((length(body) >= 2) AND (length(body) <= 2000))),
  constraint inquiries_category_check CHECK ((category = ANY (ARRAY['order'::text, 'delivery'::text, 'return'::text, 'product'::text, 'pay'::text, 'etc'::text])))
);

create table if not exists public.key_handoff (
  code text not null,
  created_at timestamp with time zone not null default now(),
  constraint key_handoff_pkey PRIMARY KEY (code)
);

create table if not exists public.orders (
  id uuid not null default gen_random_uuid(),
  customer_id uuid not null,
  qty integer not null,
  unit_price integer not null,
  shipping integer not null default 0,
  discounts jsonb not null default '{}'::jsonb,
  amount integer not null,
  is_subscription boolean not null default false,
  status text not null default 'paid'::text,
  courier text,
  tracking_no text,
  addr_snapshot jsonb,
  payment_key text,
  created_at timestamp with time zone not null default now(),
  updated_at timestamp with time zone not null default now(),
  refunded_at timestamp with time zone,
  refund_reason text,
  constraint orders_pkey PRIMARY KEY (id),
  constraint orders_qty_check CHECK ((qty > 0)),
  constraint orders_status_check CHECK ((status = ANY (ARRAY['pending'::text, 'paid'::text, 'preparing'::text, 'shipped'::text, 'delivered'::text, 'canceled'::text, 'refunded'::text])))
);

create table if not exists public.pet_weights (
  id uuid not null default gen_random_uuid(),
  pet_id uuid not null,
  customer_id uuid not null,
  kg numeric(5,1) not null,
  measured_on date not null default CURRENT_DATE,
  created_at timestamp with time zone not null default now(),
  constraint pet_weights_pet_id_measured_on_key UNIQUE (pet_id, measured_on),
  constraint pet_weights_pkey PRIMARY KEY (id),
  constraint pet_weights_kg_check CHECK (((kg > (0)::numeric) AND (kg < (100)::numeric)))
);

create table if not exists public.pets (
  id uuid not null default gen_random_uuid(),
  customer_id uuid not null,
  name text not null,
  breed text,
  birth date,
  kg numeric(5,1),
  sex text,
  neutered boolean,
  body text,
  activity text,
  worries text[] not null default '{}'::text[],
  allergies text[] not null default '{}'::text[],
  daily_grams integer,
  photo_path text,
  sort integer not null default 0,
  created_at timestamp with time zone not null default now(),
  updated_at timestamp with time zone not null default now(),
  constraint pets_pkey PRIMARY KEY (id),
  constraint pets_sex_check CHECK ((sex = ANY (ARRAY['m'::text, 'f'::text])))
);

create table if not exists public.push_log (
  id bigint not null default nextval('push_log_id_seq'::regclass),
  customer_id uuid,
  kind text not null,
  ref text not null default ''::text,
  title text,
  body text,
  sent integer not null default 0,
  created_at timestamp with time zone not null default now(),
  constraint push_log_customer_id_kind_ref_key UNIQUE (customer_id, kind, ref),
  constraint push_log_pkey PRIMARY KEY (id)
);

create table if not exists public.push_tokens (
  token text not null,
  customer_id uuid not null,
  platform text not null default 'android'::text,
  updated_at timestamp with time zone not null default now(),
  constraint push_tokens_pkey PRIMARY KEY (token),
  constraint push_tokens_platform_check CHECK ((platform = ANY (ARRAY['android'::text, 'ios'::text, 'web'::text])))
);

create table if not exists public.referrals (
  id bigint not null default nextval('referrals_id_seq'::regclass),
  inviter_id uuid not null,
  invitee_id uuid not null,
  first_order_reward integer not null default 0,
  member_reward integer not null default 0,
  created_at timestamp with time zone not null default now(),
  constraint referrals_invitee_id_key UNIQUE (invitee_id),
  constraint referrals_pkey PRIMARY KEY (id)
);

create table if not exists public.subscriptions (
  customer_id uuid not null,
  weeks integer not null,
  qty integer not null,
  next_at date not null,
  active boolean not null default true,
  updated_at timestamp with time zone not null default now(),
  last_charged_at timestamp with time zone,
  fail_count integer not null default 0,
  constraint subscriptions_pkey PRIMARY KEY (customer_id),
  constraint subscriptions_qty_check CHECK (((qty >= 1) AND (qty <= 20))),
  constraint subscriptions_weeks_check CHECK (((weeks >= 1) AND (weeks <= 16)))
);

alter table admins add constraint admins_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

alter table billing add constraint billing_customer_id_fkey FOREIGN KEY (customer_id) REFERENCES customers(id) ON DELETE CASCADE;

alter table customers add constraint customers_id_fkey FOREIGN KEY (id) REFERENCES auth.users(id) ON DELETE CASCADE;

alter table customers add constraint customers_referred_by_fkey FOREIGN KEY (referred_by) REFERENCES customers(id);

alter table dormant_reasons add constraint dormant_reasons_customer_id_fkey FOREIGN KEY (customer_id) REFERENCES customers(id) ON DELETE CASCADE;

alter table inquiries add constraint inquiries_customer_id_fkey FOREIGN KEY (customer_id) REFERENCES customers(id) ON DELETE CASCADE;

alter table inquiries add constraint inquiries_order_id_fkey FOREIGN KEY (order_id) REFERENCES orders(id) ON DELETE SET NULL;

alter table orders add constraint orders_customer_id_fkey FOREIGN KEY (customer_id) REFERENCES customers(id) ON DELETE CASCADE;

alter table pet_weights add constraint pet_weights_customer_id_fkey FOREIGN KEY (customer_id) REFERENCES customers(id) ON DELETE CASCADE;

alter table pet_weights add constraint pet_weights_pet_id_fkey FOREIGN KEY (pet_id) REFERENCES pets(id) ON DELETE CASCADE;

alter table pets add constraint pets_customer_id_fkey FOREIGN KEY (customer_id) REFERENCES customers(id) ON DELETE CASCADE;

alter table push_log add constraint push_log_customer_id_fkey FOREIGN KEY (customer_id) REFERENCES customers(id) ON DELETE CASCADE;

alter table push_tokens add constraint push_tokens_customer_id_fkey FOREIGN KEY (customer_id) REFERENCES customers(id) ON DELETE CASCADE;

alter table referrals add constraint referrals_invitee_id_fkey FOREIGN KEY (invitee_id) REFERENCES customers(id) ON DELETE CASCADE;

alter table referrals add constraint referrals_inviter_id_fkey FOREIGN KEY (inviter_id) REFERENCES customers(id) ON DELETE CASCADE;

alter table subscriptions add constraint subscriptions_customer_id_fkey FOREIGN KEY (customer_id) REFERENCES customers(id) ON DELETE CASCADE;

CREATE INDEX client_logs_created_idx ON public.client_logs USING btree (created_at DESC);

CREATE INDEX customers_created_idx ON public.customers USING btree (created_at DESC);

CREATE INDEX customers_phone_idx ON public.customers USING btree (phone);

CREATE INDEX inquiries_customer_idx ON public.inquiries USING btree (customer_id, created_at DESC);

CREATE INDEX inquiries_open_idx ON public.inquiries USING btree (answered_at NULLS FIRST, created_at DESC);

CREATE INDEX orders_customer_idx ON public.orders USING btree (customer_id, created_at DESC);

CREATE INDEX orders_status_idx ON public.orders USING btree (status, created_at DESC);

CREATE INDEX pet_weights_pet_idx ON public.pet_weights USING btree (pet_id, measured_on DESC);

CREATE INDEX pets_customer_idx ON public.pets USING btree (customer_id);

CREATE INDEX push_tokens_customer_idx ON public.push_tokens USING btree (customer_id);

alter table public.admins enable row level security;

alter table public.billing enable row level security;

alter table public.client_logs enable row level security;

alter table public.customers enable row level security;

alter table public.dormant_reasons enable row level security;

alter table public.inquiries enable row level security;

alter table public.key_handoff enable row level security;

alter table public.orders enable row level security;

alter table public.pet_weights enable row level security;

alter table public.pets enable row level security;

alter table public.push_log enable row level security;

alter table public.push_tokens enable row level security;

alter table public.referrals enable row level security;

alter table public.subscriptions enable row level security;

create policy admins_self on public.admins as PERMISSIVE for SELECT to public using ((user_id = auth.uid()));

create policy client_logs_admin on public.client_logs as PERMISSIVE for SELECT to public using (is_admin());

create policy client_logs_insert on public.client_logs as PERMISSIVE for INSERT to authenticated with check ((customer_id = auth.uid()));

create policy customers_own on public.customers as PERMISSIVE for ALL to public using (((id = auth.uid()) OR is_admin())) with check (((id = auth.uid()) OR is_admin()));

create policy dormant_admin on public.dormant_reasons as PERMISSIVE for SELECT to public using (is_admin());

create policy dormant_own on public.dormant_reasons as PERMISSIVE for INSERT to public with check ((customer_id = auth.uid()));

create policy inquiries_admin_update on public.inquiries as PERMISSIVE for UPDATE to public using (is_admin()) with check (is_admin());

create policy inquiries_insert on public.inquiries as PERMISSIVE for INSERT to public with check ((customer_id = auth.uid()));

create policy inquiries_read on public.inquiries as PERMISSIVE for SELECT to public using (((customer_id = auth.uid()) OR is_admin()));

create policy orders_admin_update on public.orders as PERMISSIVE for UPDATE to public using (is_admin()) with check (is_admin());

create policy orders_read on public.orders as PERMISSIVE for SELECT to public using (((customer_id = auth.uid()) OR is_admin()));

create policy pet_weights_own on public.pet_weights as PERMISSIVE for ALL to public using (((customer_id = auth.uid()) OR is_admin())) with check (((customer_id = auth.uid()) AND (EXISTS ( SELECT 1
   FROM pets p
  WHERE ((p.id = pet_weights.pet_id) AND (p.customer_id = auth.uid()))))));

create policy pets_own on public.pets as PERMISSIVE for ALL to public using (((customer_id = auth.uid()) OR is_admin())) with check (((customer_id = auth.uid()) OR is_admin()));

create policy push_log_admin on public.push_log as PERMISSIVE for SELECT to public using (is_admin());

create policy referrals_read on public.referrals as PERMISSIVE for SELECT to public using (((inviter_id = auth.uid()) OR (invitee_id = auth.uid()) OR is_admin()));

create policy subs_own on public.subscriptions as PERMISSIVE for ALL to public using (((customer_id = auth.uid()) OR is_admin())) with check (((customer_id = auth.uid()) OR is_admin()));

create or replace view public.admin_customer_list as
 SELECT id,
    created_at,
    name,
    phone,
    email,
    zip,
    addr,
    addr2,
    marketing,
    source_coupon,
    source_ref,
    invite_code,
    stamps,
    tickets,
    credit,
    free_bags,
    first_order_at,
    last_order_at,
    (stamps >= 3) AS is_member,
        CASE
            WHEN (source_coupon IS NOT NULL) THEN '명함 쿠폰'::text
            WHEN (source_ref IS NOT NULL) THEN '친구 초대'::text
            ELSE '직접 가입'::text
        END AS channel,
    COALESCE(( SELECT count(*) AS count
           FROM orders o
          WHERE ((o.customer_id = c.id) AND (o.status <> ALL (ARRAY['canceled'::text, 'refunded'::text, 'pending'::text])))), (0)::bigint) AS order_count,
    COALESCE(( SELECT sum(o.amount) AS sum
           FROM orders o
          WHERE ((o.customer_id = c.id) AND (o.status <> ALL (ARRAY['canceled'::text, 'refunded'::text, 'pending'::text])))), (0)::bigint) AS total_paid,
    ( SELECT json_agg(json_build_object('id', p.id, 'name', p.name, 'breed', p.breed, 'birth', p.birth, 'kg', p.kg, 'sex', p.sex, 'neutered', p.neutered, 'body', p.body, 'activity', p.activity, 'worries', p.worries, 'allergies', p.allergies, 'daily_grams', p.daily_grams, 'photo_path', p.photo_path) ORDER BY p.sort) AS json_agg
           FROM pets p
          WHERE (p.customer_id = c.id)) AS pets,
    ( SELECT json_build_object('weeks', s.weeks, 'qty', s.qty, 'next_at', s.next_at, 'active', s.active) AS json_build_object
           FROM subscriptions s
          WHERE (s.customer_id = c.id)) AS subscription,
    ( SELECT d.reason
           FROM dormant_reasons d
          WHERE (d.customer_id = c.id)
          ORDER BY d.created_at DESC
         LIMIT 1) AS last_dormant_reason,
    (EXISTS ( SELECT 1
           FROM billing b
          WHERE (b.customer_id = c.id))) AS has_card
   FROM customers c;

create or replace view public.admin_customer_list_active as
 SELECT id,
    created_at,
    name,
    phone,
    email,
    zip,
    addr,
    addr2,
    marketing,
    source_coupon,
    source_ref,
    invite_code,
    stamps,
    tickets,
    credit,
    free_bags,
    first_order_at,
    last_order_at,
    is_member,
    channel,
    order_count,
    total_paid,
    pets,
    subscription,
    last_dormant_reason,
    has_card
   FROM admin_customer_list
  WHERE (NOT (id IN ( SELECT customers.id
           FROM customers
          WHERE (customers.deleted_at IS NOT NULL))));

CREATE OR REPLACE FUNCTION public.admin_metrics()
 RETURNS json
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
end $function$
;

CREATE OR REPLACE FUNCTION public.apply_paid_order(oid uuid)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
end $function$
;

CREATE OR REPLACE FUNCTION public.change_order_addr(oid uuid, a jsonb)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
end $function$
;

CREATE OR REPLACE FUNCTION public.claim_coupon(code text)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
end $function$
;

CREATE OR REPLACE FUNCTION public.claim_referral(code text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare inviter uuid;
begin
  select id into inviter from public.customers where invite_code = upper(code);
  if inviter is null or inviter = auth.uid() then return; end if;
  update public.customers set referred_by = inviter where id = auth.uid() and referred_by is null;
  insert into public.referrals(inviter_id, invitee_id) values (inviter, auth.uid()) on conflict (invitee_id) do nothing;
end $function$
;

CREATE OR REPLACE FUNCTION public.delete_my_account()
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
end $function$
;

CREATE OR REPLACE FUNCTION public.fcm_service_account()
 RETURNS text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'vault'
AS $function$
  select decrypted_secret from vault.decrypted_secrets where name = 'fcm_service_account';
$function$
;

CREATE OR REPLACE FUNCTION public.is_admin()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select exists (select 1 from public.admins where user_id = auth.uid());
$function$
;

CREATE OR REPLACE FUNCTION public.my_card()
 RETURNS TABLE(card_company text, card_number text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select b.card_company, b.card_number from public.billing b where b.customer_id = auth.uid();
$function$
;

CREATE OR REPLACE FUNCTION public.my_quote(qty integer, use_credit boolean DEFAULT false)
 RETURNS json
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select public.quote_for(auth.uid(), qty, use_credit);
$function$
;

CREATE OR REPLACE FUNCTION public.my_referrals()
 RETURNS TABLE(name_masked text, stamps integer, reward integer, joined_at timestamp with time zone)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select left(c.name,1) || '*', c.stamps, r.first_order_reward + r.member_reward, r.created_at
  from public.referrals r join public.customers c on c.id = r.invitee_id
  where r.inviter_id = auth.uid() order by r.created_at desc;
$function$
;

CREATE OR REPLACE FUNCTION public.push_daily()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r record; n int := 0; today date := (now() at time zone 'Asia/Seoul')::date;
begin
  -- 정기배송 결제 3일 전
  for r in select s.customer_id, s.next_at, s.qty, p.name pet from public.subscriptions s
      join public.customers c on c.id = s.customer_id and c.deleted_at is null
      left join lateral (select name from public.pets where customer_id = s.customer_id order by sort limit 1) p on true
      where s.active and s.next_at = today + 3 loop
    perform public.push_send(r.customer_id, 'sub3', r.next_at::text, coalesce(r.pet,'우리 아이')||' 사료가 3일 뒤 출발해요',
      to_char(r.next_at,'MM.DD')||'에 '||r.qty||'봉이 자동으로 결제돼요. 건너뛰거나 날짜를 바꾸려면 눌러 주세요.', '?open=sub');
    n := n + 1;
  end loop;
  -- 사료 떨어지기 5일 전 (정기배송이 없는 고객)
  for r in with last as (
      select distinct on (o.customer_id) o.customer_id, o.created_at, o.qty
      from public.orders o where o.status in ('paid','preparing','shipped','delivered')
      order by o.customer_id, o.created_at desc
    ), g as (select customer_id, sum(daily_grams) grams, min(name) pet from public.pets where daily_grams > 0 group by customer_id)
    select l.customer_id, g.pet, ((l.created_at at time zone 'Asia/Seoul')::date + floor(l.qty * 1200.0 / g.grams)::int) runout
    from last l join g on g.customer_id = l.customer_id
    join public.customers c on c.id = l.customer_id and c.deleted_at is null
    where not exists (select 1 from public.subscriptions s where s.customer_id = l.customer_id and s.active) loop
    if r.runout = today + 5 then
      perform public.push_send(r.customer_id, 'runout5', r.runout::text, r.pet||' 사료가 5일 뒤 떨어져요',
        '지금 주문하면 넉넉하게 도착해요. 버튼 한 번이면 끝!', '?open=order-now');
      n := n + 1;
    end if;
  end loop;
  return n;
end $function$
;

CREATE OR REPLACE FUNCTION public.push_send(cid uuid, kind text, ref text, title text, body text, url text DEFAULT ''::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
#variable_conflict use_column
declare grp text := case push_send.kind when 'shipped' then 'delivery' when 'sub3' then 'sub' when 'runout5' then 'runout' when 'answer' then 'answer' else push_send.kind end;
begin
  if not exists (select 1 from public.push_tokens where customer_id = cid) then return; end if;
  if exists (select 1 from public.customers where id = cid and notify->>grp = 'false') then return; end if;
  insert into public.push_log(customer_id, kind, ref, title, body) values (cid, push_send.kind, coalesce(push_send.ref,''), push_send.title, push_send.body)
  on conflict (customer_id, kind, ref) do nothing;
  if not found then return; end if;
  perform net.http_post(
    url := 'https://ctmmbihxmbsjpecmxpal.supabase.co/functions/v1/push',
    headers := jsonb_build_object('Content-Type','application/json',
      'x-cron-secret',(select decrypted_secret from vault.decrypted_secrets where name='cron_secret')),
    body := jsonb_build_object('action','send','customerId',cid,'title',push_send.title,'body',push_send.body,'url',push_send.url),
    timeout_milliseconds := 20000);
end $function$
;

CREATE OR REPLACE FUNCTION public.quote_for(cid uuid, qty integer, use_credit boolean)
 RETURNS json
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
end $function$
;

CREATE OR REPLACE FUNCTION public.register_push(tok text, plat text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare first_time boolean;
begin
  if auth.uid() is null or not exists (select 1 from public.customers where id = auth.uid()) then return false; end if;
  if tok is null or length(tok) < 20 or length(tok) > 4096 then raise exception 'bad token'; end if;
  first_time := not exists (select 1 from public.push_tokens where token = tok and customer_id = auth.uid());
  insert into public.push_tokens(token, customer_id, platform, updated_at)
  values (tok, auth.uid(), case when plat in ('android','ios','web') then plat else 'android' end, now())
  on conflict (token) do update set customer_id = excluded.customer_id, platform = excluded.platform, updated_at = now();
  if first_time then
    perform public.push_send(auth.uid(), 'welcome', left(md5(tok), 12), '알림이 켜졌어요 🔔',
      '배송 출발, 정기배송 결제 예정, 사료가 떨어질 때 바로 알려드릴게요.', '');
  end if;
  return true;
end $function$
;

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
    -- 마지막 주문일 다시 계산
    update public.customers set last_order_at = (select max(created_at) from public.orders
      where customer_id = c.id and id <> o.id and status in ('paid','preparing','shipped','delivered'))
    where id = c.id;
  end if;
  update public.orders set status = 'refunded', refunded_at = now(), refund_reason = reason,
    discounts = d || '{"applied":false}'::jsonb where id = o.id;
  return json_build_object('ok', true);
end $function$
;

CREATE OR REPLACE FUNCTION public.store_fcm_key(code text, sa jsonb)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'vault'
AS $function$
declare h public.key_handoff; sid uuid;
begin
  delete from public.key_handoff k where k.created_at < now() - interval '30 minutes';
  select * into h from public.key_handoff k where k.code = store_fcm_key.code;
  if h.code is null then raise exception 'invalid code'; end if;
  if sa->>'type' <> 'service_account' or sa->>'private_key' is null then raise exception 'not a service account'; end if;
  delete from public.key_handoff k where k.code = h.code;
  select id into sid from vault.secrets where name = 'fcm_service_account';
  if sid is null then perform vault.create_secret(sa::text, 'fcm_service_account');
  else perform vault.update_secret(sid, sa::text); end if;
  return 'ok';
end $function$
;

CREATE OR REPLACE FUNCTION public.touch_updated_at()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
begin new.updated_at = now(); return new; end $function$
;

CREATE OR REPLACE FUNCTION public.trg_inquiry_answered()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if new.answer is not null and old.answer is null then
    perform public.push_send(new.customer_id, 'answer', new.id::text, '문의에 답변이 왔어요',
      left(new.answer, 80), '?open=inquiries');
  end if;
  return new;
end $function$
;

CREATE OR REPLACE FUNCTION public.trg_order_shipped()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if new.tracking_no is not null and coalesce(old.tracking_no,'') = '' then
    perform public.push_send(new.customer_id, 'shipped', new.id::text, '맨슐랭이 출발했어요 🚚',
      coalesce(new.courier,'택배')||'로 보내드렸어요. 앱에서 배송 조회를 할 수 있어요.', '?open=order&id='||new.id);
  end if;
  return new;
end $function$
;

CREATE TRIGGER customers_touch BEFORE UPDATE ON public.customers FOR EACH ROW EXECUTE FUNCTION touch_updated_at();

CREATE TRIGGER inquiry_answered_push AFTER UPDATE OF answer ON public.inquiries FOR EACH ROW EXECUTE FUNCTION trg_inquiry_answered();

CREATE TRIGGER order_shipped_push AFTER UPDATE OF tracking_no ON public.orders FOR EACH ROW EXECUTE FUNCTION trg_order_shipped();

CREATE TRIGGER orders_touch BEFORE UPDATE ON public.orders FOR EACH ROW EXECUTE FUNCTION touch_updated_at();

CREATE TRIGGER pets_touch BEFORE UPDATE ON public.pets FOR EACH ROW EXECUTE FUNCTION touch_updated_at();

CREATE TRIGGER subscriptions_touch BEFORE UPDATE ON public.subscriptions FOR EACH ROW EXECUTE FUNCTION touch_updated_at();

grant INSERT, TRIGGER, SELECT, UPDATE, DELETE, TRUNCATE, REFERENCES on public.admin_customer_list to anon;

grant TRIGGER, REFERENCES, TRUNCATE, DELETE, UPDATE, SELECT, INSERT on public.admin_customer_list to authenticated;

grant SELECT, INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER on public.admin_customer_list_active to authenticated;

grant SELECT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER, INSERT on public.admin_customer_list_active to anon;

grant INSERT, TRUNCATE, DELETE, REFERENCES, TRIGGER, UPDATE, SELECT on public.admins to authenticated;

grant SELECT, UPDATE, TRUNCATE, DELETE, TRIGGER, REFERENCES, INSERT on public.admins to anon;

grant UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER, INSERT, SELECT on public.client_logs to authenticated;

grant DELETE, TRUNCATE, TRIGGER, REFERENCES, SELECT on public.customers to authenticated;

grant TRUNCATE, REFERENCES, TRIGGER, SELECT, DELETE on public.customers to anon;

grant INSERT, SELECT, UPDATE, DELETE, TRUNCATE, TRIGGER, REFERENCES on public.dormant_reasons to anon;

grant INSERT, TRIGGER, REFERENCES, TRUNCATE, DELETE, UPDATE, SELECT on public.dormant_reasons to authenticated;

grant SELECT, TRIGGER, REFERENCES, TRUNCATE, DELETE on public.inquiries to anon;

grant SELECT, TRIGGER, REFERENCES, TRUNCATE, DELETE on public.inquiries to authenticated;

grant REFERENCES, SELECT, UPDATE, DELETE, TRUNCATE, TRIGGER on public.orders to authenticated;

grant REFERENCES, TRUNCATE, DELETE, UPDATE, SELECT, TRIGGER on public.orders to anon;

grant TRIGGER, INSERT, SELECT, UPDATE, DELETE, TRUNCATE, REFERENCES on public.pet_weights to anon;

grant TRIGGER, REFERENCES, INSERT, TRUNCATE, DELETE, UPDATE, SELECT on public.pet_weights to authenticated;

grant DELETE, TRIGGER, REFERENCES, INSERT, SELECT, UPDATE, TRUNCATE on public.pets to anon;

grant TRUNCATE, REFERENCES, TRIGGER, INSERT, SELECT, UPDATE, DELETE on public.pets to authenticated;

grant INSERT, TRIGGER, REFERENCES, TRUNCATE, DELETE, UPDATE, SELECT on public.push_log to anon;

grant TRIGGER, REFERENCES, TRUNCATE, DELETE, UPDATE, SELECT, INSERT on public.push_log to authenticated;

grant SELECT, INSERT, TRIGGER, REFERENCES, TRUNCATE, DELETE, UPDATE on public.referrals to authenticated;

grant TRUNCATE, TRIGGER, INSERT, SELECT, UPDATE, DELETE, REFERENCES on public.referrals to anon;

grant REFERENCES, TRUNCATE, SELECT, DELETE, TRIGGER on public.subscriptions to anon;

grant TRIGGER, TRUNCATE, DELETE, SELECT, REFERENCES on public.subscriptions to authenticated;

grant INSERT (addr, addr2, consent, email, id, invite_code, marketing, name, notify, phone, source_coupon, source_ref, zip) on public.customers to authenticated;

grant UPDATE (addr, addr2, consent, email, invite_code, marketing, name, notify, phone, zip) on public.customers to authenticated;

grant INSERT (body, category, customer_id, order_id) on public.inquiries to authenticated;

grant UPDATE (answer, answered_at) on public.inquiries to authenticated;

grant INSERT (active, customer_id, next_at, qty, weeks) on public.subscriptions to authenticated;

grant UPDATE (active, next_at, qty, weeks) on public.subscriptions to authenticated;

grant execute on function public.admin_metrics() to authenticated;

grant execute on function public.change_order_addr(oid uuid, a jsonb) to authenticated;

grant execute on function public.claim_coupon(code text) to anon;

grant execute on function public.claim_coupon(code text) to authenticated;

grant execute on function public.claim_referral(code text) to anon;

grant execute on function public.claim_referral(code text) to authenticated;

grant execute on function public.delete_my_account() to anon;

grant execute on function public.delete_my_account() to authenticated;

grant execute on function public.is_admin() to anon;

grant execute on function public.is_admin() to authenticated;

grant execute on function public.my_card() to anon;

grant execute on function public.my_card() to authenticated;

grant execute on function public.my_quote(qty integer, use_credit boolean) to anon;

grant execute on function public.my_quote(qty integer, use_credit boolean) to authenticated;

grant execute on function public.my_referrals() to anon;

grant execute on function public.my_referrals() to authenticated;

grant execute on function public.register_push(tok text, plat text) to authenticated;

grant execute on function public.store_fcm_key(code text, sa jsonb) to anon;

grant execute on function public.store_fcm_key(code text, sa jsonb) to authenticated;

grant execute on function public.touch_updated_at() to anon;

grant execute on function public.touch_updated_at() to authenticated;

grant execute on function public.trg_inquiry_answered() to anon;

grant execute on function public.trg_inquiry_answered() to authenticated;

grant execute on function public.trg_order_shipped() to anon;

grant execute on function public.trg_order_shipped() to authenticated;

-- cron: charge-subscriptions [5 0 * * *]
-- 
--   select net.http_post(
--     url := 'https://ctmmbihxmbsjpecmxpal.supabase.co/functions/v1/charge-subscriptions',
--     headers := jsonb_build_object('Content-Type','application/json','x-region','ap-northeast-2',
--       'x-cron-secret',(select decrypted_secret from vault.decrypted_secrets where name='cron_secret')),
--     body := '{}'::jsonb, timeout_milliseconds := 60000)
-- 

-- cron: client-logs-cleanup [40 18 * * *]
--  delete from public.client_logs where created_at < now() - interval '30 days' 

-- cron: push-daily [12 1 * * *]
--  select public.push_daily() 
