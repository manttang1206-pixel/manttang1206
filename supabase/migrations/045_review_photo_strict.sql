-- 후기 사진 칸: 'data:image/jpeg;base64,' 뒤에는 base64 글자만 (예전 LIKE '…%'는 따옴표·공백 등 아무 글자나 허용해서
-- 앱 화면에 코드를 심을 수 있었어요). 저장소 경로 형식은 그대로.
alter table public.reviews drop constraint if exists reviews_photo_check;
alter table public.reviews add constraint reviews_photo_check check (
  photo is null
  or (photo ~ '^data:image/jpeg;base64,[A-Za-z0-9+/]+=*$' and char_length(photo) <= 400000)
  or (photo ~ ('^' || customer_id::text || '/[A-Za-z0-9_-]{6,40}\.jpg$'))
);
