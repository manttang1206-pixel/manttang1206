-- 배송 중 3일이 지나면 자동으로 '배송 완료' (관리자가 일일이 안 바꿔도 돼요)
-- 아직 후기를 안 쓴 고객에게는 "잘 받으셨나요?" 알림 한 번 (kind 'shipped' 그룹이라 '배송 알림'을 끈 고객은 안 가요)
create or replace function public.cleanup_daily()
 returns json language plpgsql security definer set search_path to 'public', 'auth' as $function$
declare a int; o int; d int; r record;
begin
  delete from auth.users u where u.is_anonymous and u.created_at < now() - interval '30 days'
    and not exists (select 1 from public.customers c where c.id = u.id);
  get diagnostics a = row_count;
  update public.orders set status = 'canceled', updated_at = now()
    where status = 'pending' and created_at < now() - interval '7 days';
  get diagnostics o = row_count;
  d := 0;
  for r in update public.orders set status = 'delivered'
      where status = 'shipped' and updated_at < now() - interval '3 days'
      returning id, customer_id loop
    d := d + 1;
    if not exists (select 1 from public.reviews where customer_id = r.customer_id) then
      perform public.push_send(r.customer_id, 'shipped', 'dlv-' || r.id::text, '맨슐랭 잘 받으셨나요? 🐾',
        '아이가 잘 먹는 모습을 후기로 남겨 주세요. 다른 보호자님께 큰 도움이 돼요', '?open=order&id=' || r.id);
    end if;
  end loop;
  delete from public.transfer_codes where expires_at < now();
  delete from public.transfer_attempts where at < now() - interval '1 day';
  return json_build_object('anon_deleted', a, 'pending_canceled', o, 'auto_delivered', d);
end $function$;
