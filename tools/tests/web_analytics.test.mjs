import test from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import fs from 'node:fs';
const script = fs.readFileSync(new URL('../../web/analytics.js', import.meta.url),'utf8');
function harness({href='https://play.waddlewars.io/',saved={'ww.analytics.consent.v1':'off'},referrer='',config={},fetcher}={}) {
  const storage=new Map(Object.entries(saved)), sent=[], listeners={}, documentListeners={}, timers=[];
  let id=0;
  const window={location:{href},navigator:{},WADDLE_ANALYTICS_CONFIG:config,performance:{now:()=>250},
    crypto:{randomUUID:()=>`00000000-0000-4000-8000-${String(++id).padStart(12,'0')}`},
    localStorage:{getItem:k=>storage.get(k)||null,setItem:(k,v)=>storage.set(k,v),removeItem:k=>storage.delete(k)},
    document:{referrer,addEventListener:(k,v)=>documentListeners[k]=v},
    addEventListener:(k,v)=>listeners[k]=v,setTimeout:fn=>timers.push(fn),
    fetch:(url,opts)=>{sent.push({url,payload:JSON.parse(opts.body)});return fetcher?fetcher():Promise.resolve({ok:true,status:204});}};
  vm.runInNewContext(script,{window,URL,console});
  return {api:window.WaddleAnalytics,storage,sent,listeners,documentListeners,timers};
}
const drain=()=>new Promise(resolve=>setImmediate(resolve));
test('explicit Off sends nothing and creates no persistent identifier',async()=>{
  const h=harness();h.api.track('app_open');h.listeners.error();await drain();
  assert.equal(h.sent.length,0);assert.equal(h.storage.size,1);assert.equal(h.api.getContext().consent,'off');
});
test('anonymous opt-in emits load and menu with shared session and no installation ID',async()=>{
  const h=harness();h.api.setBuild('release-123');h.api.setConsent('anonymous');h.api.track('menu_ready');await drain();
  assert.deepEqual(h.sent.map(x=>x.payload.event),['load_start','session_start','app_open','menu_ready']);
  assert.equal(h.sent[0].payload.session_id,h.sent[1].payload.session_id);
  assert.equal(h.sent[3].payload.duration_ms,0);assert.equal(h.sent[0].payload.build,'release-123');
  assert.ok(h.sent.every(x=>!('install_id' in x.payload)));assert.ok(!h.storage.has('ww.analytics.install.v1'));
});
test('retention install ID persists only after opt-in; withdrawal deletes it',async()=>{
  const h=harness();h.api.setConsent('retention');await drain();
  const installation=h.api.getContext().install_id;assert.ok(installation);
  assert.equal(h.storage.get('ww.analytics.install.v1'),installation);
  h.api.setConsent('off');h.api.track('app_open');await drain();
  assert.ok(!h.storage.has('ww.analytics.install.v1'));assert.equal(h.sent.length,3);
});
test('QA, local, release checks and automation excluded despite prior consent',()=>{
  for(const href of ['http://localhost:8080/','https://play.waddlewars.io/?qa=0','https://play.waddlewars.io/?release_check=abc','https://play.waddlewars.io/?capture=1']){
    const h=harness({href,saved:{'ww.analytics.consent.v1':'retention'}});
    assert.equal(h.api.isQA(),true);assert.equal(h.sent.length,0);assert.ok(!h.storage.has('ww.analytics.install.v1'));
  }
});
test('only fixed attribution values and registered campaigns survive',async()=>{
  const h=harness({href:'https://play.waddlewars.io/?utm_source=reddit&utm_medium=social&utm_campaign=launch&utm_content=private@example.com',config:{campaigns:['launch']}});
  h.api.setConsent('anonymous');await drain();const p=h.sent[0].payload;
  assert.equal(p.source,'reddit');assert.equal(p.medium,'social');assert.equal(p.campaign,'launch');
  assert.ok(!JSON.stringify(p).includes('private'));
  const bad=harness({href:'https://play.waddlewars.io/?utm_source=private@example.com&utm_campaign=private',referrer:'https://google.com/search?q=private'});
  bad.api.setConsent('anonymous');await drain();assert.equal(bad.sent[0].payload.source,'other');assert.ok(!('campaign' in bad.sent[0].payload));
});
test('referrer reduced to known source without path/query',async()=>{
  const h=harness({referrer:'https://www.google.com/search?q=secret'});h.api.setConsent('anonymous');await drain();
  assert.equal(h.sent[0].payload.source,'google');assert.ok(!JSON.stringify(h.sent).includes('secret'));
});
test('transient retries retain event ID, stop after bounded attempts',async()=>{
  const h=harness({fetcher:()=>Promise.reject(new Error('offline'))});h.api.setConsent('anonymous');await drain();
  h.timers.shift()();await drain();h.timers.shift()();await drain();
  assert.equal(h.sent.length,4);assert.equal(new Set(h.sent.slice(0,3).map(x=>x.payload.event_id)).size,1);h.api.setConsent('off');
});
test('withdrawal clears pending retry and future events',async()=>{
  const h=harness({fetcher:()=>Promise.reject(new Error('offline'))});h.api.setConsent('retention');await drain();
  h.api.setConsent('off');h.timers.shift()();await drain();assert.equal(h.sent.length,1);
});
test('CTA binding emits fixed destination and only sanitized campaign forwarding',async()=>{
  const h=harness({href:'https://waddlewars.io/?utm_source=reddit&utm_medium=social&utm_campaign=launch',config:{campaigns:['launch']}});h.api.setConsent('anonymous');
  const link={href:'https://play.waddlewars.io/',getAttribute:k=>({'data-analytics-destination':'play_browser','data-analytics-placement':'hero'}[k])};
  h.documentListeners.click({target:{closest:()=>link}});await drain();
  assert.equal(h.sent[3].payload.event,'cta_click');assert.equal(h.sent[3].payload.destination,'play_browser');
  assert.equal(new URL(link.href).searchParams.get('utm_campaign'),'launch');
});
test('untrusted properties cannot replace identity or inject URL/error text',async()=>{
  const h=harness();h.api.setConsent('anonymous');h.api.track('app_open',{event:'purchase_verified',install_id:'secret',url:'secret',message:'secret'});await drain();
  const p=h.sent[3].payload;assert.equal(p.event,'app_open');assert.ok(!JSON.stringify(p).includes('secret'));
});
test('actual Godot export preset embeds canonical bridge before WASM starts',()=>{
  const preset=fs.readFileSync(new URL('../../export_presets.cfg',import.meta.url),'utf8');
  const raw=preset.match(/html\/head_include="((?:\\.|[^"\\])*)"/s)[1];
  const decoded=JSON.parse('"'+raw.replaceAll('\n','\\n')+'"');
  const embedded=decoded.split('<!-- WADDLE_ANALYTICS_START -->\n<script>\n')[1].split('\n</script>\n<!-- WADDLE_ANALYTICS_END -->')[0];
  assert.equal(embedded,script);
  assert.equal(decoded.split('WADDLE_ANALYTICS_START').length,2);
});
test('web owns exactly one app/session start; pagehide closes once',async()=>{
  const h=harness();h.api.setConsent('anonymous');h.api.setConsent('anonymous');h.api.track('menu_ready');await drain();
  assert.equal(h.sent.filter(x=>x.payload.event==='session_start').length,1);
  assert.equal(h.sent.filter(x=>x.payload.event==='app_open').length,1);
  const first=h.api.getContext().session_id;
  h.listeners.pagehide();h.listeners.pagehide();await drain();
  assert.equal(h.sent.filter(x=>x.payload.event==='session_end').length,1);
  h.listeners.pageshow();await drain();assert.notEqual(h.api.getContext().session_id,first);
  assert.equal(h.sent.filter(x=>x.payload.event==='app_open').length,2);
  assert.equal(h.sent.filter(x=>x.payload.event==='menu_ready').length,1);
});
test('homepage emits no game app/session/load counters',async()=>{
  const h=harness({config:{surface:'homepage'}});h.api.setConsent('anonymous');h.listeners.pagehide();h.listeners.error();await drain();
  assert.equal(h.sent.length,0);
});
test('browser payloads satisfy actual backend schema',async()=>{
  const {validateEvent}=await import('../../web-host/src/analytics.js');
  const h=harness({href:'https://play.waddlewars.io/?utm_source=reddit&utm_medium=social&utm_campaign=launch',config:{campaigns:['launch']}});
  h.api.setConsent('retention');h.api.track('menu_ready');h.listeners.error();h.listeners.pagehide();await drain();
  for(const {payload} of h.sent) assert.ok(validateEvent(payload,{ANALYTICS_CAMPAIGNS:'launch'}),JSON.stringify(payload));
});
test('new visitor receives only ephemeral basic analytics by default',async()=>{
  const h=harness({saved:{}});await drain();
  assert.equal(h.api.getContext().consent,'anonymous');
  assert.deepEqual(h.sent.map(x=>x.payload.event),['load_start','session_start','app_open']);
  assert.ok(h.sent.every(x=>!('install_id' in x.payload)));
  assert.ok(!h.storage.has('ww.analytics.install.v1'));
});
test('BFCache preserves session and in-progress run pairing',async()=>{
  const h=harness();h.api.setConsent('anonymous');const id=h.api.getContext().session_id;
  h.api.track('run_start',{run_id:'11111111-1111-4111-8111-111111111111',mode:'runner'});
  h.listeners.pagehide({persisted:true});h.listeners.pageshow({persisted:true});
  h.api.track('run_end',{run_id:'11111111-1111-4111-8111-111111111111',mode:'runner',duration_ms:30,reason:'death'});await drain();
  assert.equal(h.api.getContext().session_id,id);assert.equal(h.sent.filter(x=>x.payload.event==='session_end').length,0);
  assert.equal(h.sent.find(x=>x.payload.event==='run_start').payload.session_id,h.sent.find(x=>x.payload.event==='run_end').payload.session_id);
});
test('handled loader failure emits once without private error text',async()=>{
  const h=harness();h.api.setConsent('anonymous');h.api.loaderFailure();h.api.loaderFailure();h.listeners.error();await drain();
  assert.equal(h.sent.filter(x=>x.payload.event==='client_error'&&x.payload.code==='loader').length,1);
  assert.equal(h.sent.filter(x=>x.payload.event==='client_error'&&x.payload.code==='runtime').length,1);
  const preset=fs.readFileSync(new URL('../../export_presets.cfg',import.meta.url),'utf8');
  assert.ok(preset.includes("if (notice.style.display === 'block') {\n        if (window.WaddleAnalytics) window.WaddleAnalytics.loaderFailure();"));
});
test('pre-menu exceptions and rejected promises are runtime, not inferred loader failures',async()=>{
  const h=harness();h.api.setConsent('anonymous');h.listeners.error();h.listeners.unhandledrejection();await drain();
  const errors=h.sent.filter(x=>x.payload.event==='client_error');
  assert.deepEqual(errors.map(x=>x.payload.code),['runtime','runtime']);
  assert.ok(errors.every(x=>!('message' in x.payload)&&!('url' in x.payload)));
});
test('homepage has actual App Store and CTA bindings, no old duplicate sender',()=>{
  const home=fs.readFileSync(new URL('../../web/oauth-home.html',import.meta.url),'utf8');
  assert.ok(home.includes('id6818416048'));assert.ok(!home.includes('App Store coming soon'));
  assert.ok(home.includes('data-analytics-destination="app_store"'));
  assert.ok(home.includes('id="analytics-choice"'));
  assert.ok(home.includes('src="/analytics.js"'));
  assert.ok(!home.includes("sendBeacon('/api/analytics'"));assert.ok(!home.includes('data-cta='));
});
test('cross-tab Off stops tracking and notifies game once after reset, without recursion',async()=>{
  const h=harness();h.api.setConsent('retention');await drain();const previous=h.api.getContext().session_id;const changes=[];
  h.api.onConsentChange(value=>{changes.push({value,context:h.api.getContext()});h.api.setConsent(value);});
  h.listeners.storage({key:'ww.analytics.consent.v1',newValue:'off'});
  h.listeners.storage({key:'ww.analytics.consent.v1',newValue:'off'});
  const count=h.sent.length;h.api.track('app_open');await drain();
  assert.equal(h.sent.length,count);assert.equal(changes.length,1);assert.equal(changes[0].context.consent,'off');
  assert.ok(!h.storage.has('ww.analytics.install.v1'));
  h.listeners.storage({key:'ww.analytics.consent.v1',newValue:'anonymous'});await drain();
  assert.equal(changes.length,2);assert.notEqual(changes[1].context.session_id,previous);
});
test('consent change can mark current menu without inventing another load-duration sample',async()=>{
  const h=harness();h.api.setConsent('anonymous');h.api.track('menu_ready');await drain();
  h.api.setConsent('retention');h.api.track('menu_ready');await drain();
  const menus=h.sent.filter(x=>x.payload.event==='menu_ready');assert.equal(menus.length,2);
  assert.ok('duration_ms' in menus[0].payload);assert.ok(!('duration_ms' in menus[1].payload));
});
test('pending purchase verification passes bounded backend contract without claiming success or failure',async()=>{
  const {validateEvent}=await import('../../web-host/src/analytics.js');
  const h=harness();h.api.setConsent('anonymous');
  h.api.track('purchase_verification_pending',{product:'founder',code:'network'});await drain();
  const payload=h.sent.find(x=>x.payload.event==='purchase_verification_pending').payload;
  assert.ok(validateEvent(payload,{ANALYTICS_PRODUCTS:'founder'}));
  assert.equal(payload.product,'founder');assert.equal(payload.code,'network');
  assert.ok(!h.sent.some(x=>['purchase_verified','purchase_failure'].includes(x.payload.event)));
  assert.equal(validateEvent({...payload,product:undefined},{ANALYTICS_PRODUCTS:'founder'}),false);
  assert.equal(validateEvent({...payload,code:'cancelled'},{ANALYTICS_PRODUCTS:'founder'}),false);
});
