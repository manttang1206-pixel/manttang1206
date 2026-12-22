-- 새 주문 알림: 주문이 '결제 완료'가 되는 순간 대표님 폰(앱 알림)으로 보내요.
-- 받을 사람은 owner_alert 표에 고객 id로 넣어요 (대표님이 앱에서 쓰는 계정).
create table if not exists public.owner_alert (customer_id uuid primary key references public.customers(id) on delete cascade);
alter table public.owner_alert enable row level security;   -- 정책 없음 = 앱에서 읽기·쓰기 불가
revoke all on public.owner_alert from anon, authenticated;

create or replace function public.order_paid_alert()
returns trigger language plpgsql security definer set search_path = public as $$
declare o record; who text; addr text;
begin
  if new.status <> 'paid' or (tg_op = 'UPDATE' and old.status = 'paid') then return new; end if;
  select name into who from public.customers where id = new.customer_id;
  addr := coalesce(split_part(coalesce(new.addr_snapshot->>'addr',''),' ',1)||' '||split_part(coalesce(new.addr_snapshot->>'addr',''),' ',2),'');
  for o in select customer_id from public.owner_alert loop
    perform public.push_send(o.customer_id, 'neworder', new.id::text,
      '🔔 새 주문 · '||new.qty||'봉 '||to_char(new.amount,'FM999,999,999')||'원',
      coalesce(who,'고객')||'님'||case when new.is_subscription then ' · 정기배송' else '' end||case when trim(addr)<>'' then ' · '||trim(addr) else '' end||' · 관리자 화면에서 확인하세요', '');
  end loop;
  return new;
exception when others then return new;   -- 알림이 실패해도 주문은 절대 막지 않아요
end $$;
revoke all on function public.order_paid_alert() from public, anon, authenticated;

drop trigger if exists order_paid_alert on public.orders;
create trigger order_paid_alert after insert or update of status on public.orders
  for each row execute function public.order_paid_alert();

insert into public.owner_alert values ('0fd022d4-044c-4bcc-86e8-b311a0577b92') on conflict do nothing;
