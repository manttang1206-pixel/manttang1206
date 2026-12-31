-- 1:1 문의 보호 (2026-12-31)
--  · 새 문의마다 대표님 폰으로 알림이 가요(036) → 한 계정이 짧은 시간에 수백 건 보내면 알림 폭탄이 돼요. 하루 10건까지.
--  · 문의에 붙이는 주문은 내 주문만 (남의 주문 id를 붙여 관리자 화면을 헷갈리게 하지 못하게)
--  · 탈퇴한 계정은 문의 불가
create or replace function public.inquiry_guard() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if public.is_admin() then return new; end if;
  if exists (select 1 from public.customers where id = new.customer_id and deleted_at is not null) then
    raise exception '탈퇴한 계정이에요. 고객센터(카카오톡·전화)로 연락 주세요';
  end if;
  if (select count(*) from public.inquiries where customer_id = new.customer_id and created_at > now() - interval '24 hours') >= 10 then
    raise exception '문의는 하루 10건까지 보낼 수 있어요. 급하면 카카오톡이나 전화로 연락 주세요';
  end if;
  if new.order_id is not null and not exists (select 1 from public.orders where id = new.order_id and customer_id = new.customer_id) then
    raise exception '내 주문에만 문의를 붙일 수 있어요';
  end if;
  return new;
end $$;
revoke all on function public.inquiry_guard() from public, anon, authenticated;
drop trigger if exists inquiry_guard on public.inquiries;
create trigger inquiry_guard before insert on public.inquiries for each row execute function public.inquiry_guard();
