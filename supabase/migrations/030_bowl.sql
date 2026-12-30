-- =====================================================================
-- 완밥 인증: 하루 한 번 빈 밥그릇 사진 · 응원 · 신고 · 차단 · 랜덤 시간 알림
-- 여러 번 실행해도 안전해요.
-- =====================================================================

-- ---------- 사진 저장소 (공개 읽기, 본인 폴더에만 올리기·지우기) ----------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('bowls', 'bowls', true, 800000, array['image/jpeg'])
on conflict (id) do update set public = true, file_size_limit = 800000, allowed_mime_types = array['image/jpeg'];

drop policy if exists bowls_own_write on storage.objects;
create policy bowls_own_write on storage.objects for insert to authenticated
  with check (bucket_id = 'bowls' and (storage.foldername(name))[1] = auth.uid()::text);
drop policy if exists bowls_own_delete on storage.objects;
create policy bowls_own_delete on storage.objects for delete to authenticated
  using (bucket_id = 'bowls' and ((storage.foldername(name))[1] = auth.uid()::text or public.is_admin()));

-- ---------- 글 ----------
create table if not exists public.bowl_posts (
  id uuid primary key default gen_random_uuid(),
  customer_id uuid not null default auth.uid() references public.customers(id) on delete cascade,
  day date not null default (now() at time zone 'Asia/Seoul')::date,
  pet_name text check (char_length(pet_name) <= 20),
  pet_breed text check (char_length(pet_breed) <= 30),
  photo_path text not null check (char_length(photo_path) <= 200),
  caption text check (char_length(caption) <= 60),
  on_time boolean not null default false,
  hidden boolean not null default false,
  reports int not null default 0,
  created_at timestamptz not null default now(),
  unique (customer_id, day)
);
create index if not exists bowl_posts_created_idx on public.bowl_posts(created_at desc);
alter table public.bowl_posts enable row level security;
revoke all on public.bowl_posts from anon, authenticated;
grant select, delete on public.bowl_posts to authenticated;
grant update (hidden) on public.bowl_posts to authenticated;
drop policy if exists bowl_posts_own_read on public.bowl_posts;
create policy bowl_posts_own_read on public.bowl_posts for select using (customer_id = auth.uid() or public.is_admin());
drop policy if exists bowl_posts_own_delete on public.bowl_posts;
create policy bowl_posts_own_delete on public.bowl_posts for delete using (customer_id = auth.uid() or public.is_admin());
drop policy if exists bowl_posts_admin_update on public.bowl_posts;
create policy bowl_posts_admin_update on public.bowl_posts for update using (public.is_admin());

create table if not exists public.bowl_cheers (
  post_id uuid not null references public.bowl_posts(id) on delete cascade,
  customer_id uuid not null default auth.uid() references public.customers(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (post_id, customer_id)
);
alter table public.bowl_cheers enable row level security;
revoke all on public.bowl_cheers from anon, authenticated;

create table if not exists public.bowl_reports (
  post_id uuid not null references public.bowl_posts(id) on delete cascade,
  customer_id uuid not null references public.customers(id) on delete cascade,
  reason text check (char_length(reason) <= 40),
  created_at timestamptz not null default now(),
  primary key (post_id, customer_id)
);
alter table public.bowl_reports enable row level security;
revoke all on public.bowl_reports from anon, authenticated;
drop policy if exists bowl_reports_admin on public.bowl_reports;
create policy bowl_reports_admin on public.bowl_reports for select using (public.is_admin());
grant select on public.bowl_reports to authenticated;

create table if not exists public.bowl_blocks (
  customer_id uuid not null references public.customers(id) on delete cascade,
  blocked uuid not null references public.customers(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (customer_id, blocked)
);
alter table public.bowl_blocks enable row level security;
revoke all on public.bowl_blocks from anon, authenticated;

-- 오늘의 알림 시간 (매일 점심 또는 저녁 중 무작위)
create table if not exists public.bowl_slots (
  day date primary key,
  at timestamptz not null,
  sent boolean not null default false
);
alter table public.bowl_slots enable row level security;
revoke all on public.bowl_slots from anon, authenticated;

-- ---------- 연속 기록 ----------
create or replace function public.bowl_streak(cid uuid) returns int
language sql stable security definer set search_path = public as $$
  with d as (select distinct day from public.bowl_posts where customer_id = cid and not hidden),
  g as (select day, day - (row_number() over (order by day))::int grp from d),
  isl as (select max(day) mx, count(*)::int n from g group by grp)
  select coalesce((select n from isl where mx >= (now() at time zone 'Asia/Seoul')::date - 1 order by mx desc limit 1), 0)
$$;
revoke all on function public.bowl_streak(uuid) from public, anon, authenticated;

-- ---------- 올리기 ----------
create or replace function public.bowl_post(path text, pet text, breed text, cap text) returns json
language plpgsql security definer set search_path = public as $$
declare me uuid := auth.uid(); today date := (now() at time zone 'Asia/Seoul')::date; slot timestamptz; pid uuid; ot boolean := false;
begin
  if me is null or not exists (select 1 from public.customers where id = me and deleted_at is null) then raise exception '로그인이 필요해요'; end if;
  if path is null or split_part(path, '/', 1) <> me::text then raise exception '사진을 다시 올려 주세요'; end if;
  select at into slot from public.bowl_slots where day = today and sent;
  if slot is not null and now() between slot and slot + interval '15 minutes' then ot := true; end if;
  insert into public.bowl_posts(customer_id, day, pet_name, pet_breed, photo_path, caption, on_time)
  values (me, today, left(nullif(trim(pet), ''), 20), left(nullif(trim(breed), ''), 30), path, left(nullif(trim(cap), ''), 60), ot)
  on conflict (customer_id, day) do update set photo_path = excluded.photo_path, caption = excluded.caption,
    pet_name = excluded.pet_name, pet_breed = excluded.pet_breed, created_at = now(),
    on_time = public.bowl_posts.on_time or excluded.on_time, hidden = false, reports = 0
  returning id into pid;
  delete from public.bowl_reports where post_id = pid;
  return json_build_object('id', pid, 'on_time', ot, 'streak', public.bowl_streak(me));
end $$;
revoke all on function public.bowl_post(text, text, text, text) from public, anon;
grant execute on function public.bowl_post(text, text, text, text) to authenticated;

-- ---------- 피드 (숨김·차단 제외, 작성자 id는 내보내지 않아요) ----------
create or replace function public.bowl_feed(before timestamptz default null, lim int default 20) returns json
language sql stable security definer set search_path = public as $$
  select coalesce(json_agg(x order by x.created_at desc), '[]'::json) from (
    select p.id, p.pet_name, p.pet_breed, p.photo_path, p.caption, p.on_time, p.created_at,
      (p.customer_id = auth.uid()) mine,
      public.bowl_streak(p.customer_id) streak,
      (select count(*) from public.bowl_cheers c where c.post_id = p.id)::int cheers,
      exists (select 1 from public.bowl_cheers c where c.post_id = p.id and c.customer_id = auth.uid()) cheered
    from public.bowl_posts p
    join public.customers cu on cu.id = p.customer_id and cu.deleted_at is null
    where not p.hidden
      and (before is null or p.created_at < before)
      and not exists (select 1 from public.bowl_blocks b where b.customer_id = auth.uid() and b.blocked = p.customer_id)
      and not exists (select 1 from public.bowl_reports r where r.post_id = p.id and r.customer_id = auth.uid())
    order by p.created_at desc
    limit least(greatest(coalesce(lim, 20), 1), 40)
  ) x
$$;
revoke all on function public.bowl_feed(timestamptz, int) from public, anon;
grant execute on function public.bowl_feed(timestamptz, int) to authenticated;

-- ---------- 내 기록 ----------
create or replace function public.bowl_me() returns json
language sql stable security definer set search_path = public as $$
  select json_build_object(
    'streak', public.bowl_streak(auth.uid()),
    'total', (select count(*) from public.bowl_posts where customer_id = auth.uid())::int,
    'on_time', (select count(*) from public.bowl_posts where customer_id = auth.uid() and on_time)::int,
    'today', exists (select 1 from public.bowl_posts where customer_id = auth.uid() and day = (now() at time zone 'Asia/Seoul')::date),
    'year_total', (select count(*) from public.bowl_posts where customer_id = auth.uid() and extract(year from day) = extract(year from (now() at time zone 'Asia/Seoul')))::int,
    'best', coalesce((select max(n) from (select count(*) n from (
        select day, day - (row_number() over (order by day))::int grp from public.bowl_posts where customer_id = auth.uid()) s group by grp) z), 0)::int,
    'cheers', (select count(*) from public.bowl_cheers c join public.bowl_posts p on p.id = c.post_id where p.customer_id = auth.uid())::int
  )
$$;
revoke all on function public.bowl_me() from public, anon;
grant execute on function public.bowl_me() to authenticated;

-- ---------- 응원 (누르면 켜고, 다시 누르면 꺼요) ----------
create or replace function public.bowl_cheer(pid uuid) returns json
language plpgsql security definer set search_path = public as $$
declare me uuid := auth.uid(); on_ boolean;
begin
  if me is null then raise exception '로그인이 필요해요'; end if;
  if not exists (select 1 from public.bowl_posts where id = pid and not hidden) then raise exception '없는 글이에요'; end if;
  delete from public.bowl_cheers where post_id = pid and customer_id = me;
  if not found then insert into public.bowl_cheers(post_id, customer_id) values (pid, me); on_ := true; else on_ := false; end if;
  return json_build_object('on', on_, 'n', (select count(*) from public.bowl_cheers where post_id = pid));
end $$;
revoke all on function public.bowl_cheer(uuid) from public, anon;
grant execute on function public.bowl_cheer(uuid) to authenticated;

-- ---------- 신고 (3명이 신고하면 바로 숨겨지고, 대표님께 알림) ----------
create or replace function public.bowl_report(pid uuid, why text) returns json
language plpgsql security definer set search_path = public as $$
declare me uuid := auth.uid(); n int; owner uuid;
begin
  if me is null then raise exception '로그인이 필요해요'; end if;
  select customer_id into owner from public.bowl_posts where id = pid;
  if owner is null then raise exception '없는 글이에요'; end if;
  if owner = me then raise exception '내 글은 신고할 수 없어요'; end if;
  insert into public.bowl_reports(post_id, customer_id, reason) values (pid, me, left(why, 40)) on conflict do nothing;
  select count(*) into n from public.bowl_reports where post_id = pid;
  update public.bowl_posts set reports = n, hidden = hidden or n >= 3 where id = pid;
  begin
    perform public.push_send(a.customer_id, 'bowl_report', pid::text, '완밥 피드 신고가 들어왔어요',
      '신고 ' || n || '건' || case when n >= 3 then ' · 자동으로 숨겼어요' else '' end || ' · 관리자 화면에서 확인해 주세요', '')
    from public.owner_alert a;
  exception when others then null;
  end;
  return json_build_object('ok', true);
end $$;
revoke all on function public.bowl_report(uuid, text) from public, anon;
grant execute on function public.bowl_report(uuid, text) to authenticated;

-- ---------- 이 보호자 글 안 보기 ----------
create or replace function public.bowl_block(pid uuid) returns json
language plpgsql security definer set search_path = public as $$
declare me uuid := auth.uid(); who uuid;
begin
  if me is null then raise exception '로그인이 필요해요'; end if;
  select customer_id into who from public.bowl_posts where id = pid;
  if who is null or who = me then raise exception '차단할 수 없어요'; end if;
  insert into public.bowl_blocks(customer_id, blocked) values (me, who) on conflict do nothing;
  return json_build_object('ok', true);
end $$;
revoke all on function public.bowl_block(uuid) from public, anon;
grant execute on function public.bowl_block(uuid) to authenticated;

create or replace function public.bowl_unblock_all() returns void
language sql security definer set search_path = public as $$
  delete from public.bowl_blocks where customer_id = auth.uid()
$$;
revoke all on function public.bowl_unblock_all() from public, anon;
grant execute on function public.bowl_unblock_all() to authenticated;

-- ---------- 관리자: 신고 많은 순 / 최근 글 ----------
create or replace function public.admin_bowl_list(only_reported boolean default false) returns json
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'forbidden'; end if;
  return (select coalesce(json_agg(x order by x.reports desc, x.created_at desc), '[]'::json) from (
    select p.id, p.pet_name, p.pet_breed, p.photo_path, p.caption, p.hidden, p.reports, p.created_at, c.name owner_name,
      (select string_agg(coalesce(r.reason, ''), ', ') from public.bowl_reports r where r.post_id = p.id) reasons
    from public.bowl_posts p join public.customers c on c.id = p.customer_id
    where (not only_reported or p.reports > 0)
    order by p.reports desc, p.created_at desc limit 100) x);
end $$;
revoke all on function public.admin_bowl_list(boolean) from public, anon;
grant execute on function public.admin_bowl_list(boolean) to authenticated;

-- ---------- 매일 무작위 시간 알림: "지금 밥그릇 찍을 시간!" ----------
create or replace function public.bowl_push_tick() returns int
language plpgsql security definer set search_path = public as $$
declare today date := (now() at time zone 'Asia/Seoul')::date; s public.bowl_slots; r record; n int := 0;
begin
  insert into public.bowl_slots(day, at)
  values (today, (today::timestamp + case when random() < 0.5 then interval '12 hours' else interval '18 hours' end
                  + (floor(random() * 90) || ' minutes')::interval) at time zone 'Asia/Seoul')
  on conflict (day) do nothing;
  select * into s from public.bowl_slots where day = today;
  if s.sent or now() < s.at then return 0; end if;
  update public.bowl_slots set sent = true where day = today;
  -- 최근 2주 안에 한 번이라도 올린 회원 중 오늘 아직 안 올린 사람
  for r in select distinct p.customer_id, (select name from public.pets where customer_id = p.customer_id order by sort limit 1) pet
      from public.bowl_posts p join public.customers c on c.id = p.customer_id and c.deleted_at is null
      where p.day >= today - 14
        and not exists (select 1 from public.bowl_posts t where t.customer_id = p.customer_id and t.day = today) loop
    perform public.push_send(r.customer_id, 'bowl', today::text, '🍽 지금 밥그릇 찍을 시간!',
      coalesce(r.pet, '우리 아이') || ' 밥 다 먹으면 빈 그릇 한 장 · 15분 안에 올리면 ⚡번개 배지', '?open=bowl');
    n := n + 1;
  end loop;
  return n;
end $$;
revoke all on function public.bowl_push_tick() from public, anon, authenticated;

select cron.unschedule('bowl-push') where exists (select 1 from cron.job where jobname = 'bowl-push');
select cron.schedule('bowl-push', '*/5 3-11 * * *', $$ select public.bowl_push_tick() $$);

-- ---------- 탈퇴하면 완밥 기록도 지워요 ----------
create or replace function public.delete_my_account() returns json
language plpgsql security definer set search_path = public as $$
declare me uuid := auth.uid();
begin
  if me is null then raise exception 'not signed in'; end if;
  delete from public.pets where customer_id = me;
  delete from public.subscriptions where customer_id = me;
  delete from public.billing where customer_id = me;
  delete from public.dormant_reasons where customer_id = me;
  delete from public.bowl_posts where customer_id = me;
  delete from public.bowl_cheers where customer_id = me;
  delete from public.bowl_reports where customer_id = me;
  delete from public.bowl_blocks where customer_id = me or blocked = me;
  update public.customers set
    name = '탈퇴 회원', phone = '', email = null, zip = null, addr = null, addr2 = null,
    marketing = false, consent = jsonb_build_object('deleted_at', now()),
    invite_code = null, credit = 0, tickets = 0, deleted_at = now()
  where id = me;
  return json_build_object('ok', true);
end $$;
