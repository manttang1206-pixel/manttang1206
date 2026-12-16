-- 명함 쿠폰: 사장님이 발급한 번호만, 번호마다 1번만 쓸 수 있어요
-- (이전에는 형식만 맞으면 아무 번호나 통과 → 앱을 다시 깔면 30,000원 쿠폰을 계속 받을 수 있었어요)
create table if not exists public.coupon_codes (
  code text primary key check (code ~ '^MJ-[A-Z0-9]{4}-[A-Z0-9]{4}$'),
  batch text,
  created_at timestamptz not null default now(),
  used_by uuid references public.customers(id) on delete set null,
  used_at timestamptz
);
alter table public.coupon_codes enable row level security;
revoke all on public.coupon_codes from anon, authenticated, public;
drop policy if exists coupon_codes_admin on public.coupon_codes;
create policy coupon_codes_admin on public.coupon_codes for select using (public.is_admin());
grant select on public.coupon_codes to authenticated;

create or replace function public.norm_coupon(code text) returns text language sql immutable as $$
  select case when upper(coalesce(code,'')) ~ '^MJ-?[A-Z0-9]{4}-?[A-Z0-9]{4}$'
    then 'MJ-' || substr(replace(upper(code),'-',''),3,4) || '-' || substr(replace(upper(code),'-',''),7,4) end
$$;

-- 가입 전에 번호 확인 (쓸 수 있으면 true)
create or replace function public.check_coupon(code text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.coupon_codes k where k.code = public.norm_coupon(check_coupon.code) and k.used_by is null)
$$;
revoke all on function public.check_coupon(text) from public;
grant execute on function public.check_coupon(text) to anon, authenticated;

create or replace function public.claim_coupon(code text) returns json
language plpgsql security definer set search_path = public as $$
declare c public.customers; n text := public.norm_coupon(claim_coupon.code);
begin
  select * into c from public.customers where id = auth.uid() for update;
  if c.id is null then raise exception 'no customer'; end if;
  if c.coupon_expires_at is not null then
    return json_build_object('stamps', c.stamps, 'tickets', c.tickets, 'coupon_expires_at', c.coupon_expires_at);
  end if;
  if n is null then raise exception 'invalid coupon'; end if;
  update public.coupon_codes k set used_by = c.id, used_at = now() where k.code = n and k.used_by is null;
  if not found then raise exception 'coupon not available'; end if;
  update public.customers
     set source_coupon = n, tickets = 3, stamps = greatest(stamps, 1),
         first_order_at = coalesce(first_order_at, now()), coupon_expires_at = now() + interval '60 days'
   where id = auth.uid() returning * into c;
  return json_build_object('stamps', c.stamps, 'tickets', c.tickets, 'coupon_expires_at', c.coupon_expires_at);
end $$;

-- 관리자: 쿠폰 번호 만들기 (헷갈리는 글자 0·O·1·I 빼고)
create or replace function public.admin_make_coupons(n int, batch text) returns setof text
language plpgsql security definer set search_path = public as $$
declare a text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'; k text; made int := 0;
begin
  if not public.is_admin() then raise exception 'admin only'; end if;
  if n < 1 or n > 2000 then raise exception '1~2000개까지 만들 수 있어요'; end if;
  while made < n loop
    k := 'MJ-' || (select string_agg(substr(a, 1 + floor(random()*32)::int, 1), '') from generate_series(1,4))
         || '-' || (select string_agg(substr(a, 1 + floor(random()*32)::int, 1), '') from generate_series(1,4));
    begin
      insert into public.coupon_codes(code, batch) values (k, nullif(trim(admin_make_coupons.batch),''));
      made := made + 1; return next k;
    exception when unique_violation then null;
    end;
  end loop;
end $$;
revoke all on function public.admin_make_coupons(int, text) from public, anon;
grant execute on function public.admin_make_coupons(int, text) to authenticated;
