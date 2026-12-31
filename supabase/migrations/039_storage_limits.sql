-- 사진 저장소 남용 막기 (2026-12-31)
--  · 사진은 글(완밥 인증·문의) 저장 전에 먼저 올라가요 → 글 없이 사진만 계속 올리면 막을 방법이 없었음
--    (특히 bowls는 공개 저장소라 '무료 이미지 호스팅'으로 쓰일 수 있음)
--  · 한 계정이 24시간 동안 올릴 수 있는 사진 수: 아이 사진 30 · 완밥 인증 20 · 문의 사진 40 (보통 쓰임의 몇 배)
--  · 아이 사진 저장소에도 크기·형식 제한 (앱은 400px JPG ≈ 20~60KB를 올려요 → 1MB·JPG만)
create or replace function public.my_uploads_today(b text) returns int
language sql stable security definer set search_path = storage, public as $$
  select count(*)::int from storage.objects
  where bucket_id = b and (storage.foldername(name))[1] = auth.uid()::text and created_at > now() - interval '24 hours'
$$;
revoke all on function public.my_uploads_today(text) from public, anon;
grant execute on function public.my_uploads_today(text) to authenticated;

drop policy if exists pet_photos_own_write on storage.objects;
create policy pet_photos_own_write on storage.objects for insert to authenticated
  with check (bucket_id = 'pet-photos' and (storage.foldername(name))[1] = auth.uid()::text and public.my_uploads_today('pet-photos') < 30);
drop policy if exists bowls_own_write on storage.objects;
create policy bowls_own_write on storage.objects for insert to authenticated
  with check (bucket_id = 'bowls' and (storage.foldername(name))[1] = auth.uid()::text and public.my_uploads_today('bowls') < 20);
drop policy if exists inq_photos_own_write on storage.objects;
create policy inq_photos_own_write on storage.objects for insert to authenticated
  with check (bucket_id = 'inquiry-photos' and (storage.foldername(name))[1] = auth.uid()::text and public.my_uploads_today('inquiry-photos') < 40);

update storage.buckets set file_size_limit = 1000000, allowed_mime_types = array['image/jpeg'] where id = 'pet-photos';

-- 버그 수정: bowls(공개 저장소)에 '내 사진 보기' 권한이 없어서 저장소 API가 내 파일을 못 찾음
--  → 앱에서 완밥 글을 지우거나 회원 탈퇴해도 사진 파일이 안 지워지고 공개 주소로 남아 있었음 (관리자 탈퇴 처리는 서버 권한이라 정상)
drop policy if exists bowls_own_read on storage.objects;
create policy bowls_own_read on storage.objects for select to authenticated
  using (bucket_id = 'bowls' and ((storage.foldername(name))[1] = auth.uid()::text or public.is_admin()));
