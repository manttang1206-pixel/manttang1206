-- =====================================================================
-- 맨슐랭 푸시 알림 (Firebase Cloud Messaging)
-- 여러 번 실행해도 안전해요.
-- =====================================================================

-- ---------- 알림 받을 폰 ----------
create table if not exists public.push_tokens (
  token text primary key,
  customer_id uuid not null references public.customers(id) on delete cascade,
  platform text not null default 'android' check (platform in ('android','ios','web')),
  updated_at timestamptz not null default now()
);
create index if not exists push_tokens_customer_idx on public.push_tokens(customer_id);
alter table public.push_tokens enable row level security;
revoke all on public.push_tokens from anon, authenticated;

-- 앱이 켜질 때 이 폰의 알림 주소를 등록해요 (다른 고객 것이었으면 이 고객으로 옮겨요)
create or replace function public.register_push(tok text, plat text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null or not exists (select 1 from public.customers where id = auth.uid()) then return; end if;
  if tok is null or length(tok) < 20 or length(tok) > 4096 then raise exception 'bad token'; end if;
  insert into public.push_tokens(token, customer_id, platform, updated_at)
  values (tok, auth.uid(), case when plat in ('android','ios','web') then plat else 'android' end, now())
  on conflict (token) do update set customer_id = excluded.customer_id, platform = excluded.platform, updated_at = now();
end $$;
revoke all on function public.register_push(text, text) from public, anon;
grant execute on function public.register_push(text, text) to authenticated;

-- ---------- 보낸 알림 기록 (같은 알림을 두 번 보내지 않게) ----------
create table if not exists public.push_log (
  id bigserial primary key,
  customer_id uuid references public.customers(id) on delete cascade,
  kind text not null,
  ref text not null default '',
  title text, body text,
  sent int not null default 0,
  created_at timestamptz not null default now(),
  unique (customer_id, kind, ref)
);
alter table public.push_log enable row level security;
drop policy if exists push_log_admin on public.push_log;
create policy push_log_admin on public.push_log for select using (public.is_admin());

-- ---------- FCM 서버 열쇠: 맥에서 한 번만 직접 넣어요 (채팅·코드에 남지 않게) ----------
create table if not exists public.key_handoff (
  code text primary key,
  created_at timestamptz not null default now()
);
alter table public.key_handoff enable row level security;
revoke all on public.key_handoff from anon, authenticated;

create or replace function public.store_fcm_key(code text, sa jsonb) returns text
language plpgsql security definer set search_path = public, vault as $$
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
end $$;
revoke all on function public.store_fcm_key(text, jsonb) from public;
grant execute on function public.store_fcm_key(text, jsonb) to anon, authenticated;

-- 서버 함수(service_role)만 열쇠를 읽어요
create or replace function public.fcm_service_account() returns text
language sql stable security definer set search_path = public, vault as $$
  select decrypted_secret from vault.decrypted_secrets where name = 'fcm_service_account';
$$;
revoke all on function public.fcm_service_account() from public, anon, authenticated;
grant execute on function public.fcm_service_account() to service_role;

-- ---------- 알림 보내기 (DB 안에서 push 함수를 불러요) ----------
create or replace function public.push_send(cid uuid, kind text, ref text, title text, body text, url text default '')
returns void language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from public.push_tokens where customer_id = cid) then return; end if;
  insert into public.push_log(customer_id, kind, ref, title, body) values (cid, kind, coalesce(ref,''), title, body)
  on conflict (customer_id, kind, ref) do nothing;
  if not found then return; end if;   -- 이미 보낸 알림
  perform net.http_post(
    url := 'https://ctmmbihxmbsjpecmxpal.supabase.co/functions/v1/push',
    headers := jsonb_build_object('Content-Type','application/json',
      'x-cron-secret',(select decrypted_secret from vault.decrypted_secrets where name='cron_secret')),
    body := jsonb_build_object('action','send','customerId',cid,'title',title,'body',body,'url',url),
    timeout_milliseconds := 20000);
end $$;
revoke all on function public.push_send(uuid, text, text, text, text, text) from public, anon, authenticated;

-- 송장이 들어가면: 배송 출발 알림
create or replace function public.trg_order_shipped() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.tracking_no is not null and coalesce(old.tracking_no,'') = '' then
    perform public.push_send(new.customer_id, 'shipped', new.id::text, '맨슐랭이 출발했어요 🚚',
      coalesce(new.courier,'택배')||'로 보내드렸어요. 앱에서 배송 조회를 할 수 있어요.', '?open=order&id='||new.id);
  end if;
  return new;
end $$;
drop trigger if exists order_shipped_push on public.orders;
create trigger order_shipped_push after update of tracking_no on public.orders
  for each row execute function public.trg_order_shipped();

-- 문의에 답변이 달리면
create or replace function public.trg_inquiry_answered() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.answer is not null and old.answer is null then
    perform public.push_send(new.customer_id, 'answer', new.id::text, '문의에 답변이 왔어요',
      left(new.answer, 80), '?open=inquiries');
  end if;
  return new;
end $$;
drop trigger if exists inquiry_answered_push on public.inquiries;
create trigger inquiry_answered_push after update of answer on public.inquiries
  for each row execute function public.trg_inquiry_answered();

-- ---------- 매일 아침 알림: 정기배송 결제 3일 전 · 사료 떨어지기 5일 전 ----------
create or replace function public.push_daily() returns int
language plpgsql security definer set search_path = public as $$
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
end $$;
revoke all on function public.push_daily() from public, anon, authenticated;

-- 매일 오전 10:12 (한국 시간) = 01:12 UTC
select cron.unschedule('push-daily') where exists (select 1 from cron.job where jobname = 'push-daily');
select cron.schedule('push-daily', '12 1 * * *', $$ select public.push_daily() $$);
