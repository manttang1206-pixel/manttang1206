-- 정기배송 결제 실패 횟수 초기화
-- 1) 고객이 멈춘 정기배송을 다시 켜면 실패 횟수를 0으로 (안 그러면 다시 켜자마자 한 번 실패로 바로 멈춰요)
-- 2) 카드를 새로 등록하면 실패 횟수를 0으로 (새 카드로 다음 날 아침 다시 결제)
create or replace function public.sub_reactivate_reset() returns trigger
language plpgsql set search_path = public as $$
begin
  if new.active and (tg_op = 'INSERT' or not old.active) then new.fail_count := 0; end if;
  return new;
end $$;
drop trigger if exists sub_reactivate_reset on public.subscriptions;
create trigger sub_reactivate_reset before insert or update on public.subscriptions
  for each row execute function public.sub_reactivate_reset();

create or replace function public.billing_reset_fail() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  update public.subscriptions set fail_count = 0 where customer_id = new.customer_id and fail_count > 0;
  return new;
end $$;
drop trigger if exists billing_reset_fail on public.billing;
create trigger billing_reset_fail after insert or update of billing_key on public.billing
  for each row execute function public.billing_reset_fail();
