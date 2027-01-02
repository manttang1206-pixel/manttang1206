-- 앱 오류 기록(client_logs): 앱은 kind 40자·msg 1000자·ua 200자로 잘라 보내요. 서버도 같은 한도로 막아서
-- 앱을 거치지 않고 아주 긴 기록을 넣는 것을 막아요 (기록은 cron client-logs-cleanup이 정리).
alter table public.client_logs
  add constraint client_logs_len check (
    coalesce(char_length(kind),0) <= 40 and coalesce(char_length(msg),0) <= 1000 and coalesce(char_length(ua),0) <= 300
  );
