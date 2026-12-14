# 맨슐랭 데이터베이스 연결 안내 (Supabase)

가입·주문 정보가 사장님 데이터베이스에 쌓이게 하는 설정이에요. 처음 한 번만 하면 돼요.

## 1. 프로젝트 만들기
1. https://supabase.com 접속 → **Start your project** → **Continue with GitHub**
2. **New project**
   - Name: `manchelin`
   - Database Password: 아무 긴 비밀번호 (따로 적어두세요)
   - Region: **Northeast Asia (Seoul)**
3. 1~2분 기다리면 프로젝트가 만들어져요.

## 2. 표(테이블) 만들기
1. 왼쪽 메뉴 **SQL Editor** → **New query**
2. 저장소의 `supabase/schema.sql` 내용을 **전부 복사해서 붙여넣기** → **Run**
3. 아래에 `Success. No rows returned` 가 나오면 성공이에요.

## 3. 고객 자동 로그인 켜기
1. 왼쪽 메뉴 **Authentication** → **Sign In / Providers** (또는 **Providers**)
2. **Allow anonymous sign-ins** 를 켜고 저장
   - 고객이 따로 아이디를 만들지 않아도, 폰마다 계정이 자동으로 생겨요.

## 4. 앱에 주소 넣기
1. 왼쪽 메뉴 **Project Settings** → **API** (또는 **Data API** / **API Keys**)
2. **Project URL** 과 **anon public** 키를 복사해서 Claude에게 알려주세요.
   - `service_role` 키는 **절대 알려주거나 앱에 넣지 마세요.** 모든 데이터를 바꿀 수 있는 열쇠예요.
3. Claude가 `docs/config.js` 에 넣어서 올려요.

## 5. 사장님 관리자 계정 만들기
1. **Authentication** → **Users** → **Add user** → **Create new user**
   - 사장님 이메일과 비밀번호 입력, **Auto Confirm User** 체크
2. 만들어진 사용자의 **User UID** 를 복사
3. **SQL Editor** 에서 아래를 실행 (UID 부분을 바꿔서)
   ```sql
   insert into public.admins (user_id) values ('여기에-User-UID-붙여넣기');
   ```
4. https://manchelin.co.kr/admin.html 에서 그 이메일로 로그인

## 확인하기
- 폰에서 앱을 열고 새로 가입해 보세요.
- 관리자 화면 **고객** 탭에 바로 나타나면 연결 완료예요.
- Supabase **Table Editor → customers** 에서도 볼 수 있어요.

## 참고
- 무료 요금제: 데이터베이스 500MB, 사진 1GB, 월 활성 사용자 5만 명까지. 초기에는 충분해요.
- 무료 요금제는 **1주일 동안 아무도 안 쓰면 일시 정지**돼요. 정식 운영을 시작하면 Pro 요금제(월 25달러)로 올리는 걸 권해요.

## 결제 (토스페이먼츠 자동결제)
- Edge Functions: `billing-issue`(카드 등록), `pay`(딸깍 결제), `charge-subscriptions`(정기배송 자동결제)
- 비밀값: `TOSS_SECRET_KEY`(토스 시크릿 키), `CRON_SECRET`(자동결제 호출 확인용, 자동 생성)
- 데이터베이스: `supabase/migrations/002_payments.sql`을 `schema.sql` 다음에 실행
- 자동결제 예약: 매일 09:05(한국 시간) `pg_cron`이 `charge-subscriptions`를 호출해요.
  다음 배송일이 된 정기배송을 등록 카드로 결제하고 다음 날짜로 넘겨요. 3번 연속 실패하면 정기배송을 멈춰요.
- 토스 키는 '대한민국에서 온 요청만' 허용되므로 결제 함수는 서울 리전(`x-region: ap-northeast-2`)으로 호출해요.
