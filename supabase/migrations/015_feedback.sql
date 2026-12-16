-- 첫 주문 만족도("잘 먹나요?") 저장: 고객이 고르고, 관리자 성장 지표에서 봐요
alter table public.customers add column if not exists feedback jsonb;
grant insert (feedback), update (feedback) on public.customers to authenticated;
create or replace view public.admin_customer_list as
 SELECT id,
    created_at,
    name,
    phone,
    email,
    zip,
    addr,
    addr2,
    marketing,
    source_coupon,
    source_ref,
    invite_code,
    stamps,
    tickets,
    credit,
    free_bags,
    first_order_at,
    last_order_at,
    (stamps >= 3) AS is_member,
        CASE
            WHEN (source_coupon IS NOT NULL) THEN '명함 쿠폰'::text
            WHEN (source_ref IS NOT NULL) THEN '친구 초대'::text
            ELSE '직접 가입'::text
        END AS channel,
    COALESCE(( SELECT count(*) AS count
           FROM orders o
          WHERE ((o.customer_id = c.id) AND (o.status <> ALL (ARRAY['canceled'::text, 'refunded'::text, 'pending'::text])))), (0)::bigint) AS order_count,
    COALESCE(( SELECT sum(o.amount) AS sum
           FROM orders o
          WHERE ((o.customer_id = c.id) AND (o.status <> ALL (ARRAY['canceled'::text, 'refunded'::text, 'pending'::text])))), (0)::bigint) AS total_paid,
    ( SELECT json_agg(json_build_object('id', p.id, 'name', p.name, 'breed', p.breed, 'birth', p.birth, 'kg', p.kg, 'sex', p.sex, 'neutered', p.neutered, 'body', p.body, 'activity', p.activity, 'worries', p.worries, 'allergies', p.allergies, 'daily_grams', p.daily_grams, 'photo_path', p.photo_path) ORDER BY p.sort) AS json_agg
           FROM pets p
          WHERE (p.customer_id = c.id)) AS pets,
    ( SELECT json_build_object('weeks', s.weeks, 'qty', s.qty, 'next_at', s.next_at, 'active', s.active) AS json_build_object
           FROM subscriptions s
          WHERE (s.customer_id = c.id)) AS subscription,
    ( SELECT d.reason
           FROM dormant_reasons d
          WHERE (d.customer_id = c.id)
          ORDER BY d.created_at DESC
         LIMIT 1) AS last_dormant_reason,
    (EXISTS ( SELECT 1
           FROM billing b
          WHERE (b.customer_id = c.id))) AS has_card,
    c.feedback
   FROM customers c;
create or replace view public.admin_customer_list_active as
 SELECT id,
    created_at,
    name,
    phone,
    email,
    zip,
    addr,
    addr2,
    marketing,
    source_coupon,
    source_ref,
    invite_code,
    stamps,
    tickets,
    credit,
    free_bags,
    first_order_at,
    last_order_at,
    is_member,
    channel,
    order_count,
    total_paid,
    pets,
    subscription,
    last_dormant_reason,
    has_card,
    feedback
   FROM admin_customer_list
  WHERE (NOT (id IN ( SELECT customers.id
           FROM customers
          WHERE (customers.deleted_at IS NOT NULL))));
