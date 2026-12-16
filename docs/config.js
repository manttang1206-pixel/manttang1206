/* 맨슐랭 서버 설정
   Supabase 대시보드 → Project Settings → API 에서 두 값을 복사해 넣으면
   가입·주문 정보가 데이터베이스에 저장돼요.
   비워 두면 정보는 고객 폰에만 저장돼요.
   (anon key는 공개돼도 괜찮은 키예요. service_role key는 절대 넣지 마세요.) */
window.MANCHELIN_CONFIG = {
  supabaseUrl: 'https://ctmmbihxmbsjpecmxpal.supabase.co',
  // 토스페이먼츠 'API 개별 연동 키'의 클라이언트 키 (test_ck_... 또는 live_ck_...). 비워 두면 결제는 연습 모드예요.
  tossClientKey: 'test_ck_GePWvyJnrKKlKwMvPW2OrgLzN97E',
  // 고객센터 (비워 두면 그 버튼은 숨겨요)
  kakaoChannel: 'https://pf.kakao.com/_VpYrX/chat',   // 카카오톡 채널 채팅 주소, 예: https://pf.kakao.com/_xxxxxx/chat
  csPhone: '010-2650-9367',        // 고객센터 전화번호, 예: 010-0000-0000
  csHours: '평일 10:00 - 18:00',
  memberRoom: '',                  // 회원 전용 카카오톡 오픈채팅 주소 (비워두면 "준비 중" 안내)
  // 상품 정보 화면에 보여줄 내용 (비워두면 그 칸은 숨겨져요). 원재료에 적힌 재료와 아이의 "못 먹는 재료"가 겹치면 주문 전에 경고해요.
  product: {
    ingredients: '',               // 예: '연어, 현미, 고구마, ...'
    analysis: [],                  // 예: [['조단백질', '26% 이상'], ['조지방', '14% 이상'], ['조섬유', '4% 이하'], ['조회분', '8% 이하'], ['칼슘', '1.0% 이상'], ['인', '0.8% 이상'], ['수분', '10% 이하']]
    origin: '',                    // 예: '대한민국 (OO공장)'
    expiry: ''                     // 예: '제조일로부터 18개월'
  },
  supabaseAnonKey: 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImN0bW1iaWh4bWJzanBlY214cGFsIiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTYxNzE1NTYsImV4cCI6MjExMTc0NzU1Nn0.YRCGKAtWAjOrtmkTARQWWRU0bbNkvCl2UyPn_Q4zvhM'
};
