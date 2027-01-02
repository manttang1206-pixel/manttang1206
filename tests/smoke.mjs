// 맨슐랭 앱 자동 점검 (스모크 테스트)
// 실행: node tests/smoke.mjs   (playwright 필요)
// 실제 서버(Supabase·토스)에는 접속하지 않고, 화면이 깨지지 않는지만 확인해요.
import { createRequire } from 'node:module';
import path from 'node:path';
import fs from 'node:fs';
import { fileURLToPath } from 'node:url';

const { chromium } = createRequire(import.meta.url)('playwright');
const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const docs = (f) => 'file://' + path.join(root, 'docs', f);
const shots = process.env.SMOKE_SHOTS; // 폴더를 주면 화면을 저장해요
if (shots) fs.mkdirSync(shots, { recursive: true });

let failed = 0, passed = 0;
const ok = (name) => { passed++; console.log('  ✓ ' + name); };
const bad = (name, e) => { failed++; console.log('  ✗ ' + name + '\n      ' + String(e && e.message || e).split('\n')[0]); };
async function step(name, fn) { try { await fn(); ok(name); } catch (e) { bad(name, e); } }
const must = (cond, msg) => { if (!cond) throw new Error(msg); };

const browser = await chromium.launch();

async function newPage(errs) {
  const pg = await browser.newPage({ viewport: { width: 390, height: 844 } });
  pg.on('pageerror', (e) => errs.push('pageerror: ' + e.message));
  pg.on('console', (m) => {
    if (m.type() !== 'error') return;
    const t = m.text();
    if (/ERR_|Failed to load resource|fonts\.|net::/.test(t)) return; // 외부 글꼴·네트워크는 테스트 환경에서 막혀 있어요
    errs.push('console: ' + t);
  });
  // 실제 서버 키 없이 열어요 → 앱은 화면만 동작
  await pg.route('**/config.js', (r) => r.fulfill({ contentType: 'text/javascript',
    body: 'window.MANCHELIN_CONFIG={csPhone:"010-0000-0000",kakaoChannel:"https://pf.kakao.com/_test/chat",csHours:"평일 10:00 - 18:00"}' }));
  await pg.route('**/install.js', (r) => r.fulfill({ contentType: 'text/javascript', body: '' }));
  await pg.route(/^https?:\/\//, (r) => r.abort());
  return pg;
}
const visible = async (pg, sel) => pg.isVisible(sel);
const shot = async (pg, n) => { if (shots) { await pg.waitForTimeout(300); await pg.screenshot({ path: path.join(shots, n + '.png') }); } };
const sheetOpen = (pg) => pg.waitForSelector('#sheet:not([hidden])', { timeout: 3000 });
const closeSheet = async (pg) => { await pg.click('#scrim', { position: { x: 10, y: 10 } }); await pg.waitForTimeout(250); };

// ───────────────── 1. 신규 가입 ─────────────────
console.log('\n[1] 신규 가입');
{
  const errs = [];
  const pg = await newPage(errs);
  await pg.goto(docs('index.html'));
  await step('첫 화면이 열려요', async () => { await pg.waitForSelector('#su0Go', { state: 'visible' }); });
  await step('빈칸이면 다음으로 못 가요', async () => {
    await pg.click('#su0Go'); await pg.click('#su1Next');
    must(await visible(pg, '#su1'), '보호자 정보 화면에 머물러야 해요');
  });
  await step('보호자 정보 입력', async () => {
    // 한 번에 하나씩: 앞 질문에 답하고 [다음]을 누르면 다음 질문이 나와요
    must(!(await visible(pg, '#oPhone')), '처음엔 이름만 보여야 해요');
    await pg.fill('#oName', '테스트'); await pg.click('#su1Next');
    await pg.waitForSelector('#oPhone', { state: 'visible' }); await pg.waitForTimeout(700);
    await pg.fill('#oPhone', '01012345678'); await pg.click('#su1Next');
    await pg.waitForSelector('#oAddr', { state: 'visible' }); await pg.waitForTimeout(700);
    must((await pg.inputValue('#oPhone')) === '010-1234-5678', '전화번호 자동 하이픈');
    await pg.fill('#oAddr', '경기 수원시 영통구 광교중앙로248번길 40');
    await pg.click('#su1Next');
    await pg.waitForSelector('#su2', { state: 'visible' });
  });
  await step('반려견 정보 → 급여량 미리보기', async () => {
    await pg.fill('#pName', '맨땅이'); await pg.fill('#pBreed', '말티즈'); await pg.click('#su2Next');
    await pg.waitForSelector('#pKg', { state: 'visible' }); await pg.waitForTimeout(700);
    await pg.fill('#pBirth', '2021-03-01'); await pg.fill('#pKg', '3.4'); await pg.click('#su2Next');
    await pg.click('.pick[data-k="sex"] button >> nth=0');
    await pg.waitForSelector('.pick[data-k="neut"]', { state: 'visible' }); await pg.waitForTimeout(700);
    await pg.click('.pick[data-k="neut"] button >> nth=0');
    await pg.waitForSelector('.pick[data-k="body"]', { state: 'visible' }); await pg.waitForTimeout(700);
    const t = await pg.textContent('#feedPrev');
    must(/하루 급여량/.test(t) && /\d+g/.test(t), '급여량이 계산돼야 해요: ' + t.slice(0, 60));
    await pg.click('#su2Next');
    await pg.waitForSelector('#su3', { state: 'visible' });
  });
  await step('필수 동의 없이는 가입 안 돼요', async () => {
    await pg.click('#su3Done');
    must(await visible(pg, '#su3'), '동의 화면에 머물러야 해요');
  });
  await step('가입 완료 → 홈', async () => {
    await pg.check('#agAll'); await pg.click('#su3Done');
    await pg.waitForSelector('#home', { state: 'visible' });
    const st = await pg.evaluate(() => JSON.parse(localStorage.getItem('manchelin.v1')));
    must(st.owner && st.owner.name === '테스트' && st.pets.length === 1 && /^MJ/.test(st.myCode), '저장된 회원 정보 확인');
  });
  await shot(pg, '01-home-new');
  await step('스크립트 오류 없음', () => must(!errs.length, errs.join(' | ')));
  await pg.close();
}

// ───────────────── 2. 기존 회원 화면들 ─────────────────
console.log('\n[2] 기존 회원 화면');
{
  const errs = [];
  const pg = await newPage(errs);
  await pg.goto(docs('index.html'));
  await pg.evaluate(() => {
    const D = 864e5, now = Date.now();
    localStorage.setItem('manchelin.v1', JSON.stringify({
      owner: { name: '손영성', phone: '010-1234-5678', addr: '경기 수원시 영통구 광교중앙로248번길 40', addr2: '3층', zip: '16512' },
      consent: { terms: true, at: new Date(now - 60 * D).toISOString() }, myCode: 'MJTEST', bags: 2, stamped: ['11.02', '11.17', null],
      first: new Date(now - 40 * D).toISOString(), celebrated: true,
      pets: [{ name: '맨땅이', breed: '말티즈', birth: '2021-03-01', kg: 3.4, sex: 'm', neut: '1', body: 'ok', act: 'mid', worry: [], allergy: [], weights: [{ d: '2026-10-10', kg: 3.2 }] }], cur: 0,
      orders: [
        { id: 'a1b2c3d4-0000-0000-0000-000000000001', at: new Date(now - 3 * D).toISOString(), qty: 1, unit: 39000, ship: 3500, pay: 32500, disc: { coupon: 10000, method: 'KAKAOPAY' }, status: 'shipped', courier: 'CJ대한통운', tracking: '123456789012' },
        { id: 'a1b2c3d4-0000-0000-0000-000000000002', at: new Date(now).toISOString(), qty: 3, unit: 39000, ship: 0, pay: 107000, disc: { coupon: 10000, method: 'SAVED_CARD' }, status: 'paid' }],
      sub: { weeks: 6, qty: 3, next: new Date(now + 10 * D) }, card: { name: '국민카드 ••12' },
      inquiries: [{ id: 'q1', category: 'delivery', body: '언제 오나요?', answer: '내일 도착해요!', created_at: new Date(now).toISOString() }]
    }));
  });
  await pg.reload();
  await step('홈 + 스탬프 카드', async () => {
    await pg.waitForSelector('#home', { state: 'visible' });
    must(await pg.$('.ink.seal3, .slot.on'), '찍힌 스탬프가 보여야 해요');
  });
  await shot(pg, '02-home-member');
  await step('새 홈: 스탬프 링 · 바로가기 5개 (완밥 포함)', async () => {
    must(await pg.$('#orbit .ring .rs.on'), '스탬프 링에 채워진 칸이 있어야 해요');
    must((await pg.$$('#quick button')).length === 5, '바로가기 5개');
    await pg.click('#orbit .ring'); await sheetOpen(pg);
    must(await pg.$('#sheet .stsheet'), '링을 누르면 회원 혜택 시트');
    await closeSheet(pg);
  });
  await step('장바구니: 스탬프 미리보기 · +N봉 담기', async () => {
    await pg.click('#orderBtn'); await sheetOpen(pg);
    must(await pg.$('#sheet .spv'), '스탬프 미리보기 띠');
    while (await pg.$('#cMinus:not([disabled])')) { await pg.click('#cMinus'); await pg.waitForTimeout(150); }
    const b = await pg.$('#sheet .addup'); must(b, '+N봉 담기 버튼');
    await b.click(); await pg.waitForTimeout(300);
    must((await pg.textContent('#sheet .cartitem output')).trim() === '3봉', '담기 후 3봉');
    await closeSheet(pg);
  });
  await step('메뉴 열기 (항목이 잘리지 않음)', async () => {
    await pg.click('#menuBtn');
    await pg.waitForSelector('#drawer:not([hidden])');
    const h = await pg.$$eval('#drawer .mi', (els) => els.map((e) => e.getBoundingClientRect().height));
    must(h.length >= 5 && h.every((x) => x >= 40), '메뉴 항목 높이: ' + h.join(','));
  });
  await shot(pg, '03-menu');
  await step('주문 내역 → 배송중 주문 상세', async () => {
    await pg.click('[data-m="orders"]'); await sheetOpen(pg);
    await pg.click('[data-o="0"]');
    must(await pg.$('#oTrack'), '배송 조회 버튼');
  });
  await shot(pg, '04-order-shipped');
  await step('결제완료 주문: 배송지 변경·취소 화면', async () => {
    await pg.click('#oBack'); await pg.click('[data-o="1"]');
    must(await pg.$('#odAddr') && await pg.$('#oCancel'), '배송지 변경/취소 버튼');
    await pg.click('#oCancel'); must(await pg.$('#cNo'), '취소 확인 화면'); await pg.click('#cNo');
  });
  await closeSheet(pg);
  await step('고객센터: FAQ·카톡·문의내역', async () => {
    await pg.click('#menuBtn'); await pg.click('[data-m="help"]'); await sheetOpen(pg);
    const t = await pg.textContent('#sheet');
    must(/카카오톡/.test(t), '카카오톡 상담 버튼');
    must((await pg.$$('#sheet .faq details, #sheet details')).length >= 5, 'FAQ 5개 이상');
    await pg.click('#hMine');
    must(/내일 도착해요/.test(await pg.textContent('#sheet')), '답변 표시');
  });
  await step('1:1 문의: 사진 첨부·빼기·보내기', async () => {
    const png = { name: 'p.png', mimeType: 'image/png', buffer: Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==', 'base64') };
    await pg.click('#qNew'); await pg.waitForSelector('#qPh', { state: 'attached' });
    await pg.setInputFiles('#qPh', png); await pg.waitForSelector('#sheet .qth');
    await pg.click('#sheet [data-x="0"]'); must(!(await pg.$('#sheet .qth')), '사진 빼기');
    await pg.setInputFiles('#qPh', png); await pg.waitForSelector('#sheet .qth');
    await pg.fill('#qBody', '사진 첨부 점검'); await pg.click('#qSend');
    await pg.waitForSelector('#sheet .qcard .qth img');
    must(/사진 첨부 점검/.test(await pg.textContent('#sheet')), '내 문의 내역에 표시');
  });
  await shot(pg, '05-help');
  await closeSheet(pg);
  await step('설정: 알림 토글·큰 글씨', async () => {
    await pg.click('#menuBtn'); await pg.click('[data-m="settings"]'); await sheetOpen(pg);
    must((await pg.$$('#sheet .swi, #sheet input[type=checkbox]')).length >= 4, '알림 설정 스위치');
  });
  await shot(pg, '06-settings');
  await closeSheet(pg);
  await step('정기배송 날짜 변경', async () => {
    await pg.click('#subDate'); await sheetOpen(pg); await pg.click('[data-dd="7"]');
  });
  await step('몸무게 기록', async () => {
    await pg.waitForTimeout(300);
    if (!(await pg.$('#scrim[hidden]'))) await closeSheet(pg);
    await pg.click('#qW'); await sheetOpen(pg);
    await pg.fill('#wIn', '3.6'); await pg.click('#wSave');
    const st = await pg.evaluate(() => JSON.parse(localStorage.getItem('manchelin.v1')));
    must(st.pets[0].kg === 3.6, '몸무게 저장: ' + st.pets[0].kg);
  });
  await step('회원 달성 축하 화면', async () => {
    if (!(await pg.$('#scrim[hidden]'))) await closeSheet(pg);
    await pg.evaluate(() => { App.S.bags = 3; App.S.celebrated = false; App.render(); });
    await pg.waitForSelector('#cele:not([hidden])', { timeout: 4000 });
    await pg.click('#celeOk');
  });
  await step('스크립트 오류 없음', () => must(!errs.length, errs.join(' | ')));
  await pg.close();
}

// ───────────────── 2b. 첫 2주 케어 카드 ─────────────────
console.log('\n[2b] 첫 2주 케어');
{
  const errs = [];
  const pg = await newPage(errs);
  await pg.goto(docs('index.html'));
  const setDays = async (d) => {
    await pg.evaluate((d) => {
      const at = new Date(Date.now() - d * 864e5).toISOString();
      localStorage.setItem('manchelin.v1', JSON.stringify({ owner: { name: '테스트', phone: '010-1234-5678', addr: '수원' }, consent: { terms: true }, myCode: 'MJTEST',
        bags: 1, stamped: ['12.01', null, null], first: at, celebrated: true, cur: 0,
        pets: [{ name: '맨땅이', breed: '말티즈', birth: '2021-03-01', kg: 3.4, sex: 'm', neut: '1', body: 'ok', act: 'mid', worry: [], allergy: [] }],
        orders: [{ id: 'o1', at, qty: 1, pay: 32500, status: 'paid' }] }));
    }, d);
    await pg.reload(); await pg.waitForSelector('#home', { state: 'visible' });
  };
  await step('3일차: 사료 전환 50% 안내', async () => {
    await setDays(3);
    must(/50%/.test(await pg.textContent('#careSec')), '전환 비율 50%');
    await pg.click('#mixMore'); await sheetOpen(pg);
    must((await pg.$$('.mixt>div')).length === 7, '7일 전환표');
    await pg.click('#mxOk');
  });
  await shot(pg, '02b-care-mix');
  await step('9일차: "잘 먹나요?" → 답하면 저장되고 카드가 사라져요', async () => {
    await setDays(9);
    await pg.click('[data-fit="good"]'); await sheetOpen(pg);
    const st = await pg.evaluate(() => JSON.parse(localStorage.getItem('manchelin.v1')));
    must(st.fit && st.fit.v === 'good', '만족도 저장');
    must(await pg.isHidden('#careSec'), '카드 숨김');
  });
  await step('30일차: 케어 카드 없음', async () => { await setDays(30); must(await pg.isHidden('#careSec'), '카드 숨김'); });
  await step('스크립트 오류 없음', () => must(!errs.length, errs.join(' | ')));
  await pg.close();
}

// ───────────────── 3. 관리자 화면 (예시 데이터) ─────────────────
console.log('\n[3] 관리자 화면');
{
  const errs = [];
  const pg = await newPage(errs);
  await pg.goto(docs('admin.html') + '?mock');
  await step('주문 목록', async () => { await pg.waitForSelector('#mockBanner:not([hidden])', { timeout: 5000 }); });
  for (const tab of ['1:1 문의', '성장 지표']) {
    await step('탭: ' + tab, async () => { await pg.click('text=' + tab); await pg.waitForTimeout(300); });
  }
  await step('문의 답변: 자주 쓰는 답변 넣기 + 자동 새로고침에도 안 지워짐', async () => {
    await pg.click('text=1:1 문의'); await pg.click('#qList [data-tq][data-ti="0"]');
    const v = await pg.inputValue('#qList textarea[data-q]');
    must(/출발|배송 완료/.test(v), '자주 쓰는 답변이 들어가요');
    await pg.evaluate(() => keepDrafts(show));
    must((await pg.inputValue('#qList textarea[data-q]')) === v, '새로고침 뒤에도 그대로');
  });
  await shot(pg, '07-admin');
  await step('스크립트 오류 없음', () => must(!errs.length, errs.join(' | ')));
  await pg.close();
}

// ───────────────── 3-2. 견생 테스트 (가입 없이) ─────────────────
console.log('\n[3-2] 견생 테스트');
{
  const errs = [];
  const pg = await newPage(errs);
  await pg.goto(docs('test.html'));
  await step('8문항 → 결과 → 가입 버튼', async () => {
    await pg.fill('#dogName', '콩이');
    await pg.click('#startBtn');
    for (let i = 0; i < 8; i++) { await pg.waitForSelector('#opts button', { state: 'visible' }); await pg.click('#opts button >> nth=' + (i % 3)); await pg.waitForTimeout(450); }
    await pg.waitForSelector('#result:not([hidden])', { timeout: 6000 });
    must(/from=test/.test(await pg.getAttribute('#ctaBtn', 'href')), '가입 버튼 링크');
  });
  await step('스크립트 오류 없음', () => must(!errs.length, errs.join(' | ')));
  await pg.close();
}

// ───────────────── 3-3. 안전장치 (예전에 고친 문제가 다시 생기지 않게) ─────────────────
console.log('\n[3-3] 안전장치');
{
  const seed = (extra) => Object.assign({
    owner: { name: '테스트' }, consent: { terms: true, at: new Date().toISOString() }, myCode: 'MJTEST', bags: 1, celebrated: true,
    first: new Date(Date.now() - 20 * 864e5).toISOString(),
    pets: [{ name: '보리', breed: '말티즈', birth: '2021-03-01', kg: 9.5, sex: 'm', neut: '1', body: 'ok', act: 'mid', worry: [], allergy: [], weights: [{ d: '2026-10-10', kg: 9.5 }] }], cur: 0,
    orders: [{ id: 'x1', at: new Date(Date.now() - 20 * 864e5).toISOString(), qty: 1, pay: 39000, status: 'delivered' }]
  }, extra || {});
  const open = async (state) => {
    const errs = []; const pg = await newPage(errs);
    await pg.addInitScript((v) => { if (!sessionStorage.getItem('seeded')) { localStorage.setItem('manchelin.v1', v); sessionStorage.setItem('seeded', '1'); } }, typeof state === 'string' ? state : JSON.stringify(state));
    await pg.goto(docs('index.html')); await pg.waitForTimeout(900);
    return { pg, errs };
  };
  await step('저장 기록이 깨져도(목록 자리에 글자) 멈추지 않고 첫 화면', async () => {
    const { pg, errs } = await open(JSON.stringify({ owner: 'x', pets: 'y', orders: 'z', bags: '3' }));
    must(await visible(pg, '#su0'), '첫 화면이 보여야 해요'); must(!errs.length, errs.join(' | ')); await pg.close();
  });
  await step('보호자는 있는데 아이 정보가 비면 아이 정보 입력으로', async () => {
    const { pg, errs } = await open({ owner: { name: '김' }, pets: [{ name: '초코' }] });
    must(await visible(pg, '#su2'), '아이 정보 화면이 보여야 해요'); must(!errs.length, errs.join(' | ')); await pg.close();
  });
  await step('몸무게 오타(9.5 → 19)는 한 번 더 눌러야 저장', async () => {
    const { pg, errs } = await open(seed());
    await pg.evaluate(() => weightSheet()); await sheetOpen(pg);
    await pg.fill('#wIn', '19'); await pg.click('#wSave'); await pg.waitForTimeout(200);
    must(await pg.evaluate(() => S.pets[0].kg) === 9.5, '첫 번째 누름에서는 저장되면 안 돼요');
    await pg.click('#wSave'); await pg.waitForTimeout(200);
    must(await pg.evaluate(() => S.pets[0].kg) === 19, '두 번째 누름에서 저장');
    must(!errs.length, errs.join(' | ')); await pg.close();
  });
  await step('아이폰 노치 자리: 홈 맨 위 버튼이 시계 밑에 가려지지 않아요', async () => {
    const { pg, errs } = await open(seed());
    const cdp = await pg.context().newCDPSession(pg);
    try { await cdp.send('Emulation.setSafeAreaInsetsOverride', { insets: { top: 59, bottom: 34, left: 0, right: 0 } }); } catch (e) { await pg.close(); return; } // 지원 안 하는 브라우저면 건너뛰기
    await pg.evaluate(() => homeLock()); await pg.waitForTimeout(300);
    const top = await pg.evaluate(() => { const b = document.querySelector('#home header button, #home header [role=button], #wrapBtn:not([hidden])') || document.querySelector('#home header'); return b.getBoundingClientRect().top; });
    must(top >= 58, '맨 위 버튼 위치 ' + top.toFixed(1) + 'px (59px 근처 아래여야 해요)');
    must(!errs.length, errs.join(' | ')); await pg.close();
  });
  await step('정보 수정을 저장하지 않고 나가면 원래대로', async () => {
    const { pg, errs } = await open(seed());
    await pg.evaluate(() => editPet()); await pg.waitForSelector('#su2', { state: 'visible' });
    await pg.fill('#pName', '바뀐이름'); await pg.fill('#pKg', '95'); await pg.click('#su2Next'); await pg.waitForTimeout(200);
    await pg.click('#su2Back'); await pg.waitForTimeout(300);
    must(await pg.evaluate(() => S.pets[0].name) === '보리', '이름이 원래대로여야 해요');
    must(await pg.evaluate(() => S.pets[0].kg) === 9.5, '몸무게가 원래대로여야 해요');
    must(!errs.length, errs.join(' | ')); await pg.close();
  });
}

// ───────────────── 4. 공개 파일 점검 ─────────────────
console.log('\n[4] 공개 파일 점검');
{
  const files = fs.readdirSync(path.join(root, 'docs')).filter((f) => /\.(html|js|json|webmanifest)$/.test(f));
  const all = files.map((f) => [f, fs.readFileSync(path.join(root, 'docs', f), 'utf8')]);
  await step('칼럼 권한이 있는 표에 upsert를 쓰지 않아요 (권한 오류로 저장 안 됨)', () => {
    const db = fs.readFileSync(path.join(root, 'docs', 'db.js'), 'utf8');
    for (const t of ['subscriptions', 'customers', 'orders', 'billing']) must(!new RegExp("from\\('" + t + "'\\)\\s*\\.upsert").test(db), t + ' upsert 발견');
  });
  await step('비밀 키가 공개 파일에 없어요', () => {
    const bad = [/\b(test|live)_sk_[A-Za-z0-9]/, /\b(test|live)_gsk_/, /-----BEGIN [A-Z ]*PRIVATE KEY/, /sb_secret_[A-Za-z0-9]/];
    for (const [f, t] of all) {
      for (const re of bad) must(!re.test(t), f + ' 에서 발견: ' + re);
      // Supabase JWT 키는 role이 anon인 것만 공개해도 돼요
      for (const jwt of t.match(/eyJ[A-Za-z0-9_-]+\.eyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+/g) || []) {
        const role = JSON.parse(Buffer.from(jwt.split('.')[1], 'base64url').toString()).role;
        must(role === 'anon', f + ' 에 ' + role + ' 키가 있어요');
      }
    }
  });
  await step('약관·개인정보처리방침에 사업자 정보', () => {
    for (const f of ['terms.html', 'privacy.html', 'delete-account.html', 'support.html']) {
      const t = fs.readFileSync(path.join(root, 'docs', f), 'utf8');
      must(/205-40-27819/.test(t), f + ': 사업자등록번호');
    }
  });
  await step('고객센터 페이지에 앱의 자주 묻는 질문이 모두 있어요', () => {
    const t = fs.readFileSync(path.join(root, 'docs', 'support.html'), 'utf8');
    const app = fs.readFileSync(path.join(root, 'prototype', 'src.html'), 'utf8');
    const faq = app.slice(app.indexOf('const FAQ=['), app.indexOf('];', app.indexOf('const FAQ=[')));
    const qs = [...faq.matchAll(/\['([^']*)','/g)].map(m => m[1]);
    must(qs.length >= 5, 'FAQ 질문 수');
    for (const q of qs) must(t.includes(q.replace(/&/g, '&amp;')), '고객센터에 없음: ' + q);
    must(/pf\.kakao\.com/.test(t) && /010-2650-9367/.test(t), '연락처');
  });
  await step('서비스워커 캐시 이름이 있어요', () => {
    must(/manchelin-v\d+/.test(fs.readFileSync(path.join(root, 'docs', 'sw.js'), 'utf8')), 'sw.js 캐시 이름');
  });
}

await browser.close();
console.log('\n결과: 통과 ' + passed + ' / 실패 ' + failed);
process.exit(failed ? 1 : 0);
