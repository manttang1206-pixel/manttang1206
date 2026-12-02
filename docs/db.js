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
    await ready();
    var o = st.owner, P = st.pet;
    var c = {
      id: uid, name: o.name, phone: o.phone, email: o.email || null, zip: o.zip || null, addr: o.addr || null, addr2: o.addr2 || null,
      marketing: !!(st.consent && st.consent.marketing), consent: st.consent || {},
      source_coupon: st.source && st.source.coupon || null, source_ref: st.source && st.source.ref || null,
      invite_code: st.myCode, stamps: st.bags, tickets: st.tickets, credit: st.credit,
      first_order_at: st.first || null, last_order_at: st.orders && st.orders[0] ? st.orders[0].at : null
    };
    var r = await sb.from('customers').upsert(c);
    if (r.error) throw r.error;
    if (st.source && st.source.ref && !st.refClaimed) {
      await sb.rpc('claim_referral', { code: st.source.ref });
      st.refClaimed = true;
    }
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
      if (Q.photo && Q.photoSynced !== Q.photo.length) {
        var path = uid + '/' + Q.dbId + '.jpg';
        var up = await sb.storage.from('pet-photos').upload(path, dataUrlToBlob(Q.photo), { upsert: true, contentType: 'image/jpeg' });
        if (up.error) throw up.error;
        await sb.from('pets').update({ photo_path: path }).eq('id', Q.dbId);
        Q.photoSynced = Q.photo.length;
      }
    }
    if (st.sub) {
      await sb.from('subscriptions').upsert({ customer_id: uid, weeks: st.sub.weeks, qty: st.sub.qty,
        next_at: new Date(st.sub.next).toISOString().slice(0, 10), active: true });
    } else if (st.subWasOn) {
      await sb.from('subscriptions').update({ active: false }).eq('customer_id', uid);
    }
    st.subWasOn = !!st.sub;
    window.App.save();
  }

  // 여러 번 불려도 한 번에 하나씩, 끝나고 한 번 더
  function push() {
    if (busy) { again = true; return; }
    busy = true;
    pushProfile().catch(function (e) { console.warn('[맨슐랭] 저장 실패, 다음에 다시 시도해요', e); })
      .then(function () { busy = false; if (again) { again = false; push(); } });
  }

  async function order(o) {
    try {
      await ready();
      var st = S();
      await sb.from('orders').insert({
        customer_id: uid, qty: o.qty, unit_price: o.unit, shipping: o.ship, amount: o.pay,
        discounts: o.discounts || {}, is_subscription: !!o.sub, status: 'paid',
        addr_snapshot: st.owner ? { name: st.owner.name, phone: st.owner.phone, zip: st.owner.zip, addr: st.owner.addr, addr2: st.owner.addr2 } : null
      });
    } catch (e) { console.warn('[맨슐랭] 주문 저장 실패', e); }
    push();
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
        return { n: f.name_masked, s: f.stamps >= 3 ? '회원 달성' : f.stamps > 0 ? f.stamps + '봉 주문' : '가입함 · 주문 전', o: Math.min(3, f.stamps), got: f.reward };
      });
      window.App.render();
    } catch (e) {}
  }

  window.MDB = { push: push, order: order, reason: reason, friends: friends };
  // 앱이 열릴 때: 밀린 저장을 보내고 초대 현황을 불러와요
  window.addEventListener('load', function () { var st = S(); if (st && st.owner) { push(); friends(); } });
})();
