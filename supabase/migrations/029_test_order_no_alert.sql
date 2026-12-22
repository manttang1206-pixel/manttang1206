-- 토스 심사용 계정의 테스트 주문(discounts.test)은 대표님 새 주문 알림을 보내지 않아요
create or replace function public.order_paid_alert()
returns trigger language plpgsql security definer set search_path = public as $$
declare o record; who text; addr text;
begin
  if new.status <> 'paid' or (tg_op = 'UPDATE' and old.status = 'paid') then return new; end if;
  if coalesce(new.discounts->>'test','') = 'true' then return new; end if;
  select name into who from public.customers where id = new.customer_id;
  addr := coalesce(split_part(coalesce(new.addr_snapshot->>'addr',''),' ',1)||' '||split_part(coalesce(new.addr_snapshot->>'addr',''),' ',2),'');
  for o in select customer_id from public.owner_alert loop
    perform public.push_send(o.customer_id, 'neworder', new.id::text,
      '🔔 새 주문 · '||new.qty||'봉 '||to_char(new.amount,'FM999,999,999')||'원',
      coalesce(who,'고객')||'님'||case when new.is_subscription then ' · 정기배송' else '' end||case when trim(addr)<>'' then ' · '||trim(addr) else '' end||' · 관리자 화면에서 확인하세요', '');
  end loop;
  return new;
exception when others then return new;
end $$;
revoke all on function public.order_paid_alert() from public, anon, authenticated;
