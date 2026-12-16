"""prototype/src.html -> prototype/index.html (단일 파일) + docs/index.html (설치형 웹앱)"""
import base64, pathlib
root = pathlib.Path(__file__).resolve().parent.parent
src = (root / 'prototype/src.html').read_text()
def b64(name):
    return 'data:image/webp;base64,' + base64.b64encode((root / 'prototype/assets' / name).read_bytes()).decode()
html = src.replace('{{LOGO}}', b64('logo.webp')).replace('{{DOG}}', b64('dog.webp'))
(root / 'prototype/index.html').write_text(html)
head = '''<!doctype html>
<html lang="ko">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover">
<meta name="theme-color" content="#F6F3EE">
<meta name="apple-mobile-web-app-capable" content="yes">
<meta name="mobile-web-app-capable" content="yes">
<meta name="apple-mobile-web-app-title" content="맨슐랭">
<meta name="apple-mobile-web-app-status-bar-style" content="default">
<link rel="manifest" href="manifest.webmanifest">
<link rel="apple-touch-icon" href="icon-180.png">
<link rel="icon" href="icon-192.png">
<style>:root{padding-top:env(safe-area-inset-top,0px);padding-bottom:env(safe-area-inset-bottom,0px)}body{margin:0;font-size:14px}img{max-width:100%}</style>
'''
import datetime as _dt
_stamp = (_dt.datetime.now(_dt.timezone.utc) + _dt.timedelta(hours=9)).strftime('%m%d.%H%M')
tail = '''
<script>window.MANCHELIN_BUILD="'''+_stamp+'''"</script>
<script src="config.js"></script>
<script src="db.js"></script>
<script src="install.js"></script>
<script>
/* 새 버전이 나오면 자동으로 새로고침 (가입·결제 중이면 다음에 앱을 펼칠 때) */
if('serviceWorker' in navigator){
  var hadSW=!!navigator.serviceWorker.controller, pending=false;
  function busy(){return document.querySelector('.onb:not([hidden])')||!document.getElementById('scrim').hidden}
  function maybeReload(){if(pending&&!busy())location.reload()}
  navigator.serviceWorker.addEventListener('controllerchange',function(){if(!hadSW){hadSW=true;return}pending=true;maybeReload()});
  navigator.serviceWorker.register('sw.js',{updateViaCache:'none'}).then(function(reg){
    document.addEventListener('visibilitychange',function(){if(document.visibilityState==='visible'){reg.update().catch(function(){});maybeReload()}});
  }).catch(function(){});
}
</script>
</body>
</html>
'''
first, rest = html.split('\n', 1)
(root / 'docs/index.html').write_text(head + first + '\n</head>\n<body>\n' + rest + tail)
print('built')
