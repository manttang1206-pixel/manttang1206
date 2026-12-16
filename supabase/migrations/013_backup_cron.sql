-- 주간 데이터 백업: 매주 월요일 새벽 4시 23분(한국) → 비공개 저장소 'backups' (최근 12주 보관)
-- 내려받기: Supabase 대시보드 → Storage → backups
select cron.unschedule('weekly-backup') where exists (select 1 from cron.job where jobname = 'weekly-backup');
select cron.schedule('weekly-backup', '23 19 * * 0', $$
  select net.http_post(
    url := 'https://ctmmbihxmbsjpecmxpal.supabase.co/functions/v1/backup',
    headers := jsonb_build_object('Content-Type','application/json',
      'x-cron-secret',(select decrypted_secret from vault.decrypted_secrets where name='cron_secret')),
    body := '{}'::jsonb, timeout_milliseconds := 60000)
$$);
