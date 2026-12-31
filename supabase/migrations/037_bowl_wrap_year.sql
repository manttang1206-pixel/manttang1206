-- 연말 결산의 '완밥 인증 N번' (2026-12-31)
--  · 앱 결산은 12월엔 올해, 1월엔 지난해 이야기인데, 서버는 늘 '올해'로 세서 1월 1일부터 지난해 완밥 횟수가 0번으로 나오고 결산 장면이 빠졌음
--  · year_total = 결산 연도(1월이면 지난해) 기준으로. year_total은 결산에서만 써요.
CREATE OR REPLACE FUNCTION public.bowl_me()
 RETURNS json
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select json_build_object(
    'streak', public.bowl_streak(auth.uid()),
    'total', (select count(*) from public.bowl_posts where customer_id = auth.uid())::int,
    'on_time', (select count(*) from public.bowl_posts where customer_id = auth.uid() and on_time)::int,
    'today', exists (select 1 from public.bowl_posts where customer_id = auth.uid() and day = (now() at time zone 'Asia/Seoul')::date),
    'year_total', (select count(*) from public.bowl_posts where customer_id = auth.uid() and extract(year from day) = extract(year from (now() at time zone 'Asia/Seoul')) - case when extract(month from (now() at time zone 'Asia/Seoul')) = 1 then 1 else 0 end)::int,
    'best', coalesce((select max(n) from (select count(*) n from (
        select day, day - (row_number() over (order by day))::int grp from public.bowl_posts where customer_id = auth.uid()) s group by grp) z), 0)::int,
    'cheers', (select count(*) from public.bowl_cheers c join public.bowl_posts p on p.id = c.post_id where p.customer_id = auth.uid())::int
  )
$function$;
