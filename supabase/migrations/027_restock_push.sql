-- 2026-12-24 재입고 알림 (한 번만). 혜택 알림(광고) 수신에 동의한 고객에게만 보내요.
-- 광고성 정보라 제목에 (광고), 본문에 수신거부 방법을 넣어요. 오전 10시(한국)에 보내요.
create or replace function public.restock_push_20261224()
returns int language plpgsql security definer set search_path = public as $$
declare r record; n int := 0;
begin
  for r in select c.id from public.customers c
           where c.marketing is true
             and exists (select 1 from public.push_tokens t where t.customer_id = c.id)
  loop
    perform public.push_send(r.id, 'restock', '2026-12-24',
      '(광고) 맨슐랭 재입고됐어요 🐾',
      '기다려 주셔서 감사해요. 지금 주문하면 영업일 기준 1~2일 안에 받아요. 수신거부: 앱 메뉴 › 설정 · 알림', '');
    n := n + 1;
  end loop;
  perform cron.unschedule('restock-20261224');
  return n;
end $$;
revoke all on function public.restock_push_20261224() from public, anon, authenticated;

select cron.schedule('restock-20261224', '7 1 24 12 *', $$select public.restock_push_20261224()$$);
