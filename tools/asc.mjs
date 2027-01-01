// App Store Connect 자동 입력 도구 (GitHub Actions의 'App Store 정보 채우기'에서 실행해요)
//   node tools/asc.mjs status   — 지금 상태만 읽기 (앱·버전·빌드·글·스크린샷)
//   node tools/asc.mjs meta     — 이름·부제·설명·키워드·홍보 문구·URL·카테고리·심사 메모 넣기
//   node tools/asc.mjs shots    — 아이폰 6.9인치 스크린샷 올리기 (있던 것은 바꿔요)
//   node tools/asc.mjs age      — 연령 등급 설문 (회원 게시물=예, 나머지 없음 · store/스토어_등록정보.md 기준)
//   node tools/asc.mjs price    — 가격 무료 + 판매 국가 대한민국만
//   node tools/asc.mjs submit   — 처리 끝난 최신 빌드를 버전에 붙이고 심사에 제출 (빌드가 아직 처리 중이면 최대 40분 기다려요)
// 필요한 환경 변수: ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_P8 (GitHub Secrets) · 선택: ASC_DEMO_PASSWORD
// 글 내용은 store/스토어_등록정보.md 에서 읽어요. 토스 자동결제가 꺼져 있으면(docs/config.js billing:false)
// 설명에서 카드 등록·정기배송 문장을 '곧 열려요'로 바꾸고, 정기배송 스크린샷은 빼요 (애플 2.3.1)
import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';

const ROOT = path.resolve(path.dirname(new URL(import.meta.url).pathname), '..');
const BUNDLE = 'kr.co.manchelin.app';
const LOCALE = 'ko';
const SITE = 'https://manttang1206-pixel.github.io/manttang1206/';
const { ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_P8, ASC_DEMO_PASSWORD } = process.env;
const cmd = process.argv[2] || 'status';

// ---------- 글 준비 (스토어 등록정보 문서에서) ----------
export function listing() {
  const md = fs.readFileSync(path.join(ROOT, 'store/스토어_등록정보.md'), 'utf8');
  const sec = (title) => {
    const i = md.indexOf('\n## ' + title);
    if (i < 0) throw new Error('문서에 "' + title + '" 제목이 없어요');
    const body = md.slice(md.indexOf('\n', i + 1) + 1);
    const end = body.search(/\n##+ /);
    return (end < 0 ? body : body.slice(0, end)).trim();
  };
  const billing = /billing:\s*true/.test(fs.readFileSync(path.join(ROOT, 'docs/config.js'), 'utf8'));
  let description = sec('설명 (공통)').replace(/<!--[\s\S]*?-->\n?/g, '');
  if (!billing) {
    const rep = (a, b) => { if (!description.includes(a)) throw new Error('설명에서 바꿀 문장을 못 찾았어요: ' + a.slice(0, 30)); description = description.replace(a, b); };
    rep('카드를 처음 한 번만 등록하면, 다음부터는 [주문하기] → [결제하기] 두 번이면 끝나요.\n카카오페이·네이버페이·토스페이로도 결제할 수 있어요.',
      '[주문하기]를 누르고 결제수단만 고르면 끝나요. 카카오페이·네이버페이·토스페이·계좌이체로 결제할 수 있어요.');
    rep('정기배송을 켜두면 딱 맞는 주기로 자동 결제되고 배송돼요. 언제든 건너뛰거나 해지할 수 있어요.',
      '정기배송(자동 결제)도 곧 열려요. 열리면 딱 맞는 주기로 알아서 배송되고, 언제든 건너뛰거나 해지할 수 있어요.');
    rep('■ 연말 결산\n', '■ 연말 결산 (12~1월)\n');
    rep('카드 번호는 토스페이먼츠에만 안전하게 보관되고, 결제 금액은 서버에서 계산해요.',
      '결제는 토스페이먼츠로 안전하게 처리되고, 결제 금액은 서버에서 계산해요.');
  }
  description = description.replace(/\p{Extended_Pictographic}\uFE0F?/gu, '').replace(/ {2,}/g, ' ');   // 애플은 설명에 이모지를 못 넣어요
  const en = md.slice(md.indexOf('### 영문판'));
  let notes = en.slice(en.indexOf('```') + 3, en.indexOf('```', en.indexOf('```') + 3)).trim();
  notes = notes.replace('Password: (enter here)', 'Password: see "Sign-in information" above');
  const email = (fs.readFileSync(path.join(ROOT, 'docs/support.html'), 'utf8').match(/[\w.+-]+@[\w-]+\.[\w.]+/) || [])[0];
  const shots = fs.readdirSync(path.join(ROOT, 'store/screenshots')).filter(f => /^ios-\d.*\.png$/.test(f)).sort()
    .filter(f => billing || !/subscription/.test(f));
  const out = {
    billing,
    name: '맨슐랭',
    subtitle: sec('부제 (애플, 30자 이내)'),
    promotionalText: sec('홍보 문구 (애플, 170자 이내)'),
    description,
    keywords: sec('키워드 (애플, 100자 이내, 쉼표로)'),
    supportUrl: SITE + 'support.html',
    marketingUrl: SITE,
    privacyPolicyUrl: SITE + 'privacy.html',
    notes, email,
    shots: shots.map(f => path.join(ROOT, 'store/screenshots', f)),
  };
  const lim = { name: 30, subtitle: 30, promotionalText: 170, description: 4000, keywords: 100, notes: 4000 };
  for (const [k, n] of Object.entries(lim)) if ([...out[k]].length > n) throw new Error(k + ' 글자 수 초과: ' + [...out[k]].length + '/' + n);
  return out;
}

// ---------- 애플 API ----------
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
  let j = null; try { j = t ? JSON.parse(t) : null; } catch { j = t; }
  if (!r.ok) {
    const e = (j && j.errors || []).map(x => x.title + ': ' + (x.detail || '')).join(' / ') || t.slice(0, 300);
    throw new Error(method + ' ' + url.split('?')[0] + ' → ' + r.status + ' ' + e);
  }
  return j;
}
const step = async (name, fn) => { try { const r = await fn(); console.log('✅ ' + name + (r ? ' — ' + r : '')); return true; } catch (e) { console.log('❌ ' + name + ' — ' + e.message); return false; } };

async function findApp() {
  const j = await api('GET', '/v1/apps?filter[bundleId]=' + BUNDLE + '&fields[apps]=name,bundleId,sku,primaryLocale');
  if (!j.data.length) throw new Error('App Store Connect에 ' + BUNDLE + ' 앱이 아직 없어요 → 웹에서 [+] 신규 앱 먼저 만들기');
  return j.data[0];
}
const editable = (s) => !['READY_FOR_DISTRIBUTION', 'READY_FOR_SALE', 'REPLACED_WITH_NEW_INFO', 'REMOVED_FROM_SALE'].includes(s);
async function appInfo(appId) {
  const j = await api('GET', '/v1/apps/' + appId + '/appInfos');
  return j.data.find(x => editable(x.attributes.state || x.attributes.appStoreState)) || j.data[0];
}
async function version(appId, create) {
  const j = await api('GET', '/v1/apps/' + appId + '/appStoreVersions?filter[platform]=IOS&limit=10');
  let v = j.data.find(x => editable(x.attributes.appVersionState || x.attributes.appStoreState));
  if (!v && create) {
    v = (await api('POST', '/v1/appStoreVersions', { data: { type: 'appStoreVersions', attributes: { platform: 'IOS', versionString: marketingVersion() }, relationships: { app: { data: { type: 'apps', id: appId } } } } })).data;
  }
  return v;
}
function marketingVersion() {
  const pbx = fs.readFileSync(path.join(ROOT, 'app/ios/App/App.xcodeproj/project.pbxproj'), 'utf8');
  return (pbx.match(/MARKETING_VERSION = ([\d.]+);/) || [])[1] || '1.0';
}
async function versionLoc(vid) {
  const j = await api('GET', '/v1/appStoreVersions/' + vid + '/appStoreVersionLocalizations');
  return j.data.find(x => x.attributes.locale.startsWith(LOCALE)) || null;
}

// ---------- 명령 ----------
async function status() {
  const L = listing();
  console.log('토스 자동결제:', L.billing ? '켜짐' : '꺼짐 (설명은 "곧 열려요" 판, 정기배송 스크린샷 뺌)');
  console.log('올릴 스크린샷:', L.shots.map(f => path.basename(f)).join(', '));
  if (cmd === 'preview') { console.log('\n--- 설명 ---\n' + L.description + '\n\n--- 심사 메모 ---\n' + L.notes); return; }
  const app = await findApp();
  console.log('앱:', app.attributes.name, app.attributes.bundleId, 'SKU', app.attributes.sku, '기본 언어', app.attributes.primaryLocale);
  const info = await appInfo(app.id);
  console.log('앱 정보 상태:', info.attributes.state || info.attributes.appStoreState);
  const il = await api('GET', '/v1/appInfos/' + info.id + '/appInfoLocalizations');
  for (const x of il.data) console.log('  [' + x.attributes.locale + '] 이름', x.attributes.name, '· 부제', x.attributes.subtitle || '-', '· 개인정보', x.attributes.privacyPolicyUrl || '-');
  const v = await version(app.id, false);
  if (!v) console.log('버전: 아직 없음');
  else {
    console.log('버전:', v.attributes.versionString, v.attributes.appVersionState || v.attributes.appStoreState);
    const vl = await versionLoc(v.id);
    if (vl) {
      const a = vl.attributes;
      console.log('  설명', (a.description || '').length + '자 · 키워드', a.keywords ? 'O' : '-', '· 홍보', a.promotionalText ? 'O' : '-', '· 지원 URL', a.supportUrl || '-');
      const sets = await api('GET', '/v1/appStoreVersionLocalizations/' + vl.id + '/appScreenshotSets?include=appScreenshots');
      for (const s of sets.data) console.log('  스크린샷', s.attributes.screenshotDisplayType, (s.relationships.appScreenshots.data || []).length + '장');
    }
    const rd = await api('GET', '/v1/appStoreVersions/' + v.id + '/appStoreReviewDetail').catch(() => null);
    console.log('  심사 정보:', rd && rd.data ? '있음 (데모 계정 ' + (rd.data.attributes.demoAccountName || '-') + ')' : '없음');
  }
  const b = await api('GET', '/v1/builds?filter[app]=' + app.id + '&sort=-uploadedDate&limit=5&fields[builds]=version,processingState,uploadedDate,expired');
  console.log('빌드:', b.data.length ? '' : '아직 없음');
  for (const x of b.data) console.log('  #' + x.attributes.version, x.attributes.processingState, x.attributes.uploadedDate);
  const ar = await api('GET', '/v1/appInfos/' + info.id + '/ageRatingDeclaration').catch(() => null);
  if (ar && ar.data) console.log('연령 등급 질문 항목:', Object.entries(ar.data.attributes).map(([k, v]) => k + '=' + v).join(', '));
}

async function meta() {
  const L = listing();
  const app = await findApp();
  const info = await appInfo(app.id);
  await step('카테고리 (쇼핑 · 보조 라이프스타일)', () => api('PATCH', '/v1/appInfos/' + info.id, { data: { type: 'appInfos', id: info.id, relationships: {
    primaryCategory: { data: { type: 'appCategories', id: 'SHOPPING' } }, secondaryCategory: { data: { type: 'appCategories', id: 'LIFESTYLE' } } } } }).then(() => ''));
  await step('앱 이름·부제·개인정보 처리방침 URL', async () => {
    const il = await api('GET', '/v1/appInfos/' + info.id + '/appInfoLocalizations');
    const x = il.data.find(y => y.attributes.locale.startsWith(LOCALE));
    const attributes = { name: L.name, subtitle: L.subtitle, privacyPolicyUrl: L.privacyPolicyUrl };
    if (x) await api('PATCH', '/v1/appInfoLocalizations/' + x.id, { data: { type: 'appInfoLocalizations', id: x.id, attributes } });
    else await api('POST', '/v1/appInfoLocalizations', { data: { type: 'appInfoLocalizations', attributes: { locale: LOCALE, ...attributes }, relationships: { appInfo: { data: { type: 'appInfos', id: info.id } } } } });
    return L.subtitle;
  });
  const v = await version(app.id, true);
  const mv = marketingVersion();
  if (v.attributes.versionString !== mv) await step('버전 번호 ' + v.attributes.versionString + ' → ' + mv, () => api('PATCH', '/v1/appStoreVersions/' + v.id, { data: { type: 'appStoreVersions', id: v.id, attributes: { versionString: mv } } }).then(() => ''));
  await step('저작권 표시', () => api('PATCH', '/v1/appStoreVersions/' + v.id, { data: { type: 'appStoreVersions', id: v.id, attributes: { copyright: new Date().getFullYear() + ' 맨땅컴퍼니' } } }).then(() => ''));
  await step('설명·키워드·홍보 문구·지원 URL', async () => {
    const attributes = { description: L.description, keywords: L.keywords, promotionalText: L.promotionalText, supportUrl: L.supportUrl, marketingUrl: L.marketingUrl };
    const vl = await versionLoc(v.id);
    if (vl) await api('PATCH', '/v1/appStoreVersionLocalizations/' + vl.id, { data: { type: 'appStoreVersionLocalizations', id: vl.id, attributes } });
    else await api('POST', '/v1/appStoreVersionLocalizations', { data: { type: 'appStoreVersionLocalizations', attributes: { locale: LOCALE, ...attributes }, relationships: { appStoreVersion: { data: { type: 'appStoreVersions', id: v.id } } } } });
    return '설명 ' + L.description.length + '자';
  });
  await step('심사 정보 (연락처·데모 계정·메모)', async () => {
    const attributes = { contactFirstName: 'Youngsung', contactLastName: 'Son', contactPhone: '+82 10-2650-9367', contactEmail: L.email,
      demoAccountName: 'manchelin_review', demoAccountRequired: true, notes: L.notes };
    if (ASC_DEMO_PASSWORD) attributes.demoAccountPassword = ASC_DEMO_PASSWORD;
    const rd = await api('GET', '/v1/appStoreVersions/' + v.id + '/appStoreReviewDetail').catch(() => null);
    if (rd && rd.data) await api('PATCH', '/v1/appStoreReviewDetails/' + rd.data.id, { data: { type: 'appStoreReviewDetails', id: rd.data.id, attributes } });
    else await api('POST', '/v1/appStoreReviewDetails', { data: { type: 'appStoreReviewDetails', attributes, relationships: { appStoreVersion: { data: { type: 'appStoreVersions', id: v.id } } } } });
    return ASC_DEMO_PASSWORD ? '데모 비밀번호 포함' : '데모 비밀번호는 웹에서 직접 입력해 주세요';
  });
}

async function age() {
  const app = await findApp();
  const info = await appInfo(app.id);
  const ar = (await api('GET', '/v1/appInfos/' + info.id + '/ageRatingDeclaration')).data;
  // 애플은 모든 질문을 한 번에 받아요. 답: 회원 게시물(완밥 인증 피드)만 '예', 나머지는 모두 '없음/아니요'
  const skip = /^(ageRatingOverride|koreaAgeRatingOverride|gracRatingClassificationNumber|developerAgeRatingInfoUrl|kidsAgeBand)/;
  const ENUM = /References|contests|Simulated|Weapons|Themes|Information|Humor|Nudity|Fantasy|Realistic|Sadistic/;
  const a = {};
  for (const k of Object.keys(ar.attributes)) if (!skip.test(k)) a[k] = ENUM.test(k) ? 'NONE' : false;
  a.userGeneratedContent = true;
  for (let i = 0; i < 40; i++) {
    try {
      await api('PATCH', '/v1/ageRatingDeclarations/' + ar.id, { data: { type: 'ageRatingDeclarations', id: ar.id, attributes: a } });
      console.log('✅ 연령 등급 설문 ' + Object.keys(a).length + '개 답변 (회원 게시물=예, 나머지 없음)');
      break;
    } catch (e) {
      const m = e.message;
      const k = (m.match(/attribute '(\w+)'/) || m.match(/'(\w+)'\. Expected/) || [])[1];
      if (k && /Expected one of/.test(m)) { a[k] = 'NONE'; continue; }
      if (k && /boolean/i.test(m)) { a[k] = false; continue; }
      if (k && /must provide a value/i.test(m)) { a[k] = ENUM.test(k) ? 'NONE' : false; continue; }
      const bad = (m.match(/'(\w+)'/) || [])[1];
      if (bad && bad in a && /not (allowed|valid)|unknown|does not/i.test(m)) { delete a[bad]; continue; }
      console.log('❌ 연령 등급 — ' + m.slice(0, 400)); break;
    }
  }
  await step('콘텐츠 권리 (다른 회사 콘텐츠 안 씀)', () => api('PATCH', '/v1/apps/' + app.id, { data: { type: 'apps', id: app.id, attributes: { contentRightsDeclaration: 'DOES_NOT_USE_THIRD_PARTY_CONTENT' } } }).then(() => ''));
}

async function price() {
  const app = await findApp();
  await step('가격: 무료', async () => {
    const pp = await api('GET', '/v1/apps/' + app.id + '/appPricePoints?filter[territory]=KOR&limit=200');
    const free = pp.data.find(x => Number(x.attributes.customerPrice) === 0);
    if (!free) throw new Error('무료 가격 단계를 못 찾았어요');
    await api('POST', '/v1/appPriceSchedules', {
      data: { type: 'appPriceSchedules', relationships: { app: { data: { type: 'apps', id: app.id } }, baseTerritory: { data: { type: 'territories', id: 'KOR' } }, manualPrices: { data: [{ type: 'appPrices', id: '${p0}' }] } } },
      included: [{ type: 'appPrices', id: '${p0}', attributes: { startDate: null }, relationships: { appPricePoint: { data: { type: 'appPricePoints', id: free.id } } } }],
    });
    return '기준 국가 대한민국';
  });
  await step('판매 국가: 대한민국만 (배송·결제가 국내만이라서)', async () => {
    const all = [];
    let url = '/v1/territories?limit=200';
    while (url) { const j = await api('GET', url); all.push(...j.data.map(x => x.id)); url = j.links && j.links.next ? j.links.next.replace('https://api.appstoreconnect.apple.com', '') : null; }
    await api('POST', '/v2/appAvailabilities', {
      data: { type: 'appAvailabilities', attributes: { availableInNewTerritories: false }, relationships: { app: { data: { type: 'apps', id: app.id } }, territoryAvailabilities: { data: all.map(t => ({ type: 'territoryAvailabilities', id: '${' + t + '}' })) } } },
      included: all.map(t => ({ type: 'territoryAvailabilities', id: '${' + t + '}', attributes: { available: t === 'KOR' }, relationships: { territory: { data: { type: 'territories', id: t } } } })),
    });
    return '전체 ' + all.length + '개 국가 중 대한민국만';
  });
}

async function submit() {
  const app = await findApp();
  const v = await version(app.id, false);
  if (!v) throw new Error('버전이 없어요 → 먼저 meta');
  // 1) 처리 끝난 빌드 기다리기
  let build = null;
  for (let i = 0; i < 40; i++) {
    const b = await api('GET', '/v1/builds?filter[app]=' + app.id + '&filter[preReleaseVersion.version]=' + v.attributes.versionString + '&sort=-uploadedDate&limit=5&fields[builds]=version,processingState,uploadedDate,expired');
    build = b.data.find(x => x.attributes.processingState === 'VALID' && !x.attributes.expired);
    const st = b.data.map(x => '#' + x.attributes.version + ' ' + x.attributes.processingState).join(', ') || '빌드 없음';
    if (build) { console.log('빌드:', st); break; }
    console.log('빌드 기다리는 중 (' + (i + 1) + '/40): ' + st);
    await new Promise(r => setTimeout(r, 60000));
  }
  if (!build) throw new Error('처리 끝난 빌드가 없어요 (아이폰 앱 올리기가 끝났는지 확인)');
  // 수출 규정(암호화): Info.plist 에 ITSAppUsesNonExemptEncryption=false 가 있어서 따로 답할 필요 없어요
  await step('빌드 #' + build.attributes.version + ' 를 버전 ' + v.attributes.versionString + ' 에 붙이기', () =>
    api('PATCH', '/v1/appStoreVersions/' + v.id + '/relationships/build', { data: { type: 'builds', id: build.id } }).then(() => ''));
  // 2) 심사 제출
  const ok = await step('심사에 제출', async () => {
    const open = await api('GET', '/v1/reviewSubmissions?filter[app]=' + app.id + '&filter[platform]=IOS&filter[state]=READY_FOR_REVIEW,WAITING_FOR_REVIEW,IN_REVIEW,UNRESOLVED_ISSUES&limit=5');
    let sub = open.data.find(x => x.attributes.state === 'READY_FOR_REVIEW');
    const busy = open.data.find(x => x.attributes.state !== 'READY_FOR_REVIEW');
    if (busy) return '이미 심사 중이에요 (' + busy.attributes.state + ')';
    if (!sub) sub = (await api('POST', '/v1/reviewSubmissions', { data: { type: 'reviewSubmissions', attributes: { platform: 'IOS' }, relationships: { app: { data: { type: 'apps', id: app.id } } } } })).data;
    const items = await api('GET', '/v1/reviewSubmissions/' + sub.id + '/items');
    if (!items.data.length) await api('POST', '/v1/reviewSubmissionItems', { data: { type: 'reviewSubmissionItems', relationships: { reviewSubmission: { data: { type: 'reviewSubmissions', id: sub.id } }, appStoreVersion: { data: { type: 'appStoreVersions', id: v.id } } } } });
    await api('PATCH', '/v1/reviewSubmissions/' + sub.id, { data: { type: 'reviewSubmissions', id: sub.id, attributes: { submitted: true } } });
    return '제출 완료 — 보통 1~2일 안에 결과 메일이 와요';
  });
  if (!ok) process.exitCode = 1;
}

async function shots() {
  const L = listing();
  const app = await findApp();
  const v = await version(app.id, true);
  const vl = await versionLoc(v.id);
  if (!vl) throw new Error('버전 글(한국어)이 없어요 → 먼저 meta 실행');
  const TYPE = 'APP_IPHONE_67';   // 6.9·6.7인치 칸 (1290×2796)
  const sets = await api('GET', '/v1/appStoreVersionLocalizations/' + vl.id + '/appScreenshotSets');
  let set = sets.data.find(s => s.attributes.screenshotDisplayType === TYPE);
  if (!set) set = (await api('POST', '/v1/appScreenshotSets', { data: { type: 'appScreenshotSets', attributes: { screenshotDisplayType: TYPE }, relationships: { appStoreVersionLocalization: { data: { type: 'appStoreVersionLocalizations', id: vl.id } } } } })).data;
  const old = await api('GET', '/v1/appScreenshotSets/' + set.id + '/appScreenshots');
  for (const x of old.data) await api('DELETE', '/v1/appScreenshots/' + x.id);
  if (old.data.length) console.log('있던 스크린샷 ' + old.data.length + '장 지움');
  for (const f of L.shots) {
    await step('스크린샷 ' + path.basename(f), async () => {
      const buf = fs.readFileSync(f);
      const r = (await api('POST', '/v1/appScreenshots', { data: { type: 'appScreenshots', attributes: { fileName: path.basename(f), fileSize: buf.length }, relationships: { appScreenshotSet: { data: { type: 'appScreenshotSets', id: set.id } } } } })).data;
      for (const op of r.attributes.uploadOperations) {
        const h = Object.fromEntries((op.requestHeaders || []).map(x => [x.name, x.value]));
        const u = await fetch(op.url, { method: op.method, headers: h, body: buf.subarray(op.offset, op.offset + op.length) });
        if (!u.ok) throw new Error('올리기 ' + u.status);
      }
      await api('PATCH', '/v1/appScreenshots/' + r.id, { data: { type: 'appScreenshots', id: r.id, attributes: { uploaded: true, sourceFileChecksum: crypto.createHash('md5').update(buf).digest('hex') } } });
      return Math.round(buf.length / 1024) + 'KB';
    });
  }
}

if (process.argv[1] && process.argv[1].endsWith('asc.mjs')) {
  const needKey = cmd !== 'preview';
  if (needKey && (!ASC_KEY_ID || !ASC_ISSUER_ID || !ASC_KEY_P8)) { console.log('❌ ASC_KEY_ID · ASC_ISSUER_ID · ASC_KEY_P8 가 필요해요 (GitHub Secrets)'); process.exit(1); }
  const run = { status, preview: status, meta, shots, age, price, submit }[cmd];
  if (!run) { console.log('명령: status | preview | meta | shots | age | price | submit'); process.exit(1); }
  run().catch(e => { console.log('❌ ' + e.message); process.exit(1); });
}
