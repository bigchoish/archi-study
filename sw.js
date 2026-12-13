self.addEventListener('install',()=>self.skipWaiting());
self.addEventListener('activate',e=>e.waitUntil(self.clients.claim()));
// 장소 도착·출발 확인 알림: 안드로이드(크롬·삼성인터넷)는 알림 안 버튼, 아이폰은 알림을 눌러 앱에서 확인
function geoActions(url){const m=/[?&]geo=(in|out)\b/.exec(url||'');if(!m)return undefined;
  return m[1]==='in'?[{action:'yes',title:'입실 기록'},{action:'no',title:'아니요'}]:[{action:'yes',title:'퇴실 기록'},{action:'away',title:'잠깐 외출'}]}
self.addEventListener('push',e=>{
  let d={};try{d=e.data?e.data.json():{}}catch(x){d={title:'알림',body:e.data?e.data.text():''}}
  const actions=geoActions(d.url),o={body:d.body||'',icon:'icons/icon-192.png',badge:'icons/icon-192.png',tag:d.tag||undefined,renotify:!!d.tag,data:{url:d.url||'./'}};
  if(actions){o.actions=actions;o.requireInteraction=true}
  e.waitUntil(self.registration.showNotification(d.title||'알림',o));
});
self.addEventListener('notificationclick',e=>{
  e.notification.close();
  if(e.action==='no'||e.action==='away')return; // 기록 안 함
  let raw=(e.notification.data&&e.notification.data.url)||'./';
  if(e.action==='yes')raw+=(raw.includes('?')?'&':'?')+'ok=1';
  const url=new URL(raw,self.registration.scope).href;
  e.waitUntil(self.clients.matchAll({type:'window',includeUncontrolled:true}).then(ws=>{
    for(const w of ws){if(w.url.startsWith(self.registration.scope)){return w.focus().then(c=>c.navigate?c.navigate(url):c)}}
    return self.clients.openWindow(url);
  }));
});
