/* 맨슐랭 서버 설정
   Supabase 대시보드 → Project Settings → API 에서 두 값을 복사해 넣으면
   가입·주문 정보가 데이터베이스에 저장돼요.
   비워 두면 정보는 고객 폰에만 저장돼요.
   (anon key는 공개돼도 괜찮은 키예요. service_role key는 절대 넣지 마세요.) */
window.MANCHELIN_CONFIG = {
  supabaseUrl: '',
  supabaseAnonKey: ''
};
