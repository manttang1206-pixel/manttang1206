/* 맨슐랭 서비스 워커
   - 우리 사이트 파일만 다뤄요 (서버·결제·글꼴 요청은 건드리지 않아요)
   - 항상 서버에 최신본이 있는지 먼저 확인하고, 인터넷이 안 되거나 2.5초 넘게 느리면 저장본을 보여줘요 */
const C='manchelin-v302';
// 큰 아이콘(512px 두 개, 약 410KB)은 미리 받지 않아요: 홈 화면에 추가할 때 브라우저가 알아서 받고, 앱을 고칠 때마다 다시 받느라 데이터를 쓰지 않게
const FILES=['./','index.html','manifest.webmanifest','icon-192.png','icon-180.png','install.js','config.js','db.js','pretendard.css'];
self.addEventListener('install',e=>{e.waitUntil(caches.open(C).then(c=>c.addAll(FILES.map(u=>new Request(u,{cache:'reload'})))));self.skipWaiting()});
self.addEventListener('activate',e=>{e.waitUntil(caches.keys().then(k=>Promise.all(k.filter(x=>x!==C).map(x=>caches.delete(x)))).then(()=>self.clients.claim()))});
self.addEventListener('fetch',e=>{
  const req=e.request, url=new URL(req.url);
  if(req.method!=='GET'||url.origin!==self.location.origin)return;
  // 최신본을 먼저 받되, 신호가 약해서 2.5초 안에 안 오면 저장본을 먼저 보여줘요 (최신본은 뒤에서 받아 저장 → 다음에 열 때 반영)
  e.respondWith(new Promise(res=>{let done=false;const give=r=>{if(!done&&r){done=true;res(r)}};
    const net=fetch(req,{cache:'no-cache'}).then(r=>{if(r.ok){const cp=r.clone();caches.open(C).then(c=>c.put(req,cp))}return r});
    // 서버가 잠깐 고장(5xx)이면 오류 화면 대신 저장본을 보여줘요
    e.waitUntil(net.catch(()=>{}));
    const t=setTimeout(()=>caches.match(req).then(give),2500);
    net.then(r=>{clearTimeout(t);if(r.status>=500)caches.match(req).then(m=>give(m||r));else give(r)}).catch(()=>{clearTimeout(t);caches.match(req).then(m=>m||caches.match('index.html')).then(m=>give(m||Response.error()))});
  }));
});
