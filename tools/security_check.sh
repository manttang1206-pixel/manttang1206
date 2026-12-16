# 보안 점검: 임시 고객으로 다른 고객 데이터·관리자 기능에 접근을 시도해요. 모든 줄이 [] 또는 403/400/404 여야 정상.
# 사용법: 임시 익명 사용자 토큰/ID를 atk_tok, atk_id 파일에 넣고 실행. 끝나면 auth.users에서 그 사용자를 지워요.
K=$(grep -o "supabaseAnonKey: '[^']*'" docs/config.js | cut -d"'" -f2); U=https://ctmmbihxmbsjpecmxpal.supabase.co
TOK=$(cat /tmp/claude-0/s/528077564121/scratchpad/atk_tok); ID=$(cat /tmp/claude-0/s/528077564121/scratchpad/atk_id); V=0fd022d4-044c-4bcc-86e8-b311a0577b92
H=(-H "apikey: $K" -H "Authorization: Bearer $TOK" -H "Content-Type: application/json")
t(){ printf '%-44s ' "$1"; shift; curl -s "$@" -w " [%{http_code}]" | head -c 230; echo; }
t "make own customer row" -X POST "$U/rest/v1/customers" "${H[@]}" -H "Prefer: return=minimal" -d "{\"id\":\"$ID\",\"name\":\"공격자\",\"phone\":\"010-0000-0001\",\"invite_code\":\"MJATK$RANDOM\"}"
t "read victim customer" "$U/rest/v1/customers?id=eq.$V&select=name,phone" "${H[@]}"
t "read all customers" "$U/rest/v1/customers?select=name" "${H[@]}"
t "give self stamps=99" -X PATCH "$U/rest/v1/customers?id=eq.$ID" "${H[@]}" -d '{"stamps":99}'
t "give self credit" -X PATCH "$U/rest/v1/customers?id=eq.$ID" "${H[@]}" -d '{"credit":999999}'
t "give self free_bags" -X PATCH "$U/rest/v1/customers?id=eq.$ID" "${H[@]}" -d '{"free_bags":9}'
t "edit victim name" -X PATCH "$U/rest/v1/customers?id=eq.$V" "${H[@]}" -H "Prefer: return=representation" -d '{"name":"hacked"}'
t "insert fake paid order" -X POST "$U/rest/v1/orders" "${H[@]}" -d "{\"customer_id\":\"$ID\",\"qty\":3,\"amount\":1,\"status\":\"paid\"}"
t "read victim orders" "$U/rest/v1/orders?customer_id=eq.$V&select=id,amount" "${H[@]}"
t "read victim pets" "$U/rest/v1/pets?customer_id=eq.$V&select=name" "${H[@]}"
t "read victim inquiries" "$U/rest/v1/inquiries?customer_id=eq.$V&select=body" "${H[@]}"
t "read billing keys" "$U/rest/v1/billing?select=*" "${H[@]}"
t "read push tokens" "$U/rest/v1/push_tokens?select=*" "${H[@]}"
t "read push log" "$U/rest/v1/push_log?select=*" "${H[@]}"
t "read referrals" "$U/rest/v1/referrals?select=*" "${H[@]}"
t "read admins" "$U/rest/v1/admins?select=*" "${H[@]}"
t "read client logs" "$U/rest/v1/client_logs?select=msg&limit=2" "${H[@]}"
t "read key_handoff" "$U/rest/v1/key_handoff?select=*" "${H[@]}"
t "make self admin" -X POST "$U/rest/v1/admins" "${H[@]}" -d "{\"user_id\":\"$ID\"}"
t "pet for victim" -X POST "$U/rest/v1/pets" "${H[@]}" -d "{\"customer_id\":\"$V\",\"name\":\"x\"}"
t "inquiry as victim" -X POST "$U/rest/v1/inquiries" "${H[@]}" -d "{\"customer_id\":\"$V\",\"category\":\"etc\",\"body\":\"x\"}"
t "answer own inquiry" -X PATCH "$U/rest/v1/inquiries?customer_id=eq.$ID" "${H[@]}" -d '{"answer":"x"}'
t "subscription for victim" -X POST "$U/rest/v1/subscriptions" "${H[@]}" -d "{\"customer_id\":\"$V\",\"weeks\":2,\"qty\":1,\"next_at\":\"2027-01-01\"}"
t "log as victim" -X POST "$U/rest/v1/client_logs" "${H[@]}" -d "{\"customer_id\":\"$V\",\"kind\":\"x\",\"msg\":\"x\"}"
t "self-referral (own code)" -X POST "$U/rest/v1/rpc/claim_referral" "${H[@]}" -d "{\"code\":\"$(curl -s "$U/rest/v1/customers?id=eq.$ID&select=invite_code" "${H[@]}" | python3 -c 'import json,sys;print(json.load(sys.stdin)[0]["invite_code"])')\"}"
t "admin_metrics rpc" -X POST "$U/rest/v1/rpc/admin_metrics" "${H[@]}" -d '{}'
t "vault fcm key rpc" -X POST "$U/rest/v1/rpc/fcm_service_account" "${H[@]}" -d '{}'
t "push_send rpc" -X POST "$U/rest/v1/rpc/push_send" "${H[@]}" -d "{\"cid\":\"$V\",\"kind\":\"x\",\"ref\":\"x\",\"title\":\"x\",\"body\":\"x\"}"
t "revert victim order rpc" -X POST "$U/rest/v1/rpc/revert_order" "${H[@]}" -d '{"oid":"2d3ed47a-0000-0000-0000-000000000000","reason":"x"}'
t "change victim order addr" -X POST "$U/rest/v1/rpc/change_order_addr" "${H[@]}" -d "{\"oid\":\"$(bash /tmp/claude-0/s/528077564121/scratchpad/sq.sh -c "select id from orders where customer_id='$V' limit 1" | python3 -c 'import json,sys;print(json.load(sys.stdin)[0]["id"])')\",\"a\":{\"addr\":\"x\"}}"
t "list victim photos" -X POST "$U/storage/v1/object/list/pet-photos" "${H[@]}" -d "{\"prefix\":\"$V\"}"
t "list backups" -X POST "$U/storage/v1/object/list/backups" "${H[@]}" -d '{"prefix":""}'
OID=$(bash /tmp/claude-0/s/528077564121/scratchpad/sq.sh -c "select id from orders where customer_id='$V' order by created_at desc limit 1" | python3 -c 'import json,sys;print(json.load(sys.stdin)[0]["id"])')
t "fn my-order receipt victim order" -X POST "$U/functions/v1/my-order" "${H[@]}" -H "x-region: ap-northeast-2" -d "{\"action\":\"receipt\",\"orderId\":\"$OID\"}"
t "fn my-order cancel victim order" -X POST "$U/functions/v1/my-order" "${H[@]}" -H "x-region: ap-northeast-2" -d "{\"action\":\"cancel\",\"orderId\":\"$OID\"}"
t "fn admin-refund as customer" -X POST "$U/functions/v1/admin-refund" "${H[@]}" -H "x-region: ap-northeast-2" -d "{\"orderId\":\"$OID\",\"reason\":\"x\"}"
t "fn push as customer" -X POST "$U/functions/v1/push" "${H[@]}" -d "{\"action\":\"send\",\"customerId\":\"$V\",\"title\":\"x\"}"
t "fn backup as customer" -X POST "$U/functions/v1/backup" "${H[@]}" -d '{}'
t "fn charge-subs as customer" -X POST "$U/functions/v1/charge-subscriptions" "${H[@]}" -H "x-region: ap-northeast-2" -d '{}'
