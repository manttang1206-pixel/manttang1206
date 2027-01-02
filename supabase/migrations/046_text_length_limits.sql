-- 고객·아이 정보 칸 길이 제한 (서버). 앱 입력 칸 제한(이름 20·주소 120·상세 60·이메일 80·아이 이름 12·견종 20)보다 넉넉하게 잡아서
-- 정상 사용은 절대 걸리지 않고, 앱을 거치지 않고 API로 아주 긴 글(수 MB)을 넣는 것만 막아요.
alter table public.customers
  add constraint customers_text_len check (
    coalesce(char_length(name),0) <= 40 and coalesce(char_length(phone),0) <= 20 and coalesce(char_length(email),0) <= 120
    and coalesce(char_length(zip),0) <= 10 and coalesce(char_length(addr),0) <= 200 and coalesce(char_length(addr2),0) <= 120
    and coalesce(char_length(invite_code),0) <= 20
    and coalesce(pg_column_size(consent),0) <= 8000 and coalesce(pg_column_size(notify),0) <= 8000 and coalesce(pg_column_size(feedback),0) <= 8000
  );
alter table public.pets
  add constraint pets_text_len check (
    coalesce(char_length(name),0) <= 30 and coalesce(char_length(breed),0) <= 40 and coalesce(char_length(body),0) <= 10
    and coalesce(char_length(activity),0) <= 10 and coalesce(char_length(photo_path),0) <= 200
    and coalesce(cardinality(worries),0) <= 30 and coalesce(char_length(array_to_string(worries,',')),0) <= 600
    and coalesce(cardinality(allergies),0) <= 30 and coalesce(char_length(array_to_string(allergies,',')),0) <= 600
  );
