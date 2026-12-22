/* 맨슐랭 서버 설정
   Supabase 대시보드 → Project Settings → API 에서 두 값을 복사해 넣으면
   가입·주문 정보가 데이터베이스에 저장돼요.
   비워 두면 정보는 고객 폰에만 저장돼요.
   (anon key는 공개돼도 괜찮은 키예요. service_role key는 절대 넣지 마세요.) */
window.MANCHELIN_CONFIG = {
  supabaseUrl: 'https://ctmmbihxmbsjpecmxpal.supabase.co',
  // 토스페이먼츠 'API 개별 연동 키'의 클라이언트 키 (test_ck_... 또는 live_ck_...). 비워 두면 결제는 연습 모드예요.
  tossClientKey: 'live_ck_c19wn5isDyurqr3Pzz7gZaSIcv8GHqFFew',
  // 결제창에 보여줄 결제수단. 토스와 계약된 것만 넣어요: TRANSFER(계좌이체) KAKAOPAY NAVERPAY TOSSPAY CARD
  // soon: 보이기만 하고 누를 수 없는 "준비 중" 결제수단. 토스 승인이 나면 여기서 빼면 돼요.
  // reviewerId(토스 심사용 계정)로 들어오면 카드는 눌려요 — 심사 담당자가 카드 결제창을 확인해야 해서요.
  payMethods: ['TRANSFER', 'CARD', 'KAKAOPAY', 'NAVERPAY', 'TOSSPAY'],
  soon: ['CARD', 'KAKAOPAY', 'NAVERPAY', 'TOSSPAY'],
  reviewerId: '65c597eb-e515-4ecf-bd48-35ee6cec6f69',
  tossTestClientKey: 'test_ck_GePWvyJnrKKlKwMvPW2OrgLzN97E',   // 심사용 계정 전용 (공개돼도 되는 테스트 키)
  // 카드 등록(빌링)·정기배송. 토스 빌링 계약이 승인되면 true 로 바꿔요.
  billing: false,
  // 고객센터 (비워 두면 그 버튼은 숨겨요)
  kakaoChannel: 'https://pf.kakao.com/_VpYrX/chat',   // 카카오톡 채널 채팅 주소, 예: https://pf.kakao.com/_xxxxxx/chat
  csPhone: '010-2650-9367',        // 고객센터 전화번호, 예: 010-0000-0000
  csHours: '평일 10:00 - 18:00',
  memberRoom: true,   // 회원 전용 단톡방 켜기 (주소·참여코드는 공개 파일이 아니라 서버 member_room 함수에 있어요: supabase/migrations/023)
  // 상품 정보 화면에 보여줄 내용 (비워두면 그 칸은 숨겨져요). 원재료에 적힌 재료와 아이의 "못 먹는 재료"가 겹치면 주문 전에 경고해요.
  product: {
    ingredients: '가수분해 쌀 분말, 가수분해 닭고기 분말, 닭기름, 분말셀룰로오스, 단호박분말, 코코넛오일, 가수분해 닭간 분말, 치커리추출물, 탄산칼슘, 차전자피식이섬유, 제일인산칼슘, L-글루타민산, 레시틴, 올리고당, L-글루타민산 나트륨, DL-알라닌, 글라이신, 비타민제 합제(비타민A, 비타민D3, 비타민E, 비타민B1, 비타민B2, 비타민B12, 비타민C, 비타민K3, 나이아신 아마이드, 엽산, 염화콜린), 미량광물질합제(철, 구리, 아연, 마그네슘)',
    analysis: [['조단백질', '24% 이상'], ['조지방', '7.0% 이상'], ['칼슘', '0.3% 이상'], ['인', '0.2% 이상'], ['조섬유', '6% 이하'], ['조회분', '6% 이하'], ['수분', '10% 이하']],
    origin: '대한민국 · 제조원 SCI.Co.,LTD. (충남 홍성군) · 성분등록번호 CCCDD0022',
    expiry: '포장에 따로 표기'
  },
  supabaseAnonKey: 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImN0bW1iaWh4bWJzanBlY214cGFsIiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTYxNzE1NTYsImV4cCI6MjExMTc0NzU1Nn0.YRCGKAtWAjOrtmkTARQWWRU0bbNkvCl2UyPn_Q4zvhM'
};
