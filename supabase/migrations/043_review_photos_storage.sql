-- 후기 사진을 글자(data URL, 장당 ~300KB)로 DB에 넣던 것 → 사진 저장소(review-photos)로 (2026-12-31)
--  · 지금은 사진 있는 후기가 0개라 옮길 데이터 없음. 예전 방식(data URL)도 계속 읽혀요
--  · 공개 저장소(앱 후기 목록에 바로 보이게) + 아무도 짐작 못 하는 파일 이름. 본인 폴더에만 올리기, 하루 10장
--  · 후기에는 경로만 저장: '내 id/무작위.jpg'
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('review-photos', 'review-photos', true, 800000, array['image/jpeg'])
on conflict (id) do update set public = true, file_size_limit = 800000, allowed_mime_types = array['image/jpeg'];
drop policy if exists review_photos_own_write on storage.objects;
drop policy if exists review_photos_read on storage.objects;
drop policy if exists review_photos_delete on storage.objects;
create policy review_photos_own_write on storage.objects for insert to authenticated
  with check (bucket_id = 'review-photos' and (storage.foldername(name))[1] = (select auth.uid())::text and public.my_uploads_today('review-photos') < 10);
create policy review_photos_read on storage.objects for select to authenticated
  using (bucket_id = 'review-photos' and ((storage.foldername(name))[1] = (select auth.uid())::text or public.is_admin()));
create policy review_photos_delete on storage.objects for delete to authenticated
  using (bucket_id = 'review-photos' and ((storage.foldername(name))[1] = (select auth.uid())::text or public.is_admin()));

alter table public.reviews drop constraint if exists reviews_photo_check;
alter table public.reviews add constraint reviews_photo_check check (
  photo is null
  or (photo like 'data:image/jpeg;base64,%' and char_length(photo) <= 400000)
  or photo ~ ('^' || customer_id::text || '/[A-Za-z0-9_-]{6,40}\.jpg$'));

-- 앱 후기 목록: 저장소 경로면 공개 주소로 바꿔서 돌려줘요 (앱 화면 코드는 그대로)
CREATE OR REPLACE FUNCTION public.public_reviews(lim integer DEFAULT 20)
 RETURNS json
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select json_build_object(
    'count', (select count(*) from public.reviews where approved),
    'avg', (select round(avg(rating)::numeric, 1) from public.reviews where approved),
    'items', coalesce((select json_agg(x) from (
      select r.id, r.rating, r.body, case when r.photo like 'data:%' then r.photo when r.photo is not null then 'https://ctmmbihxmbsjpecmxpal.supabase.co/storage/v1/object/public/review-photos/' || r.photo end as photo, r.pet_name, r.pet_breed, r.pet_kg, r.created_at,
             left(coalesce(c.name, '고객'), 1) || '**' as who
      from public.reviews r join public.customers c on c.id = r.customer_id and c.deleted_at is null
      where r.approved order by r.created_at desc limit least(greatest(lim, 1), 50)) x), '[]'::json));
$function$;
