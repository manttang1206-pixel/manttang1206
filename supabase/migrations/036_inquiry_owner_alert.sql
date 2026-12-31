-- 새 1:1 문의가 오면 대표님 폰(owner_alert에 등록된 계정)으로 바로 알림 — 새 주문 알림과 같은 방식
-- "보통 하루 안에 답해 드려요" 약속을 지키기 쉽게. 알림을 누르면 앱이 열리고, 답변은 관리자 화면에서.
create or replace function public.inquiry_owner_alert() returns trigger
language plpgsql security definer set search_path = public as $$
declare o record; who text;
  cat text := case new.category when 'order' then '주문' when 'delivery' then '배송' when 'return' then '교환·반품'
    when 'product' then '상품·급여' when 'pay' then '결제·쿠폰' else '기타' end;
  n int := coalesce(array_length(new.photos, 1), 0);
begin
  select name into who from public.customers where id = new.customer_id;
  for o in select customer_id from public.owner_alert loop
    perform public.push_send(o.customer_id, 'newinquiry', new.id::text,
      '💬 새 문의 · ' || cat || case when n > 0 then ' · 사진 ' || n || '장' else '' end,
      coalesce(who, '고객') || '님: ' || left(regexp_replace(new.body, '\s+', ' ', 'g'), 60) || case when length(new.body) > 60 then '…' else '' end
        || ' · 관리자 화면에서 답해 주세요', '');
  end loop;
  return new;
exception when others then return new;
end $$;
revoke all on function public.inquiry_owner_alert() from public, anon, authenticated;
drop trigger if exists inquiry_owner_alert on public.inquiries;
create trigger inquiry_owner_alert after insert on public.inquiries for each row execute function public.inquiry_owner_alert();
