-- 폰을 바꾸거나 앱을 다시 깔아도 계정을 이어 쓰는 1회용 코드
-- 기존 폰(설정 → 다른 폰으로 옮기기) 또는 관리자(폰 분실 시, 본인 확인 후)가 만들고, 새 폰 첫 화면에서 입력해요.
create table if not exists public.transfer_codes (
  code text primary key,
  customer_id uuid not null references public.customers(id) on delete cascade,
  created_by text not null default 'self',
  created_at timestamptz not null default now(),
  expires_at timestamptz not null
);
alter table public.transfer_codes enable row level security;
revoke all on public.transfer_codes from anon, authenticated, public;
create index if not exists transfer_codes_customer on public.transfer_codes(customer_id);
-- 잘못 입력 횟수 제한용
create table if not exists public.transfer_attempts (ip text not null, at timestamptz not null default now());
alter table public.transfer_attempts enable row level security;
revoke all on public.transfer_attempts from anon, authenticated, public;
create index if not exists transfer_attempts_ip on public.transfer_attempts(ip, at);
