-- =====================================================================
-- 1:1 문의에 사진 첨부 (2026-12-31)
--  · 교환·반품 문의 때 받은 상품 사진을 카톡으로 따로 받지 않고 문의에 바로 붙여요 (최대 3장)
--  · 비공개 저장소 inquiry-photos/{내 id}/….jpg — 본인과 관리자만 볼 수 있어요 (800KB 이하 JPG)
--  · 탈퇴하면 사진은 지우고, 문의 글(분쟁 기록 3년)만 남겨요
-- =====================================================================
create or replace function public.inq_photos_ok(cid uuid, p text[]) returns boolean
language sql immutable set search_path = public as $$
  select coalesce(array_length(p, 1), 0) <= 3
     and coalesce(bool_and(x ~ ('^' || cid::text || '/[A-Za-z0-9_-]{6,40}\.jpg$')), true)
  from unnest(p) x
$$;
alter table public.inquiries add column if not exists photos text[] not null default '{}';
alter table public.inquiries drop constraint if exists inquiries_photos_ok;
alter table public.inquiries add constraint inquiries_photos_ok check (public.inq_photos_ok(customer_id, photos));
grant select (photos), insert (photos) on public.inquiries to authenticated;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('inquiry-photos', 'inquiry-photos', false, 800000, array['image/jpeg'])
on conflict (id) do update set public = false, file_size_limit = 800000, allowed_mime_types = array['image/jpeg'];

drop policy if exists inq_photos_own_write on storage.objects;
drop policy if exists inq_photos_read on storage.objects;
drop policy if exists inq_photos_delete on storage.objects;
create policy inq_photos_own_write on storage.objects for insert to authenticated
  with check (bucket_id = 'inquiry-photos' and (storage.foldername(name))[1] = auth.uid()::text);
create policy inq_photos_read on storage.objects for select to authenticated
  using (bucket_id = 'inquiry-photos' and ((storage.foldername(name))[1] = auth.uid()::text or public.is_admin()));
create policy inq_photos_delete on storage.objects for delete to authenticated
  using (bucket_id = 'inquiry-photos' and ((storage.foldername(name))[1] = auth.uid()::text or public.is_admin()));

create or replace function public.erase_customer(cid uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if cid is null then raise exception 'no customer'; end if;
  delete from public.pets where customer_id = cid;            -- 몸무게 기록(pet_weights)도 함께 지워져요
  delete from public.subscriptions where customer_id = cid;
  delete from public.billing where customer_id = cid;
  delete from public.dormant_reasons where customer_id = cid;
  delete from public.bowl_posts where customer_id = cid;
  delete from public.bowl_cheers where customer_id = cid;
  delete from public.bowl_reports where customer_id = cid;
  delete from public.bowl_blocks where customer_id = cid or blocked = cid;
  delete from public.reviews where customer_id = cid;
  delete from public.push_tokens where customer_id = cid;
  delete from public.transfer_codes where customer_id = cid;
  update public.inquiries set photos = '{}' where customer_id = cid;  -- 사진 파일은 앱/account 함수가 저장소에서 지워요
  update public.customers set
    name = '탈퇴 회원', phone = '', email = null, zip = null, addr = null, addr2 = null,
    marketing = false, consent = jsonb_build_object('deleted_at', now()), notify = '{}'::jsonb, feedback = null,
    invite_code = null, credit = 0, tickets = 0, free_bags = 0, deleted_at = coalesce(deleted_at, now())
  where id = cid;
end $$;
revoke all on function public.erase_customer(uuid) from public, anon, authenticated;
grant execute on function public.erase_customer(uuid) to service_role;
