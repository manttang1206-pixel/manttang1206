-- 강아지 생일 아침 알림 (매일 push-daily 안에서 함께 실행)
CREATE OR REPLACE FUNCTION public.push_daily()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
  -- 강아지 생일 (2월 29일생은 평년엔 2월 28일)
  for r in select p.id, p.customer_id, p.name, p.birth, c.stamps,
      extract(year from today)::int - extract(year from p.birth)::int age
    from public.pets p join public.customers c on c.id = p.customer_id and c.deleted_at is null
    where p.birth is not null and p.birth < today
      and (to_char(p.birth,'MM-DD') = to_char(today,'MM-DD')
        or (to_char(p.birth,'MM-DD') = '02-29' and to_char(today,'MM-DD') = '02-28'
            and not (extract(year from today)::int % 4 = 0 and (extract(year from today)::int % 100 <> 0 or extract(year from today)::int % 400 = 0)))) loop
    if r.age >= 1 then
      perform public.push_send(r.customer_id, 'bday', r.id::text || '-' || extract(year from today)::int,
        '🎂 오늘은 ' || r.name || ' 생일이에요!',
        r.name || '의 ' || r.age || '번째 생일을 맨땅이가 축하해요.' ||
          case when r.stamps >= 3 then ' 맨슐랭 회원 생일 선물도 준비하고 있어요 🎁' else '' end, '?open=bday');
      n := n + 1;
    end if;
  end loop;
  return n;
end $function$
;
