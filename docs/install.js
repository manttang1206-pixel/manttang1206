/* 맨슐랭 설치 도우미
   - 이미 홈 화면 앱이나 스토어 앱(맨슐랭 앱) 안에서 열렸으면 아무것도 안 띄움
   - 안드로이드 크롬: "앱 설치하기" 버튼 → 시스템 설치 창
   - 아이폰 사파리: 공유 버튼 위치를 가리키는 화살표 + 3단계 그림 안내
   - 카카오톡·네이버·인스타 등 앱 안 브라우저: 사파리/크롬으로 열기 버튼 */
(function () {
  var ua = navigator.userAgent || '';
  var standalone = window.matchMedia('(display-mode: standalone)').matches || window.navigator.standalone === true;
  // 스토어 앱(맨슐랭 앱) 안에서 열렸으면 설치 안내를 띄우지 않아요
  var nativeApp = /ManchelinApp/.test(ua) || !!(window.Capacitor && window.Capacitor.isNativePlatform && window.Capacitor.isNativePlatform());
  if (standalone || nativeApp) return;

  var isIOS = /iPhone|iPad|iPod/.test(ua) || (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1);
  var isAndroid = /Android/.test(ua);
  var inApp = /KAKAOTALK|NAVER|Instagram|FBAN|FBAV|Line\/|DaumApps|everytimeApp|SamsungBrowser\/[0-9.]+ .*CrossApp/i.test(ua);
  var isKakao = /KAKAOTALK/i.test(ua);
  var deferred = null;
  var url = location.href.split('#')[0];

  var css = '' +
    '.mi-scrim{position:fixed;inset:0;background:rgba(20,16,10,.55);z-index:50;display:flex;align-items:flex-end;justify-content:center}' +
    '.mi-sheet{width:100%;max-width:460px;background:var(--surface,#FFFCF5);color:var(--ink,#33261C);border-radius:26px 26px 0 0;' +
      'padding:22px max(22px,env(safe-area-inset-left,0px)) calc(22px + env(safe-area-inset-bottom,0px)) max(22px,env(safe-area-inset-right,0px));' +
      'display:flex;flex-direction:column;gap:18px;font-family:"Pretendard Variable",Pretendard,-apple-system,system-ui,sans-serif;animation:miUp .3s ease}' +
    '@keyframes miUp{from{transform:translateY(40px);opacity:.3}to{transform:none;opacity:1}}' +
    '.mi-head{display:flex;align-items:center;gap:14px}' +
    '.mi-head img{width:64px;height:64px;border-radius:16px;box-shadow:0 4px 14px rgba(0,0,0,.15)}' +
    '.mi-head b{display:block;font-family:"Noto Serif KR",serif;font-size:21px;line-height:1.35}' +
    '.mi-head span{font-size:14px;color:var(--muted,#7A6B5C)}' +
    '.mi-big{width:100%;border:0;border-radius:16px;padding:19px;background:var(--btn,#455C42);color:var(--btn-ink,#FBF4E4);font:600 18px "Pretendard Variable",Pretendard,-apple-system,sans-serif;cursor:pointer}' +
    '.mi-later{background:none;border:0;color:var(--muted,#7A6B5C);font-size:15px;padding:6px;cursor:pointer}' +
    '.mi-steps{list-style:none;margin:0;padding:0;display:flex;flex-direction:column;gap:12px}' +
    '.mi-steps li{display:grid;grid-template-columns:36px 1fr;gap:12px;align-items:center;background:var(--raise,#EFE7D7);border-radius:14px;padding:14px;font-size:17px;line-height:1.45}' +
    '.mi-steps li i{font-style:normal;width:36px;height:36px;border-radius:50%;background:var(--btn,#455C42);color:var(--btn-ink,#FBF4E4);display:grid;place-items:center;font-weight:700;font-size:17px}' +
    '.mi-steps li b{font-weight:700}' +
    '.mi-ico{display:inline-grid;place-items:center;vertical-align:middle;width:30px;height:30px;border-radius:8px;background:var(--surface,#FFF);border:1px solid var(--line,#E5DAC7);margin:0 2px}' +
    '.mi-arrow{position:fixed;left:50%;bottom:calc(8px + env(safe-area-inset-bottom,0px));transform:translateX(-50%);z-index:51;display:flex;flex-direction:column;align-items:center;gap:4px;pointer-events:none;' +
      'font:700 15px "Pretendard Variable",Pretendard,-apple-system,sans-serif;color:var(--btn,#455C42);animation:miBob 1.2s ease-in-out infinite}' +
    '.mi-arrow span{background:#FFE14D;color:#33261C;border-radius:999px;padding:6px 14px;box-shadow:0 4px 12px rgba(0,0,0,.2)}' +
    '.mi-sheet.arrowed{padding-bottom:calc(96px + env(safe-area-inset-bottom,0px))}' +
    '@keyframes miBob{50%{transform:translate(-50%,8px)}}' +
    '.mi-pill{position:fixed;left:max(16px,env(safe-area-inset-left,0px));top:calc(14px + env(safe-area-inset-top,0px));z-index:12;border:0;border-radius:999px;padding:9px 14px;' +
      'background:var(--btn,#455C42);color:var(--btn-ink,#FBF4E4);font:700 13px "Pretendard Variable",Pretendard,-apple-system,sans-serif;box-shadow:0 6px 18px -6px rgba(0,0,0,.4);cursor:pointer}' +
    '.mi-done{font-size:16px;text-align:center;line-height:1.6}' +
    '.mi-url{font-size:13px;color:var(--muted,#7A6B5C);word-break:break-all;background:var(--raise,#EFE7D7);border-radius:10px;padding:10px 12px}' +
    '@media (prefers-reduced-motion: reduce){.mi-sheet,.mi-arrow{animation:none}}';
  var st = document.createElement('style'); st.textContent = css; document.head.appendChild(st);

  var shareSvg = '<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="#1C6EF2" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M12 3v12M7 8l5-5 5 5"/><path d="M5 12v8h14v-8"/></svg>';
  var moreSvg = '<svg width="18" height="18" viewBox="0 0 24 24" fill="#1C6EF2"><circle cx="5" cy="12" r="2"/><circle cx="12" cy="12" r="2"/><circle cx="19" cy="12" r="2"/></svg>';
  var plusSvg = '<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="#333" stroke-width="2"><rect x="4" y="4" width="16" height="16" rx="3"/><path d="M12 8v8M8 12h8"/></svg>';
  var head = '<div class="mi-head"><img src="icon-192.png" alt=""><div><b>맨슐랭 앱 설치</b><span>홈 화면에서 카톡처럼 바로 열려요</span></div></div>';

  var scrim, arrow, pill;
  function close() {
    if (scrim) scrim.remove(); if (arrow) arrow.remove(); scrim = arrow = null;
    showPill();
  }
  function open(html, withArrow) {
    close(); if (pill) { pill.remove(); pill = null; }
    scrim = document.createElement('div'); scrim.className = 'mi-scrim';
    scrim.innerHTML = '<div class="mi-sheet" role="dialog" aria-modal="true" aria-label="맨슐랭 앱 설치">' + html + '</div>';
    scrim.addEventListener('click', function (e) { if (e.target === scrim) close(); });
    document.body.appendChild(scrim);
    var later = scrim.querySelector('[data-later]'); if (later) later.onclick = close;
    if (withArrow) {
      arrow = document.createElement('div'); arrow.className = 'mi-arrow';
      arrow.innerHTML = '<span>이 아래 버튼을 눌러요</span><svg width="38" height="38" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.8" stroke-linecap="round"><path d="M12 4v15M6 13l6 6 6-6"/></svg>';
      document.body.appendChild(arrow);
      scrim.querySelector('.mi-sheet').classList.add('arrowed');
    }
    return scrim;
  }
  function showPill() {
    if (pill) return;
    pill = document.createElement('button'); pill.className = 'mi-pill'; pill.textContent = '앱 설치';
    pill.onclick = start; document.body.appendChild(pill);
  }

  function inAppSheet() {
    var s = open(head +
      '<div class="mi-done">' + (isKakao ? '카카오톡' : '이 앱') + ' 안에서는 설치가 안 돼요.<br>아래 버튼을 누르면 <b>' + (isIOS ? '사파리' : '크롬') + '</b>로 열려요.</div>' +
      '<button class="mi-big" data-ext>' + (isIOS ? '사파리로 열기' : '크롬으로 열기') + '</button>' +
      '<div class="mi-url" data-url>' + url + '</div>' +
      '<button class="mi-later" data-copy>주소 복사하기</button>');
    s.querySelector('[data-ext]').onclick = function () {
      if (isKakao) { location.href = 'kakaotalk://web/openExternal?url=' + encodeURIComponent(url); return; }
      if (isAndroid) { location.href = 'intent://' + url.replace(/^https?:\/\//, '') + '#Intent;scheme=https;package=com.android.chrome;end'; return; }
      location.href = 'x-safari-' + url;
    };
    s.querySelector('[data-copy]').onclick = function () {
      var b = this;
      try { navigator.clipboard.writeText(url).then(function () { b.textContent = '복사했어요. 사파리/크롬 주소창에 붙여넣어 주세요'; }); } catch (e) {}
    };
  }
  function iosSheet() {
    open(head +
      '<ol class="mi-steps">' +
        '<li><i>1</i><span>화면 <b>맨 아래</b>의 <span class="mi-ico">' + shareSvg + '</span> 버튼을 눌러요<br><small style="color:var(--muted,#7A6B5C)">안 보이면 <span class="mi-ico">' + moreSvg + '</span> 를 누른 뒤 <b>공유</b></small></span></li>' +
        '<li><i>2</i><span>목록을 위로 올려서<br><span class="mi-ico">' + plusSvg + '</span> <b>홈 화면에 추가</b>를 눌러요</span></li>' +
        '<li><i>3</i><span>오른쪽 위 <b>추가</b>를 누르면 끝!</span></li>' +
      '</ol>' +
      '<button class="mi-later" data-later>나중에 할게요</button>', true);
  }
  function androidSheet() {
    var s = open(head +
      '<div class="mi-done">버튼을 누르고 <b>설치</b>만 누르면<br>홈 화면에 맨슐랭이 생겨요</div>' +
      '<button class="mi-big" data-install>앱 설치하기</button>' +
      '<button class="mi-later" data-later>나중에 할게요</button>');
    s.querySelector('[data-install]').onclick = function () {
      if (deferred) {
        deferred.prompt();
        deferred.userChoice.then(function (c) { if (c && c.outcome === 'accepted') done(); deferred = null; });
      } else {
        open(head + '<ol class="mi-steps"><li><i>1</i><span>오른쪽 위 <b>⋮</b> 를 눌러요</span></li><li><i>2</i><span><b>앱 설치</b> 또는 <b>홈 화면에 추가</b>를 눌러요</span></li></ol>' +
          '<button class="mi-later" data-later>닫기</button>');
      }
    };
  }
  function done() {
    open(head + '<div class="mi-done">설치됐어요!<br>이제 <b>홈 화면의 맨슐랭</b>을 눌러서 들어오세요.</div><button class="mi-big" data-later>확인</button>');
  }
  function start() {
    if (inApp) return inAppSheet();
    if (isIOS) return iosSheet();
    return androidSheet();
  }

  window.addEventListener('beforeinstallprompt', function (e) { e.preventDefault(); deferred = e; });
  window.addEventListener('appinstalled', done);
  window.manchelinInstall = start;
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', function () { setTimeout(start, 600); });
  else setTimeout(start, 600);
})();
