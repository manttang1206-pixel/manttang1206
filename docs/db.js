/* 맨슐랭 데이터 연결 (Supabase)
   앱(index.html)이 window.App 으로 상태를 열어주면, 여기서 서버에 저장해요.
   - 고객은 기기마다 익명 계정으로 자동 로그인돼요 (Supabase 설정에서 Anonymous sign-ins 켜기).
   - 실패하면 다음 저장 때 다시 시도해요. */
(function () {
  var cfg = window.MANCHELIN_CONFIG || {};
  if (!cfg.supabaseUrl || !cfg.supabaseAnonKey) { window.MDB = null; return; }

  var LIB = 'https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2.45.4/dist/umd/supabase.js';
  var sb = null, uid = null, readyP = null, busy = false, again = false;

  function loadLib() {
    return new Promise(function (ok, no) {
      if (window.supabase && window.supabase.createClient) return ok();
      var s = document.createElement('script'); s.src = LIB; s.onload = ok; s.onerror = no; document.head.appendChild(s);
    });
  }
  function ready() {
    if (readyP) return readyP;
    readyP = loadLib().then(function () {
      sb = window.supabase.createClient(cfg.supabaseUrl, cfg.supabaseAnonKey, { auth: { persistSession: true, storageKey: 'manchelin.auth' } });
      return sb.auth.getSession();
    }).then(function (r) {
      if (r.data && r.data.session) return r.data.session;
      return sb.auth.signInAnonymously().then(function (x) { if (x.error) throw x.error; return x.data.session; });
    }).then(function (s) { uid = s.user.id; return sb; })
      .catch(function (e) { readyP = null; throw e; });
    return readyP;
  }
  function dataUrlToBlob(u) {
    var p = u.split(','), bin = atob(p[1]), n = bin.length, a = new Uint8Array(n);
    for (var i = 0; i < n; i++) a[i] = bin.charCodeAt(i);
    return new Blob([a], { type: 'image/jpeg' });
  }
  function S() { return window.App && window.App.S; }

  async function pushProfile() {
    var st = S(); if (!st || !st.owner) return;
    if (/[?&]demo/.test(location.search)) return; // 시안 확인용(?demo) 상태는 서버에 저장하지 않음
    await ready();
    var o = st.owner, P = st.pet;
    var c = {
      id: uid, name: o.name, phone: o.phone, email: o.email || null, zip: o.zip || null, addr: o.addr || null, addr2: o.addr2 || null,
      marketing: !!(st.consent && st.consent.marketing), consent: st.consent || {},
      source_coupon: st.source && st.source.coupon || null, source_ref: st.source && st.source.ref || null,
      invite_code: st.myCode
    };
    // 이미 있으면 수정할 수 있는 칸만 고치고, 없으면 새로 만들어요
    var upd = { name: c.name, phone: c.phone, email: c.email, zip: c.zip, addr: c.addr, addr2: c.addr2,
      marketing: c.marketing, consent: c.consent, invite_code: c.invite_code, notify: st.notify || {}, feedback: st.fit || null };
    var r = await sb.from('customers').update(upd).eq('id', uid).select('id');
    if (r.error) throw r.error;
    if (!r.data || !r.data.length) {
      r = await sb.from('customers').insert(c);
      if (r.error) throw r.error;
    }
    if (st.source && st.source.ref && !st.refClaimed) {
      await sb.rpc('claim_referral', { code: st.source.ref });
      st.refClaimed = true;
      var refreshAfter = true; // 확인 결과(코드가 맞는지)를 화면 할인에 반영 — 쿠폰 등록까지 끝난 뒤에
    }
    if (st.source && st.source.coupon && !st.couponClaimed) {
      var cc = await sb.rpc('claim_coupon', { code: st.source.coupon });
      if (!cc.error) { st.couponClaimed = true; }
      else if (/not available|invalid/.test(cc.error.message || '')) { st.source.coupon = null; st.couponClaimed = true; log('coupon', 'rejected'); }
    }
    if (refreshAfter) setTimeout(refresh, 300);
    var pets = st.pets && st.pets.length ? st.pets : [P];
    for (var i = 0; i < pets.length; i++) {
      var Q = pets[i];
      var F = window.App.feed && Q.kg > 0 && Q.birth ? window.App.feed(Q) : null;
      var pet = {
        customer_id: uid, name: Q.name, breed: Q.breed || null, birth: Q.birth || null, kg: Q.kg || null,
        sex: Q.sex || null, neutered: Q.neut === '' ? null : Q.neut === '1', body: Q.body, activity: Q.act,
        worries: Q.worry || [], allergies: Q.allergy || [], daily_grams: F ? F.g : null, sort: i
      };
      if (Q.dbId) pet.id = Q.dbId;
      var pr = await sb.from('pets').upsert(pet).select('id').single();
      if (pr.error) throw pr.error;
      Q.dbId = pr.data.id;
      window.App.save();   // 사진 올리기가 실패해도 같은 아이를 두 번 만들지 않게 바로 기록
      if (Q.photo && Q.photoSynced !== Q.photo.length) {
        var path = uid + '/' + Q.dbId + '.jpg';
        var up = await sb.storage.from('pet-photos').upload(path, dataUrlToBlob(Q.photo), { upsert: true, contentType: 'image/jpeg' });
        if (up.error) throw up.error;
        await sb.from('pets').update({ photo_path: path }).eq('id', Q.dbId);
        Q.photoSynced = Q.photo.length;
      }
    }
    // 보호자가 지운 아이: 표시해 둔 것만 지워요 (다른 폰에서 만든 아이를 실수로 지우지 않게)
    if (st.removedPets && st.removedPets.length) {
      var rm = st.removedPets.slice();
      var dr = await sb.from('pets').delete().eq('customer_id', uid).in('id', rm);
      if (dr.error) throw dr.error;
      try { await sb.storage.from('pet-photos').remove(rm.map(function (id) { return uid + '/' + id + '.jpg'; })); } catch (e) {}
      st.removedPets = (st.removedPets || []).filter(function (id) { return rm.indexOf(id) < 0; });
      window.App.save();
    }
    // 고객이 이 폰에서 바꾼 경우에만 저장해요
    // (서버가 결제 실패로 멈춘 정기배송을 옛 화면이 다시 켜지 않게)
    // upsert는 칼럼 권한 때문에 막혀요 → 있으면 고치고, 없으면 새로 만들어요
    if (st.sub && subKey(st.sub) !== st.subSynced) {
      var sv = { weeks: st.sub.weeks, qty: st.sub.qty, next_at: ymdL(st.sub.next), active: true };
      var su = await sb.from('subscriptions').update(sv).eq('customer_id', uid).select('customer_id');
      if (su.error) throw su.error;
      if (!su.data || !su.data.length) {
        sv.customer_id = uid;
        su = await sb.from('subscriptions').insert(sv);
        if (su.error) throw su.error;
      }
    } else if (!st.sub && st.subWasOn) {
      var so = await sb.from('subscriptions').update({ active: false }).eq('customer_id', uid);
      if (so.error) throw so.error;
    }
    st.subWasOn = !!st.sub; st.subSynced = st.sub ? subKey(st.sub) : null;
    window.App.save();
  }

  // 폰 날짜 그대로 'YYYY-MM-DD' (toISOString은 세계 표준시라 한국 오전 9시 전·자정 날짜가 전날로 바뀌어요)
  function ymdL(v) { var d = new Date(v); return d.getFullYear() + '-' + ('0' + (d.getMonth() + 1)).slice(-2) + '-' + ('0' + d.getDate()).slice(-2); }
  function subKey(x) { return x.weeks + '/' + x.qty + '/' + ymdL(x.next); }

  // 여러 번 불려도 한 번에 하나씩, 끝나고 한 번 더
  function push() {
    if (busy) { again = true; return; }
    busy = true;
    pushProfile().catch(function (e) { console.warn('[맨슐랭] 저장 실패, 다음에 다시 시도해요', e); if (navigator.onLine) log('save-fail', (e && (e.message || e.code)) || String(e)); })
      .then(function () { busy = false; registerPush(); if (again) { again = false; push(); } });
  }

  async function order() { /* 주문은 결제 서버(pay 함수)가 저장해요 */ }

  // ---------- 서버에서 최신 혜택 상태 불러오기 ----------
  async function refresh() {
    try {
      await ready();
      var st = S(); if (!st || !st.owner) return;
      var r = await Promise.all([
        sb.from('customers').select('stamps,tickets,credit,free_bags,first_order_at,last_order_at,coupon_expires_at,referred_by,friend_discount_used').eq('id', uid).maybeSingle(),
        sb.rpc('my_card'),
        sb.from('subscriptions').select('weeks,qty,next_at,active,fail_count,updated_at').eq('customer_id', uid).maybeSingle(),
        sb.from('orders').select('id,created_at,updated_at,qty,unit_price,shipping,discounts,amount,is_subscription,status,courier,tracking_no,addr_snapshot,refund_reason,refunded_at').eq('customer_id', uid).neq('status', 'pending').order('created_at', { ascending: false }).limit(50),
        sb.from('inquiries').select('id,category,order_id,body,answer,answered_at,created_at,photos').eq('customer_id', uid).order('created_at', { ascending: false }).limit(30)
      ]);
      var c = r[0].data;
      if (c) {
        st.bags = c.stamps; st.tickets = c.tickets; st.credit = c.credit; st.freeBags = c.free_bags;
        st.first = c.first_order_at || null; st.couponUntil = c.coupon_expires_at || null;
        // 할인은 결제 서버(quote_for)와 같은 규칙으로 맞춰요: 친구 할인은 초대가 확인되고 아직 첫 주문 전일 때만,
        // 다시 오면 할인은 마지막 주문이 30일 넘었을 때
        // (가입 직후 초대 코드 확인이 아직 안 끝났으면 기다려요)
        var refPending = st.source && st.source.ref && !st.refClaimed;
        st.friendDisc = (c.referred_by || refPending) && !c.friend_discount_used && !c.last_order_at ? 10000 : 0;
        st.comeback = c.last_order_at && Date.now() - new Date(c.last_order_at).getTime() > 30 * 864e5 ? 10000 : 0;
        if (st.stamped) for (var i = 0; i < 3; i++) if (i < c.stamps && !st.stamped[i]) st.stamped[i] = '✓';
      }
      var card = r[1].data && r[1].data[0];
      st.card = card ? { name: cardName(card) } : null;
      var s = r[2].data;
      st.sub = s && s.active ? { weeks: s.weeks, qty: s.qty, next: new Date(s.next_at) } : null;
      st.subWasOn = !!st.sub; st.subSynced = st.sub ? subKey(st.sub) : null;
      if (c) { var away = st.comeback > 0 && !st.sub; if (away !== !!st.dormant) { st.dormant = away; if (!away) st.reason = null; } }
      // 정기배송 결제 실패: 1~2번이면 다시 시도 중, 3번이면 멈춤
      st.subFail = s && s.fail_count > 0 ? { n: s.fail_count, stopped: !s.active && s.fail_count >= 3 } : null;
      // 멈춘 지 2주가 지나면 더 이상 경고하지 않아요 (고객이 일부러 안 켠 것으로 봐요)
      if (st.subFail && st.subFail.stopped && Date.now() - new Date(s.updated_at).getTime() > 14 * 864e5) st.subFail = null;
      if (r[3].data) st.orders = r[3].data.filter(function (o) { return o.status !== 'canceled'; })
        .map(function (o) { return { id: o.id, at: o.created_at, upd: o.updated_at, qty: o.qty, unit: o.unit_price, ship: o.shipping, disc: o.discounts || {}, pay: o.amount, sub: o.is_subscription,
          status: o.status, tracking: o.tracking_no, courier: o.courier, addr: o.addr_snapshot, refund: o.refund_reason, refundedAt: o.refunded_at }; });
      if (r[4].data) st.inquiries = r[4].data;
      window.App.save(); window.App.render();
    } catch (e) { console.warn('[맨슐랭] 불러오기 실패', e); }
  }
  function cardName(c) {
    var n = String(c.card_number || ''), last = (n.match(/\d{2,4}(?=\D*$)/) || [''])[0];
    var co = String(c.card_company || '카드');
    if (!/카드$/.test(co)) co += '카드';
    return co + (last ? ' ••' + last.slice(-2) : '');
  }

  // ---------- 결제 ----------
  async function quote(qty, useCredit) {
    await ready();
    var r = await sb.rpc('my_quote', { qty: qty, use_credit: !!useCredit });
    if (r.error) throw r.error;
    return r.data;
  }
  async function callFn(name, body) {
    await ready();
    // 토스 키는 '대한민국에서 온 요청만' 허용해요 → 결제 서버를 서울에서 실행
    var r = await sb.functions.invoke(name, { body: body, headers: { 'x-region': 'ap-northeast-2' } });
    if (r.error) {
      var msg = r.error.message;
      try { var j = await r.error.context.json(); msg = j.error || msg; } catch (e) {}
      throw new Error(msg);
    }
    return r.data;
  }
  async function pay(opt) {
    var d = await callFn('pay', { qty: opt.qty, useCredit: !!opt.useCredit, subscribe: opt.weeks ? { weeks: opt.weeks } : null });
    var st = S(), c = d.customer;
    if (c) { st.bags = c.stamps; st.tickets = c.tickets; st.credit = c.credit; st.freeBags = c.free_bags; st.first = c.first_order_at; }
    if (d.subscription) st.sub = { weeks: d.subscription.weeks, qty: d.subscription.qty, next: new Date(d.subscription.next_at) }; if (d.subscription) { st.subWasOn = true; st.subSynced = subKey(st.sub); }
    return d;
  }
  // 카드 등록: 토스 화면으로 갔다가 ?billing=ok 로 돌아와요
  function loadToss() {
    return new Promise(function (ok, no) {
      if (window.TossPayments) return ok();
      var s = document.createElement('script'); s.src = 'https://js.tosspayments.com/v2/standard'; s.onload = ok; s.onerror = no; document.head.appendChild(s);
    });
  }
  async function registerCard() {
    await ready(); await loadToss();
    var st = S(), base = location.origin + location.pathname;
    var tp = window.TossPayments(uid && uid === cfg.reviewerId && cfg.tossTestClientKey ? cfg.tossTestClientKey : cfg.tossClientKey);
    await tp.payment({ customerKey: uid }).requestBillingAuth({
      method: 'CARD', successUrl: base + '?billing=ok', failUrl: base + '?billing=fail',
      customerName: st.owner && st.owner.name, customerEmail: st.owner && st.owner.email || undefined
    });
  }
  // 토스에서 돌아온 창(아이폰은 앱 밖 사파리 창일 수 있어요)에서도 되도록 로그인 없이 호출해요
  async function finishCard(authKey, customerKey) {
    var r = await fetch(cfg.supabaseUrl + '/functions/v1/billing-issue', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', apikey: cfg.supabaseAnonKey, Authorization: 'Bearer ' + cfg.supabaseAnonKey, 'x-region': 'ap-northeast-2' },
      body: JSON.stringify({ authKey: authKey, customerKey: customerKey })
    });
    var d = await r.json().catch(function () { return {}; });
    if (!r.ok) throw new Error(d.error || '카드 등록에 실패했어요');
    var st = S(), card = { name: cardName(d) };
    if (st && st.owner) { st.card = card; window.App.save(); }
    return card;
  }


  async function reason(r) {
    try { await ready(); await sb.from('dormant_reasons').insert({ customer_id: uid, reason: r }); } catch (e) {}
  }
  async function friends() {
    try {
      await ready();
      var r = await sb.rpc('my_referrals'); if (r.error) return;
      var st = S(); if (!st) return;
      st.friends = (r.data || []).map(function (f) {
        if (!f.name_masked) return { n: '탈퇴한 친구', del: true, s: '탈퇴했어요', o: Math.min(3, f.stamps), got: f.reward };
        return { n: f.name_masked, s: f.stamps >= 3 ? '회원 달성' : f.stamps > 0 ? f.stamps + '봉 주문' : '가입함 · 주문 전', o: Math.min(3, f.stamps), got: f.reward };
      });
      window.App.render();
    } catch (e) {}
  }

  // ---------- 다른 방법으로 결제 (토스 결제창) ----------
  var EASY = { KAKAOPAY: 'KAKAOPAY', NAVERPAY: 'NAVERPAY', TOSSPAY: 'TOSSPAY' };
  async function payOther(method, opt) {
    var d = await callFn('checkout', { action: 'create', qty: opt.qty, useCredit: !!opt.useCredit, method: method });
    if (d.done) { var st0 = S(), c0 = d.customer; if (c0) { st0.bags = c0.stamps; st0.tickets = c0.tickets; st0.credit = c0.credit; st0.freeBags = c0.free_bags; st0.first = c0.first_order_at; } return d; }
    await loadToss();
    var base = location.origin + location.pathname;
    // 토스 심사용 계정은 테스트 키로 결제창을 열어요 (서버도 그 주문만 테스트 키로 승인해요)
    var tp = window.TossPayments(uid && uid === cfg.reviewerId && cfg.tossTestClientKey ? cfg.tossTestClientKey : cfg.tossClientKey);
    var req = {
      method: method === 'TRANSFER' ? 'TRANSFER' : 'CARD', amount: { currency: 'KRW', value: d.amount }, orderId: d.orderId, orderName: d.orderName,
      successUrl: base + '?pay=ok', failUrl: base + '?pay=fail&orderId=' + d.orderId,
      customerName: d.customerName || undefined, customerEmail: d.customerEmail || undefined,
    };
    if (method === 'TRANSFER') req.transfer = { cashReceipt: { type: '소득공제' }, useEscrow: false };
    else req.card = EASY[method] ? { flowMode: 'DIRECT', easyPay: EASY[method] } : { flowMode: 'DEFAULT' };
    await tp.payment({ customerKey: uid }).requestPayment(req);
    return { redirected: true };
  }
  // 토스에서 돌아온 창(아이폰은 앱 밖 사파리 창일 수 있어요)에서도 되도록 로그인 없이 승인해요
  async function confirmPay(paymentKey, orderId, amount) {
    var r = await fetch(cfg.supabaseUrl + '/functions/v1/checkout', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', apikey: cfg.supabaseAnonKey, Authorization: 'Bearer ' + cfg.supabaseAnonKey, 'x-region': 'ap-northeast-2' },
      body: JSON.stringify({ action: 'confirm', paymentKey: paymentKey, orderId: orderId, amount: Number(amount) })
    });
    var d = await r.json().catch(function () { return {}; });
    if (!r.ok) throw new Error(d.error || '결제 승인에 실패했어요');
    var st = S(), c = d.customer;
    if (st && st.owner && c) { st.bags = c.stamps; st.tickets = c.tickets; st.credit = c.credit; st.freeBags = c.free_bags; st.first = c.first_order_at; window.App.save(); }
    return d;
  }
  function abandon(orderId) {
    return fetch(cfg.supabaseUrl + '/functions/v1/checkout', {
      method: 'POST', headers: { 'Content-Type': 'application/json', apikey: cfg.supabaseAnonKey, Authorization: 'Bearer ' + cfg.supabaseAnonKey, 'x-region': 'ap-northeast-2' },
      body: JSON.stringify({ action: 'abandon', orderId: orderId })
    }).catch(function () {});
  }

  // ---------- 주문 셀프서비스 ----------
  async function cancelOrder(id) {
    var d = await callFn('my-order', { action: 'cancel', orderId: id });
    var st = S(), c = d.customer;
    if (c) { st.bags = c.stamps; st.tickets = c.tickets; st.credit = c.credit; st.freeBags = c.free_bags; st.first = c.first_order_at; }
    await refresh();
    return d;
  }
  async function receipt(id) { var d = await callFn('my-order', { action: 'receipt', orderId: id }); return d.url; }
  async function changeAddr(id, a) {
    await ready();
    var r = await sb.rpc('change_order_addr', { oid: id, a: a });
    if (r.error) throw new Error(r.error.message);
    return r.data;
  }
  // ---------- 1:1 문의 ----------
  // photos: 줄인 사진(dataURL) 최대 3장 → 비공개 저장소 inquiry-photos/{내 id}/ 에 올리고 경로만 문의에 남겨요
  async function ask(category, body, orderId, photos) {
    await ready();
    var paths = [];
    try {
      for (var i = 0; i < (photos || []).length && i < 3; i++) {
        var path = uid + '/' + Date.now().toString(36) + i + Math.random().toString(36).slice(2, 8) + '.jpg';
        var up = await sb.storage.from('inquiry-photos').upload(path, dataUrlToBlob(photos[i]), { contentType: 'image/jpeg' });
        if (up.error) throw new Error('사진을 올리지 못했어요. 잠시 뒤 다시 해 주세요');
        paths.push(path);
      }
      var r = await sb.from('inquiries').insert({ customer_id: uid, category: category, body: body, order_id: orderId || null, photos: paths });
      if (r.error) throw new Error(r.error.message);
    } catch (e) {
      if (paths.length) try { await sb.storage.from('inquiry-photos').remove(paths); } catch (x) {}
      throw e;
    }
    await refresh();
  }
  // 문의 사진 보기용 임시 주소 (1시간)
  async function inqUrls(paths) {
    await ready();
    var r = await sb.storage.from('inquiry-photos').createSignedUrls(paths, 3600);
    var m = {};
    (r.data || []).forEach(function (x) { if (x.signedUrl) m[x.path] = x.signedUrl; });
    return m;
  }
  // ---------- 체중 기록 ----------
  async function weigh(pet, kg, day) {
    await ready();
    if (!pet.dbId) { push(); return; }
    var r = await sb.from('pet_weights').upsert({ pet_id: pet.dbId, customer_id: uid, kg: kg, measured_on: day }, { onConflict: 'pet_id,measured_on' });
    if (r.error) console.warn('[맨슐랭] 체중 저장 실패', r.error);
  }
  async function unweigh(pet, day) {
    await ready();
    if (!pet.dbId) return;
    var r = await sb.from('pet_weights').delete().eq('pet_id', pet.dbId).eq('measured_on', day);
    if (r.error) console.warn('[맨슐랭] 체중 기록 지우기 실패', r.error);
  }
  async function weights(pet) {
    await ready();
    if (!pet.dbId) return null;
    var r = await sb.from('pet_weights').select('kg,measured_on').eq('pet_id', pet.dbId).order('measured_on', { ascending: true }).limit(60);
    return r.error ? null : r.data.map(function (w) { return { d: w.measured_on, kg: +w.kg }; });
  }

  // ---------- 푸시 알림: 이 폰의 알림 주소 등록 ----------
  // 알림 토큰 등록: 실패하면 기억해 두었다가 다음에 다시 보내요
  async function registerPush(token, platform) {
    try { if (token) localStorage.setItem('mPushTok', JSON.stringify({ t: token, p: platform, ok: false })); } catch (e) {}
    try {
      var j = JSON.parse(localStorage.getItem('mPushTok') || 'null'); if (!j || j.ok) return;
      await ready(); var r = await sb.rpc('register_push', { tok: j.t, plat: j.p });
      if (r.error) { log('push', 'register fail: ' + r.error.message); return; }
      if (r.data === true) { j.ok = true; localStorage.setItem('mPushTok', JSON.stringify(j)); log('push', 'token saved'); }
      else log('push', 'token pending (no customer yet)');
    } catch (e) { console.warn('[맨슐랭] 알림 등록 실패', e); }
  }

  // ---------- 계정 옮기기 (폰 변경·재설치) ----------
  async function transferCreate(customerId) {
    await ready();
    var r = await sb.functions.invoke('account', { body: { action: 'create', customerId: customerId || undefined } });
    if (r.error) { var m = r.error.context && r.error.context.json ? (await r.error.context.json()).error : r.error.message; throw new Error(m || '코드를 만들지 못했어요'); }
    return r.data;
  }
  async function transferRedeem(code) {
    await ready();
    var r = await sb.functions.invoke('account', { body: { action: 'redeem', code: code } });
    if (r.error) { var m = null; try { m = (await r.error.context.json()).error; } catch (e) {} throw new Error(m || '코드를 확인하지 못했어요'); }
    var v = await sb.auth.verifyOtp({ token_hash: r.data.tokenHash, type: 'magiclink' });
    if (v.error) throw v.error;
    uid = v.data.user.id;
    await restore();
  }
  // 아이디·비밀번호 로그인 (심사용 등 따로 만든 계정). 아이디에 @가 없으면 내부 주소로 바꿔요
  async function idLogin(id, pw) {
    await ready();
    var email = id.indexOf('@') >= 0 ? id : id.toLowerCase() + '@review.manchelin.app';
    var r = await sb.auth.signInWithPassword({ email: email, password: pw });
    if (r.error) throw new Error('아이디나 비밀번호가 맞지 않아요');
    uid = r.data.user.id;
    await restore();
  }
  // 서버에 있는 내 정보로 앱 상태를 새로 채워요
  async function restore() {
    var st;
    var r = await Promise.all([
      sb.from('customers').select('name,phone,email,zip,addr,addr2,marketing,consent,invite_code,notify,feedback,created_at').eq('id', uid).maybeSingle(),
      sb.from('pets').select('*').eq('customer_id', uid).order('sort')
    ]);
    var c = r[0].data; if (!c) throw new Error('가입 정보를 찾지 못했어요');
    var pets = (r[1].data || []).map(function (p) {
      return { dbId: p.id, name: p.name, breed: p.breed || '', birth: p.birth || '', kg: +p.kg || 0, sex: p.sex || '',
        neut: p.neutered == null ? '' : p.neutered ? '1' : '0', body: p.body || 'ok', act: p.activity || 'mid',
        worry: p.worries || [], allergy: p.allergies || [], photoPath: p.photo_path || null };
    });
    for (var i = 0; i < pets.length; i++) {
      if (!pets[i].photoPath) continue;
      try {
        var dl = await sb.storage.from('pet-photos').download(pets[i].photoPath);
        if (dl.data) { pets[i].photo = await new Promise(function (ok) { var fr = new FileReader(); fr.onload = function () { ok(fr.result); }; fr.readAsDataURL(dl.data); }); pets[i].photoSynced = pets[i].photo.length; }
      } catch (e) {}
    }
    var d = {
      owner: { name: c.name, phone: c.phone, email: c.email || '', zip: c.zip || '', addr: c.addr || '', addr2: c.addr2 || '' },
      consent: Object.assign({ terms: true }, c.consent || {}, { marketing: !!c.marketing }, (c.consent && c.consent.at) || !c.created_at ? {} : { at: c.created_at }), myCode: c.invite_code, notify: c.notify || {},
      fit: c.feedback || null, pets: pets, cur: 0, celebrated: true, couponClaimed: true, refClaimed: true, source: {}
    };
    window.App.replace(d);
    await refresh();
    st = S(); st.subWasOn = !!st.sub; st.celebrated = st.bags >= 3;
    window.App.save();
  }

  // 명함 쿠폰 번호 확인 (발급된 번호이고 아직 안 썼으면 true)
  async function checkCoupon(code) {
    await ready(); var r = await sb.rpc('check_coupon', { code: code });
    if (r.error) throw r.error; return r.data === true;
  }

  // ---------- 회원 전용 단톡방 (주소·참여코드는 서버가 회원에게만) ----------
  async function memberRoom() {
    await ready();
    var r = await sb.rpc('member_room');
    if (r.error) throw new Error(r.error.message);
    return r.data;
  }
  // ---------- 보호자 후기 ----------
  async function publicReviews(lim) {
    await ready();
    var r = await sb.rpc('public_reviews', { lim: lim || 20 });
    if (r.error) throw new Error(r.error.message);
    return r.data;
  }
  // 후기 사진: 저장소(review-photos, 공개)에 올리고 후기엔 경로만. 예전 방식(data URL)도 그대로 읽어요
  function rvBase() { return cfg.supabaseUrl + '/storage/v1/object/public/review-photos/'; }
  function reviewSrc(p) { return !p ? null : /^(data:|https?:)/.test(p) ? p : rvBase() + p; }
  async function myReview() {
    await ready();
    var r = await sb.from('reviews').select('rating,body,photo,approved,updated_at').eq('customer_id', uid).maybeSingle();
    if (r.error) throw new Error(r.error.message);
    if (r.data) r.data.photo = reviewSrc(r.data.photo);
    return r.data;
  }
  // 고칠 때는 update, 처음이면 insert (upsert는 칼럼 권한 때문에 막혀요)
  async function saveReview(v) {
    await ready();
    var old = await sb.from('reviews').select('photo').eq('customer_id', uid).maybeSingle();
    var oldPath = old.data && old.data.photo && !/^data:/.test(old.data.photo) ? old.data.photo : null;
    var photo = v.photo || null, newPath = null;
    if (photo && /^data:/.test(photo)) {          // 새로 고른 사진 → 저장소에 올려요
      newPath = uid + '/' + Date.now().toString(36) + Math.random().toString(36).slice(2, 8) + '.jpg';
      var up = await sb.storage.from('review-photos').upload(newPath, dataUrlToBlob(photo), { contentType: 'image/jpeg' });
      if (up.error) throw new Error('사진을 올리지 못했어요. 잠시 뒤 다시 해 주세요');
      photo = newPath;
    } else if (photo && photo.indexOf(rvBase()) === 0) photo = photo.slice(rvBase().length);   // 그대로 둔 사진
    var row = { rating: v.rating, body: v.body, photo: photo, pet_name: v.petName || null, pet_breed: v.petBreed || null, pet_kg: v.petKg || null };
    try {
      var r = await sb.from('reviews').update(row).eq('customer_id', uid).select('id');
      if (r.error) throw new Error(r.error.message);
      if (!r.data || !r.data.length) {
        r = await sb.from('reviews').insert(row);
        if (r.error) throw new Error(/row-level|policy/.test(r.error.message) ? '결제한 주문이 있어야 후기를 쓸 수 있어요' : r.error.message);
      }
    } catch (e) {
      if (newPath) try { await sb.storage.from('review-photos').remove([newPath]); } catch (x) {}
      throw e;
    }
    if (oldPath && oldPath !== photo) try { await sb.storage.from('review-photos').remove([oldPath]); } catch (e) {}
  }
  // ---------- 완밥 인증 ----------
  function bowlUrl(path) { return cfg.supabaseUrl + '/storage/v1/object/public/bowls/' + path; }
  async function bowlPost(dataUrl, pet, breed, cap) {
    await ready();
    var path = uid + '/' + Date.now() + '.jpg';
    var up = await sb.storage.from('bowls').upload(path, dataUrlToBlob(dataUrl), { contentType: 'image/jpeg' });
    if (up.error) throw new Error('사진을 올리지 못했어요. 잠시 뒤 다시 해 주세요');
    var r = await sb.rpc('bowl_post', { path: path, pet: pet || '', breed: breed || '', cap: cap || '' });
    if (r.error) { try { await sb.storage.from('bowls').remove([path]); } catch (e) {} throw new Error(r.error.message); }
    return r.data;
  }
  async function bowlFeed(before) {
    await ready();
    var r = await sb.rpc('bowl_feed', { before: before || null, lim: 20 });
    if (r.error) throw new Error(r.error.message);
    return r.data || [];
  }
  async function bowlMe() { await ready(); var r = await sb.rpc('bowl_me'); if (r.error) throw new Error(r.error.message); return r.data; }
  async function bowlCheer(id) { await ready(); var r = await sb.rpc('bowl_cheer', { pid: id }); if (r.error) throw new Error(r.error.message); return r.data; }
  async function bowlReport(id, why) { await ready(); var r = await sb.rpc('bowl_report', { pid: id, why: why || '' }); if (r.error) throw new Error(r.error.message); }
  async function bowlBlock(id) { await ready(); var r = await sb.rpc('bowl_block', { pid: id }); if (r.error) throw new Error(r.error.message); }
  async function bowlUnblockAll() { await ready(); var r = await sb.rpc('bowl_unblock_all'); if (r.error) throw new Error(r.error.message); }
  async function bowlDelete(id, path) {
    await ready();
    var r = await sb.from('bowl_posts').delete().eq('id', id);
    if (r.error) throw new Error(r.error.message);
    if (path) try { await sb.storage.from('bowls').remove([path]); } catch (e) {}
  }
  // ---------- 진단 기록 ----------
  var logN = 0;
  async function log(kind, msg) {
    if (++logN > 30) return;   // 한 번 열 때 최대 30개 (같은 오류 반복으로 쌓이지 않게)
    try { await ready(); await sb.from('client_logs').insert({ kind: String(kind).slice(0, 40), msg: String(msg == null ? '' : msg).slice(0, 1000), ua: navigator.userAgent.slice(0, 200) }); } catch (e) {}
  }
  window.addEventListener('error', function (e) { log('js-error', (e.message || '') + ' @' + (e.filename || '').split('/').pop() + ':' + e.lineno + ':' + (e.colno || 0) + ' b=' + (window.MANCHELIN_BUILD || '?')); });
  window.addEventListener('unhandledrejection', function (e) { log('js-reject', (e.reason && (e.reason.message || String(e.reason))) + ' b=' + (window.MANCHELIN_BUILD || '?')); });

  // ---------- 회원 탈퇴 ----------
  async function deleteAccount() {
    await ready();
    try {
      var ls = await sb.storage.from('pet-photos').list(uid);
      if (ls.data && ls.data.length) await sb.storage.from('pet-photos').remove(ls.data.map(function (f) { return uid + '/' + f.name; }));
    } catch (e) {}
    try {
      var lb = await sb.storage.from('bowls').list(uid, { limit: 1000 });
      if (lb.data && lb.data.length) await sb.storage.from('bowls').remove(lb.data.map(function (f) { return uid + '/' + f.name; }));
    } catch (e) {}
    try {
      var lr = await sb.storage.from('review-photos').list(uid, { limit: 1000 });
      if (lr.data && lr.data.length) await sb.storage.from('review-photos').remove(lr.data.map(function (f) { return uid + '/' + f.name; }));
    } catch (e) {}
    try {
      var lq = await sb.storage.from('inquiry-photos').list(uid, { limit: 1000 });
      if (lq.data && lq.data.length) await sb.storage.from('inquiry-photos').remove(lq.data.map(function (f) { return uid + '/' + f.name; }));
    } catch (e) {}
    var r = await sb.rpc('delete_my_account');
    if (r.error) throw r.error;
    await sb.auth.signOut();
    try { localStorage.removeItem('manchelin.auth'); } catch (e) {}
  }

  window.MDB = { inqUrls: inqUrls, bowlUrl: bowlUrl, bowlPost: bowlPost, bowlFeed: bowlFeed, bowlMe: bowlMe, bowlCheer: bowlCheer, bowlReport: bowlReport, bowlBlock: bowlBlock, bowlUnblockAll: bowlUnblockAll, bowlDelete: bowlDelete, idLogin: idLogin, memberRoom: memberRoom, publicReviews: publicReviews, myReview: myReview, saveReview: saveReview, transferCreate: transferCreate, transferRedeem: transferRedeem, checkCoupon: checkCoupon, log: log, registerPush: registerPush, cancelOrder: cancelOrder, receipt: receipt, changeAddr: changeAddr, ask: ask, weigh: weigh, unweigh: unweigh, weights: weights, deleteAccount: deleteAccount, payOther: payOther, confirmPay: confirmPay, abandon: abandon, push: push, order: order, reason: reason, friends: friends, refresh: refresh, quote: quote, pay: pay,
    registerCard: registerCard, finishCard: finishCard, me: function () { return uid; }, live: !!cfg.tossClientKey };
  // 앱이 열릴 때: 밀린 저장을 보내고 초대 현황을 불러와요
  window.addEventListener('load', function () { var st = S(); if (st && st.owner) { push(); friends(); refresh(); registerPush(); } });
  document.addEventListener('visibilitychange', function () { var st = S(); if (document.visibilityState === 'visible' && st && st.owner) refresh(); });
})();
