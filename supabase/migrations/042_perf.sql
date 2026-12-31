-- 성능 정리 (Supabase advisor, 2026-12-31) — 고객이 늘어도 느려지지 않게
--  · 보안 규칙 안의 auth.uid()를 (select auth.uid())로 → 줄마다 다시 계산하지 않고 한 번만
--  · 외래키 색인 9개 (탈퇴·삭제·초대 현황 조회가 표 전체를 훑지 않게)
do $$ declare r record; q text; c text; begin
  for r in select schemaname, tablename, policyname, qual, with_check from pg_policies
           where schemaname = 'public' and (qual like '%auth.uid()%' or with_check like '%auth.uid()%') loop
    q := replace(r.qual, 'auth.uid()', '(select auth.uid())');
    c := replace(r.with_check, 'auth.uid()', '(select auth.uid())');
    if r.qual is not null and r.with_check is not null then
      execute format('alter policy %I on %I.%I using (%s) with check (%s)', r.policyname, r.schemaname, r.tablename, q, c);
    elsif r.qual is not null then
      execute format('alter policy %I on %I.%I using (%s)', r.policyname, r.schemaname, r.tablename, q);
    else
      execute format('alter policy %I on %I.%I with check (%s)', r.policyname, r.schemaname, r.tablename, c);
    end if;
  end loop;
end $$;
create index if not exists bowl_blocks_blocked_idx on public.bowl_blocks (blocked);
create index if not exists bowl_cheers_customer_idx on public.bowl_cheers (customer_id);
create index if not exists bowl_reports_customer_idx on public.bowl_reports (customer_id);
create index if not exists coupon_codes_used_by_idx on public.coupon_codes (used_by);
create index if not exists customers_referred_by_idx on public.customers (referred_by);
create index if not exists dormant_reasons_customer_idx on public.dormant_reasons (customer_id);
create index if not exists inquiries_order_idx on public.inquiries (order_id);
create index if not exists pet_weights_customer_idx on public.pet_weights (customer_id);
create index if not exists referrals_inviter_idx on public.referrals (inviter_id);
