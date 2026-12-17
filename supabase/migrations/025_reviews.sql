-- 보호자 후기: 실제 구매한 고객만 쓰고, 관리자가 승인한 후기만 앱에 보여요 (꾸며낸 후기 없음)
create table if not exists public.reviews (
  id uuid primary key default gen_random_uuid(),
  customer_id uuid not null default auth.uid() references public.customers(id) on delete cascade,
  rating int not null check (rating between 1 and 5),
  body text not null check (char_length(body) between 5 and 500),
  photo text check (photo is null or (photo like 'data:image/jpeg;base64,%' and char_length(photo) <= 400000)),
  pet_name text check (char_length(pet_name) <= 30),
  pet_breed text check (char_length(pet_breed) <= 30),
  pet_kg numeric check (pet_kg is null or (pet_kg > 0 and pet_kg < 100)),
  approved boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint reviews_one_per_customer unique (customer_id)
);
alter table public.reviews enable row level security;
revoke all on public.reviews from anon, authenticated, public;
grant select, delete on public.reviews to authenticated;
grant insert (customer_id, rating, body, photo, pet_name, pet_breed, pet_kg) on public.reviews to authenticated;
grant update (rating, body, photo, pet_name, pet_breed, pet_kg, approved) on public.reviews to authenticated;

-- 자기 후기 / 관리자는 전부
drop policy if exists reviews_read on public.reviews;
create policy reviews_read on public.reviews for select using (customer_id = auth.uid() or public.is_admin());
-- 결제한 주문이 있는 고객만 쓸 수 있어요
drop policy if exists reviews_insert on public.reviews;
create policy reviews_insert on public.reviews for insert to authenticated with check (
  customer_id = auth.uid() and exists (select 1 from public.orders o where o.customer_id = auth.uid()
    and o.status in ('paid','preparing','shipped','delivered')));
drop policy if exists reviews_update on public.reviews;
create policy reviews_update on public.reviews for update using (customer_id = auth.uid() or public.is_admin())
  with check (customer_id = auth.uid() or public.is_admin());
drop policy if exists reviews_delete on public.reviews;
create policy reviews_delete on public.reviews for delete using (customer_id = auth.uid() or public.is_admin());

-- 고객이 고치면 다시 승인 대기 (고객은 approved 를 직접 켤 수 없어요)
create or replace function public.reviews_guard() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is not null and not public.is_admin() then   -- 고객만 막아요 (관리자·서버는 그대로)
    if tg_op = 'INSERT' then new.approved := false;
    elsif new.rating is distinct from old.rating or new.body is distinct from old.body or new.photo is distinct from old.photo
          or new.approved is distinct from old.approved then
      new.approved := false;
    end if;
  end if;
  new.updated_at := now();
  return new;
end $$;
drop trigger if exists reviews_guard on public.reviews;
create trigger reviews_guard before insert or update on public.reviews for each row execute function public.reviews_guard();

-- 앱에 보여줄 승인된 후기 (이름은 가려요). 가입 전 손님도 볼 수 있어요.
create or replace function public.public_reviews(lim int default 20) returns json
language sql stable security definer set search_path = public as $$
  select json_build_object(
    'count', (select count(*) from public.reviews where approved),
    'avg', (select round(avg(rating)::numeric, 1) from public.reviews where approved),
    'items', coalesce((select json_agg(x) from (
      select r.id, r.rating, r.body, r.photo, r.pet_name, r.pet_breed, r.pet_kg, r.created_at,
             left(coalesce(c.name, '고객'), 1) || '**' as who
      from public.reviews r join public.customers c on c.id = r.customer_id and c.deleted_at is null
      where r.approved order by r.created_at desc limit least(greatest(lim, 1), 50)) x), '[]'::json));
$$;
grant execute on function public.public_reviews(int) to anon, authenticated;
