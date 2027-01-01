// 아이폰 배포용 서명 준비 (GitHub Actions 전용 · App Store Connect API)
//
// 왜: '자동 서명'은 개발용 프로필부터 만들려고 하는데, 그건 등록된 아이폰이 있어야 해요.
//     그래서 배포 전용 인증서(Apple Distribution)와 App Store 프로필을 API로 직접 만들어 써요.
//
//   node tools/asc-sign.mjs create <csr.pem> <outdir>
//     → outdir/cert.cer (인증서) · outdir/profile.mobileprovision · outdir/info.env (PROFILE_NAME, PROFILE_UUID)
//   인증서 개수 한도에 걸리면 가장 오래된 배포 인증서를 하나 폐기하고 다시 만들어요.
//   (App Store·TestFlight에 올라간 빌드는 애플이 다시 서명해서, 예전 인증서를 폐기해도 영향이 없어요)
//   이전 CI 프로필(이름이 'Manchelin CI AppStore'로 시작)은 지우고 새로 만들어요.
//
// 필요한 환경변수: ASC_KEY_ID · ASC_ISSUER_ID · ASC_KEY_P8 (GitHub Secrets). 키 내용은 출력하지 않아요.
import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';

const { ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_P8 } = process.env;
const BUNDLE = 'kr.co.manchelin.app';
const PREFIX = 'Manchelin CI AppStore';

function token() {
  const b = (x) => Buffer.from(JSON.stringify(x)).toString('base64url');
  const now = Math.floor(Date.now() / 1000);
  const data = b({ alg: 'ES256', kid: ASC_KEY_ID, typ: 'JWT' }) + '.' + b({ iss: ASC_ISSUER_ID, iat: now, exp: now + 1100, aud: 'appstoreconnect-v1' });
  const sig = crypto.sign('sha256', Buffer.from(data), { key: ASC_KEY_P8.replace(/\\n/g, '\n'), dsaEncoding: 'ieee-p1363' });
  return data + '.' + sig.toString('base64url');
}
async function api(method, url, body) {
  const r = await fetch('https://api.appstoreconnect.apple.com' + url, {
    method, headers: { Authorization: 'Bearer ' + token(), 'Content-Type': 'application/json' },
    body: body ? JSON.stringify(body) : undefined,
  });
  const t = await r.text();
  if (!r.ok) { const e = new Error(method + ' ' + url.split('?')[0] + ' → ' + r.status + ' ' + t.slice(0, 400)); e.status = r.status; throw e; }
  return t ? JSON.parse(t) : null;
}

async function createCert(csr) {
  const body = { data: { type: 'certificates', attributes: { certificateType: 'DISTRIBUTION', csrContent: csr } } };
  try { return (await api('POST', '/v1/certificates', body)).data; }
  catch (e) {
    if (e.status !== 409) throw e;
    console.log('배포 인증서 개수 한도 → 가장 오래된 것 하나 폐기');
    const list = (await api('GET', '/v1/certificates?filter[certificateType]=DISTRIBUTION,IOS_DISTRIBUTION&limit=50')).data;
    list.sort((a, b) => String(a.attributes.expirationDate).localeCompare(String(b.attributes.expirationDate)));
    if (!list.length) throw e;
    await api('DELETE', '/v1/certificates/' + list[0].id);
    console.log('  폐기: ' + list[0].attributes.name + ' (만료 ' + String(list[0].attributes.expirationDate).slice(0, 10) + ')');
    return (await api('POST', '/v1/certificates', body)).data;
  }
}

async function create(csrPath, out) {
  if (!ASC_KEY_ID || !ASC_ISSUER_ID || !ASC_KEY_P8) throw new Error('ASC_KEY_ID · ASC_ISSUER_ID · ASC_KEY_P8 이 필요해요');
  fs.mkdirSync(out, { recursive: true });
  const csr = fs.readFileSync(csrPath, 'utf8').replace(/-----[^-]+-----/g, '').replace(/\s+/g, '');
  const cert = await createCert(csr);
  fs.writeFileSync(path.join(out, 'cert.cer'), Buffer.from(cert.attributes.certificateContent, 'base64'));
  console.log('✅ 배포 인증서: ' + cert.attributes.name + ' (만료 ' + String(cert.attributes.expirationDate).slice(0, 10) + ')');

  const bid = (await api('GET', '/v1/bundleIds?filter[identifier]=' + BUNDLE + '&limit=20')).data.find(x => x.attributes.identifier === BUNDLE && x.attributes.platform !== 'MAC_OS');
  if (!bid) throw new Error('앱 ID(' + BUNDLE + ')가 애플에 없어요');
  const old = (await api('GET', '/v1/profiles?filter[profileType]=IOS_APP_STORE&limit=200')).data.filter(p => String(p.attributes.name).startsWith(PREFIX));
  for (const p of old) await api('DELETE', '/v1/profiles/' + p.id).catch(() => {});
  if (old.length) console.log('예전 CI 프로필 ' + old.length + '개 지움');

  const name = PREFIX + ' ' + (process.env.GITHUB_RUN_NUMBER || Date.now());
  const prof = (await api('POST', '/v1/profiles', { data: { type: 'profiles', attributes: { name, profileType: 'IOS_APP_STORE' },
    relationships: { bundleId: { data: { type: 'bundleIds', id: bid.id } }, certificates: { data: [{ type: 'certificates', id: cert.id }] } } } })).data;
  fs.writeFileSync(path.join(out, 'profile.mobileprovision'), Buffer.from(prof.attributes.profileContent, 'base64'));
  fs.writeFileSync(path.join(out, 'info.env'), 'PROFILE_NAME="' + name + '"\nPROFILE_UUID="' + prof.attributes.uuid + '"\n');
  console.log('✅ App Store 프로필: ' + name + ' (' + prof.attributes.uuid + ')');
}

const [cmd, a, b] = process.argv.slice(2);
if (cmd === 'create') create(a, b).catch(e => { console.error('❌ ' + e.message); process.exit(1); });
else { console.log('사용: node tools/asc-sign.mjs create <csr.pem> <outdir>'); process.exit(1); }
