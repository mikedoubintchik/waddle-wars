import test from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import fs from 'node:fs';
const script = fs.readFileSync(new URL('../../web/analytics.js', import.meta.url),'utf8');
function harness({href='https://play.waddlewars.io/',saved={'ww.analytics.consent.v1':'off'},referrer='',config={},fetcher}={}) {
  const storage=new Map(Object.entries(saved)), sent=[], listeners={}, documentListeners={}, timers=[];
  let id=0;
  const window={location:{href,assign(next){this.href=next;}},navigator:{},WADDLE_ANALYTICS_CONFIG:config,performance:{now:()=>250},
    crypto:{randomUUID:()=>`00000000-0000-4000-8000-${String(++id).padStart(12,'0')}`},
    localStorage:{getItem:k=>storage.get(k)||null,setItem:(k,v)=>storage.set(k,v),removeItem:k=>storage.delete(k)},
    document:{referrer,addEventListener:(k,v)=>documentListeners[k]=v},
    history:{state:null,replaceState:(_state,_title,next)=>{window.location.href=next;}},
    addEventListener:(k,v)=>listeners[k]=v,setTimeout:fn=>timers.push(fn),
    fetch:(url,opts)=>{const payload=JSON.parse(opts.body);sent.push({url,payload});return fetcher?fetcher(payload):Promise.resolve({ok:true,status:204});}};
  vm.runInNewContext(script,{window,URL,console});
  return {api:window.WaddleAnalytics,window,storage,sent,listeners,documentListeners,timers};
}
const drain=()=>new Promise(resolve=>setImmediate(resolve));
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
test('expanded discovery and game-portal referrers map to fixed allowlisted sources without leaking paths',async()=>{
  const {validateEvent}=await import('../../web-host/src/analytics.js');
  const cases=[
    ['https://itch.io/games/new-and-popular?secret=1','itch'],
    ['https://www.itch.io/c/123/penguin','itch'],
    ['https://v6p9d9t4.ssl.hwcdn.net/','other'],
    ['https://play.itch.zone/game/123','itch'],
    ['https://www.crazygames.com/game/waddle-wars?q=secret','crazygames'],
    ['https://poki.com/en/g/penguin','poki'],
    ['https://minireview.io/arcade/waddle-wars?ref=secret','minireview'],
    ['https://appraven.net/app/12345','appraven'],
    ['https://duckduckgo.com/?q=penguin+game','duckduckgo'],
    ['https://x.com/waddlewars/status/123','x'],
    ['https://t.co/abc123','x'],
    ['https://twitter.com/waddlewars','x'],
    ['https://www.threads.net/@waddlewars','threads'],
    ['https://threads.com/@waddlewars','threads'],
    ['https://www.pinterest.com/pin/123','pinterest'],
    ['https://pin.it/abc123','pinterest'],
    ['https://news.ycombinator.com/item?id=123','hackernews'],
    ['https://www.producthunt.com/posts/waddle-wars','producthunt'],
  ];
  for (const [referrer,expected] of cases) {
    const h=harness({referrer,config:{surface:'homepage'}});await drain();
    const payload=h.sent[0].payload;
    assert.equal(payload.source,expected,referrer);
    assert.ok(!JSON.stringify(payload).includes('secret'),referrer);
    assert.equal(validateEvent(payload),true,referrer);
  }
});
test('transient retries retain event ID, stop after bounded attempts',async()=>{
  const h=harness({fetcher:()=>Promise.reject(new Error('offline'))});h.api.setConsent('anonymous');await drain();
  h.timers.shift()();await drain();h.timers.shift()();await drain();
  assert.equal(h.sent.length,4);assert.equal(new Set(h.sent.slice(0,3).map(x=>x.payload.event_id)).size,1);h.api.setConsent('off');
});
test('CTA binding emits fixed destination and only sanitized campaign forwarding',async()=>{
  const h=harness({href:'https://waddlewars.io/?utm_source=reddit&utm_medium=social&utm_campaign=launch',config:{campaigns:['launch']}});h.api.setConsent('anonymous');
  const link={href:'https://play.waddlewars.io/',getAttribute:k=>({'data-analytics-destination':'play_browser','data-analytics-placement':'hero'}[k])};
  h.documentListeners.click({target:{closest:()=>link}});await drain();
  assert.equal(h.sent[2].payload.event,'cta_click');assert.equal(h.sent[2].payload.destination,'play_browser');
  assert.equal(new URL(link.href).searchParams.get('utm_campaign'),'launch');
});
test('website browser click hands off one random token without sending persistent identity in URL',async()=>{
  const h=harness({href:'https://waddlewars.io/?utm_source=reddit&utm_medium=social',config:{surface:'homepage'}});
  const link={href:'https://play.waddlewars.io/',getAttribute:k=>({'data-analytics-destination':'play_browser','data-analytics-placement':'hero'}[k])};
  h.documentListeners.click({target:{closest:()=>link}});await drain();
  const click=h.sent.find(x=>x.payload.event==='cta_click').payload;
  const target=new URL(link.href);
  assert.equal(target.searchParams.get('ww_ref'),click.referral_id);
  assert.notEqual(click.referral_id,click.install_id);
  assert.notEqual(click.referral_id,click.session_id);
  assert.equal(target.searchParams.get('utm_source'),'reddit');
  assert.equal(target.searchParams.get('utm_medium'),'social');
  assert.ok(!link.href.includes(click.install_id));
});
test('click bypasses pending visit and is acknowledged before normal navigation',async()=>{
  const h=harness({href:'https://waddlewars.io/',config:{surface:'homepage'},
    fetcher:payload=>payload.event==='website_visit'?new Promise(()=>{}):Promise.resolve({ok:true,status:204})});
  const link={href:'https://play.waddlewars.io/',getAttribute:k=>({'data-analytics-destination':'play_browser','data-analytics-placement':'hero'}[k])};
  let prevented=false;
  h.documentListeners.click({button:0,preventDefault(){prevented=true;},target:{closest:()=>link}});
  assert.deepEqual(h.sent.map(x=>x.payload.event),['website_visit','cta_click']);
  assert.equal(prevented,true);
  assert.equal(h.window.location.href,'https://waddlewars.io/');
  await drain();
  assert.equal(h.window.location.href,link.href);
  assert.equal(new URL(link.href).searchParams.get('ww_ref'),h.sent[1].payload.referral_id);
});
test('outbound navigation proceeds after bounded wait when telemetry stalls',()=>{
  const h=harness({href:'https://waddlewars.io/',config:{surface:'homepage'},fetcher:()=>new Promise(()=>{})});
  const link={href:'https://play.waddlewars.io/',getAttribute:k=>({'data-analytics-destination':'play_browser','data-analytics-placement':'hero'}[k])};
  h.documentListeners.click({button:0,preventDefault(){},target:{closest:()=>link}});
  assert.equal(h.window.location.href,'https://waddlewars.io/');
  h.timers.shift()();
  assert.equal(h.window.location.href,link.href);
});
test('game start and run carry click token once; URL and later session do not retain it',async()=>{
  const token='11111111-1111-4111-8111-111111111111';
  const h=harness({href:`https://play.waddlewars.io/?ww_ref=${token}&utm_source=reddit`});
  assert.equal(h.api.markAppOpen(),true);
  h.api.track('run_start',{run_id:'22222222-2222-4222-8222-222222222222',mode:'runner'});
  h.listeners.pagehide();h.listeners.pageshow();await drain();
  const starts=h.sent.filter(x=>x.payload.event==='session_start');
  assert.equal(starts[0].payload.referral_id,token);
  assert.equal(h.sent.find(x=>x.payload.event==='run_start').payload.referral_id,token);
  assert.ok(!('referral_id' in h.sent.find(x=>x.payload.event==='app_open').payload));
  assert.ok(!('referral_id' in starts[1].payload));
  assert.equal(new URL(h.window.location.href).searchParams.has('ww_ref'),false);
});
test('website click and game events share only bounded referral field accepted by backend',async()=>{
  const {validateEvent}=await import('../../web-host/src/analytics.js');
  const site=harness({href:'https://waddlewars.io/?utm_source=discord&utm_medium=social',config:{surface:'homepage'}});
  const link={href:'https://play.waddlewars.io/',getAttribute:k=>({'data-analytics-destination':'play_browser','data-analytics-placement':'hero'}[k])};
  site.documentListeners.click({target:{closest:()=>link}});await drain();
  const game=harness({href:link.href});
  game.api.track('run_start',{run_id:'22222222-2222-4222-8222-222222222222',mode:'runner'});await drain();
  const click=site.sent.find(x=>x.payload.event==='cta_click').payload;
  const start=game.sent.find(x=>x.payload.event==='session_start').payload;
  const run=game.sent.find(x=>x.payload.event==='run_start').payload;
  assert.equal(click.referral_id,start.referral_id);assert.equal(start.referral_id,run.referral_id);
  assert.ok(!link.href.includes(click.install_id));
  for(const payload of [click,start,run]) assert.ok(validateEvent(payload),JSON.stringify(payload));
});
test('malformed handoff token is stripped without entering analytics',async()=>{
  const h=harness({href:'https://play.waddlewars.io/?ww_ref=private@example.com'});await drain();
  assert.equal(new URL(h.window.location.href).searchParams.has('ww_ref'),false);
  assert.ok(h.sent.every(x=>!('referral_id' in x.payload)));
});
test('untrusted properties cannot replace identity or inject URL/error text',async()=>{
  const h=harness();h.api.setConsent('anonymous');h.api.track('app_open',{event:'purchase_verified',install_id:'secret',url:'secret',message:'secret'});await drain();
  const p=h.sent[2].payload;assert.equal(p.event,'app_open');assert.ok(!JSON.stringify(p).includes('secret'));
});
test('actual Godot export preset embeds canonical bridge before WASM starts',()=>{
  const preset=fs.readFileSync(new URL('../../export_presets.cfg',import.meta.url),'utf8');
  const raw=preset.match(/html\/head_include="((?:\\.|[^"\\])*)"/s)[1];
  const decoded=JSON.parse('"'+raw.replaceAll('\n','\\n')+'"');
  const embedded=decoded.split('<!-- WADDLE_ANALYTICS_START -->\n<script>\n')[1].split('\n</script>\n<!-- WADDLE_ANALYTICS_END -->')[0];
  assert.equal(embedded,script);
  assert.equal(decoded.split('WADDLE_ANALYTICS_START').length,2);
});
test('web owns exactly one session start and defers app_open until engine boot; pagehide closes once',async()=>{
  const h=harness();h.api.setConsent('anonymous');h.api.setConsent('anonymous');
  assert.equal(h.sent.filter(x=>x.payload.event==='app_open').length,0);
  assert.equal(h.api.markAppOpen(),true);
  assert.equal(h.api.markAppOpen(),false);
  h.api.track('menu_ready');await drain();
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
  assert.deepEqual(h.sent.map(x=>x.payload.event),['website_visit']);
  assert.equal(h.sent[0].payload.surface,'website');
});
test('browser payloads satisfy actual backend schema',async()=>{
  const {validateEvent}=await import('../../web-host/src/analytics.js');
  const h=harness({href:'https://play.waddlewars.io/?utm_source=reddit&utm_medium=social&utm_campaign=launch',config:{campaigns:['launch']}});
  h.api.setConsent('retention');h.api.track('menu_ready');h.listeners.error();h.listeners.pagehide();await drain();
  for(const {payload} of h.sent) assert.ok(validateEvent(payload,{ANALYTICS_CAMPAIGNS:'launch'}),JSON.stringify(payload));
});
test('BFCache preserves session and in-progress run pairing after menu ready, but logs pre-menu abandon',async()=>{
  const h=harness();h.api.setConsent('anonymous');const id=h.api.getContext().session_id;
  h.api.track('menu_ready');
  h.api.track('run_start',{run_id:'11111111-1111-4111-8111-111111111111',mode:'runner'});
  h.listeners.pagehide({persisted:true});h.listeners.pageshow({persisted:true});
  h.api.track('run_end',{run_id:'11111111-1111-4111-8111-111111111111',mode:'runner',duration_ms:30,reason:'death'});await drain();
  assert.equal(h.api.getContext().session_id,id);assert.equal(h.sent.filter(x=>x.payload.event==='session_end').length,0);
  assert.equal(h.sent.find(x=>x.payload.event==='run_start').payload.session_id,h.sent.find(x=>x.payload.event==='run_end').payload.session_id);

  // Pre-menu BFCache exit must still flush session_end immediately (bypassing stalled queue)
  const ab=harness({fetcher:payload=>payload.event==='load_start'?new Promise(()=>{}):Promise.resolve({ok:true,status:204})});
  ab.listeners.pagehide({persisted:true});await drain();
  assert.equal(ab.sent.filter(x=>x.payload.event==='session_end').length,1);
  assert.equal(ab.sent.find(x=>x.payload.event==='session_end').payload.reason,'background');
});
test('handled loader failure emits once with bounded category and elapsed ms without private error text',async()=>{
  const {validateEvent}=await import('../../web-host/src/analytics.js');
  const h=harness();h.api.setConsent('anonymous');h.api.loaderFailure('loader_wasm');h.api.loaderFailure('loader_download');h.listeners.error();await drain();
  const loaders=h.sent.filter(x=>x.payload.event==='client_error'&&x.payload.code==='loader');
  assert.equal(loaders.length,1);
  assert.equal(loaders[0].payload.reason,'loader_wasm');
  assert.equal(loaders[0].payload.duration_ms,0);
  assert.equal(validateEvent(loaders[0].payload),true);
  assert.equal(h.sent.filter(x=>x.payload.event==='client_error'&&x.payload.code==='runtime').length,1);

  const fallback=harness();fallback.api.setConsent('anonymous');fallback.api.loaderFailure('private notice text https://secret.example');await drain();
  const fb=fallback.sent.find(x=>x.payload.event==='client_error'&&x.payload.code==='loader').payload;
  assert.equal(fb.reason,'loader_unknown');
  assert.equal(validateEvent(fb),true);
  assert.ok(!JSON.stringify(fb).includes('private'));

  const preset=fs.readFileSync(new URL('../../export_presets.cfg',import.meta.url),'utf8');
  assert.ok(preset.includes("if (notice.style.display === 'block') {\n        if (window.WaddleAnalytics) window.WaddleAnalytics.loaderFailure(classifyLoaderNotice(notice.textContent));"));
});
test('pre-menu exceptions and rejected promises are runtime, not inferred loader failures',async()=>{
  const h=harness();h.api.setConsent('anonymous');h.listeners.error();h.listeners.unhandledrejection();await drain();
  const errors=h.sent.filter(x=>x.payload.event==='client_error');
  assert.deepEqual(errors.map(x=>x.payload.code),['runtime','runtime']);
  assert.ok(errors.every(x=>!('message' in x.payload)&&!('url' in x.payload)));
});
test('browser runtime diagnostics use fixed categories, never raw errors, and cap duplicates',async()=>{
  const h=harness();
  h.listeners.error({filename:'https://play.waddlewars.io/index.js?private=secret',message:'private crash',error:{stack:'private stack'}});
  h.listeners.error({filename:'https://play.waddlewars.io/index.js?private=secret',message:'private crash'});
  h.listeners.unhandledrejection({reason:{message:'private rejection',stack:'private stack'}});
  h.api.track('menu_ready');
  h.listeners.error({filename:'https://stunning-hen-13.clerk.accounts.dev/clerk.browser.js',message:'private auth error'});
  h.listeners.error({filename:'https://play.waddlewars.io/analytics.js',message:'private bridge error'});
  await drain();
  const errors=h.sent.filter(x=>x.payload.event==='client_error'&&x.payload.code==='runtime').map(x=>x.payload);
  assert.deepEqual(errors.map(x=>x.reason),[
    'runtime_exception_pre_menu_game',
    'runtime_rejection_pre_menu_unknown',
    'runtime_exception_post_menu_third_party',
  ]);
  assert.ok(errors.every(x=>!('message' in x)&&!('stack' in x)&&!('url' in x)&&!('filename' in x)));
  assert.ok(!JSON.stringify(errors).includes('private'));
  const {validateEvent}=await import('../../web-host/src/analytics.js');
  assert.ok(errors.every(x=>validateEvent(x)));
});
test('published analytics bridge script is classified separately from third-party scripts',async()=>{
  const h=harness();
  h.listeners.error({filename:'https://waddlewars.io/analytics.js?token=private',message:'private error'});
  await drain();
  const error=h.sent.find(x=>x.payload.event==='client_error');
  assert.equal(error.payload.reason,'runtime_exception_pre_menu_analytics');
  assert.ok(!JSON.stringify(error.payload).includes('private'));
});
test('immutable game script uses its release path for the game category',async()=>{
  const h=harness({config:{build:'web-20261102-2dca41969c05'}});
  h.api.setBuild('local-20261007-fidelity-corrections-v6');
  h.api.track('menu_ready');
  h.listeners.error({filename:'https://play.waddlewars.io/releases/web-20261102-2dca41969c05/index.js'});
  await drain();
  assert.equal(h.sent.find(x=>x.payload.event==='client_error').payload.reason,'runtime_exception_post_menu_game');
});
test('homepage has actual App Store and CTA bindings, no old duplicate sender',()=>{
  const home=fs.readFileSync(new URL('../../web/oauth-home.html',import.meta.url),'utf8');
  assert.ok(home.includes('id6818416048'));assert.ok(!home.includes('App Store coming soon'));
  assert.equal((home.match(/class="app-store-badge"/g)||[]).length,2);
  assert.ok(!home.includes('class="app-store-link"'));
  assert.ok(home.includes('data-analytics-destination="app_store"'));
  assert.ok(!home.includes('id="analytics-choice"'));assert.ok(home.includes('There is no analytics switch.'));
  assert.ok(home.includes('src="/analytics.js"'));
  assert.ok(!home.includes("sendBeacon('/api/analytics'"));assert.ok(!home.includes('data-cta='));
});
test('repeated menu notification does not invent another load-duration sample',async()=>{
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

test('all browser payloads label their actual surface and cannot accept caller overrides',async()=>{
  for (const [surface,config,href] of [['website',{surface:'homepage'},'https://waddlewars.io/'],['web_app',{},'https://play.waddlewars.io/']]) {
    const h=harness({href,config});h.api.setConsent('anonymous');h.api.track('cta_click',{surface:'ios',destination:'play_browser',placement:'hero'});await drain();
    assert.ok(h.sent.length>0);assert.ok(h.sent.every(x=>x.payload.surface===surface));
  }
});
test('homepage visit and CTA satisfy required backend schema after legacy preferences',async()=>{
  const {validateEvent}=await import('../../web-host/src/analytics.js');
  for(const consent of ['anonymous','retention']) {
    const h=harness({href:'https://waddlewars.io/',config:{surface:'homepage'},saved:{'ww.analytics.consent.v1':consent}});
    h.api.track('cta_click',{destination:'play_browser',placement:'hero'});await drain();
    assert.deepEqual(h.sent.map(x=>x.payload.event),['website_visit','cta_click']);
    for(const {payload} of h.sent) assert.ok(validateEvent(payload),JSON.stringify(payload));
  }
});


test('required policy migrates every legacy preference without fabricating opt-in',async()=>{
  const {validateEvent}=await import('../../web-host/src/analytics.js');
  for(const prior of [undefined,'off','anonymous','retention']) {
    const saved=prior?{'ww.analytics.consent.v1':prior}:{};
    const h=harness({saved});await drain();
    assert.equal(h.api.getContext().consent,'required');
    assert.deepEqual(h.sent.map(x=>x.payload.event),['load_start','session_start']);
    assert.equal(h.api.loaderStage('loader_p25'),true);
    assert.equal(h.api.loaderStage('loader_p25'),false);
    assert.equal(h.api.loaderStage('invalid_stage'),false);
    assert.equal(h.api.markAppOpen(),true);
    await drain();
    assert.ok(h.sent.every(x=>x.payload.consent==='required'&&x.payload.install_id&&validateEvent(x.payload)));
    assert.equal(h.storage.get('ww.analytics.consent.v1'),prior);
    assert.equal(h.storage.get('ww.analytics.policy.v2'),'required-v2');
    assert.equal(h.api.setConsent('off'),false);
    assert.equal(h.api.getContext().consent,'required');
  }
});
test('required installation persists across visits and rejects corrupt saved identifiers',async()=>{
  const identity='11111111-1111-4111-8111-111111111111';
  const h=harness({saved:{'ww.analytics.install.v1':identity}});await drain();
  assert.ok(h.sent.every(x=>x.payload.install_id===identity));
  const bad=harness({saved:{'ww.analytics.install.v1':'private@example.com'}});await drain();
  assert.ok(bad.sent.every(x=>x.payload.install_id!=='private@example.com'));
  assert.ok(!JSON.stringify(bad.sent).includes('private@example.com'));
});
test('homepage required visit is distinct, idempotent and includes stable identity',async()=>{
  const h=harness({href:'https://waddlewars.io/',config:{surface:'homepage'}});await drain();
  assert.deepEqual(h.sent.map(x=>x.payload.event),['website_visit']);
  assert.equal(h.sent[0].payload.consent,'required');assert.ok(h.sent[0].payload.install_id);
  h.api.setConsent('required');h.listeners.pageshow();await drain();assert.equal(h.sent.length,1);
});
test('required policy still excludes QA without writing policy or identity',async()=>{
  for(const href of ['http://localhost:8080/','https://waddlewars.io/?qa=1','https://waddlewars.io/?release_check=x','https://play.waddlewars.io/releases/web-20261216-abc/index.html','https://play.waddlewars.io/?qa_token=abc']) {
    const h=harness({href,config:{surface:'homepage'}});h.api.track('website_visit');await drain();
    assert.equal(h.api.isQA(),true);
    assert.equal(h.sent.length,0);assert.ok(!h.storage.has('ww.analytics.install.v1'));
    assert.ok(!h.storage.has('ww.analytics.policy.v2'));
  }
});
test('persistent browser QA flag suppresses plain visits until cleared',async()=>{
  const enabled=harness({href:'https://waddlewars.io/?qa_persist=1',config:{surface:'homepage'}});
  await drain();
  assert.equal(enabled.api.isQA(),true);
  assert.equal(enabled.sent.length,0);
  assert.equal(enabled.storage.get('ww.analytics.qa.v1'),'1');
  const plainSite=harness({href:'https://waddlewars.io/',config:{surface:'homepage'},saved:{'ww.analytics.qa.v1':'1'}});
  await drain();
  assert.equal(plainSite.api.isQA(),true);
  assert.equal(plainSite.sent.length,0);
  const plainGame=harness({href:'https://play.waddlewars.io/',saved:{'ww.analytics.qa.v1':'1'}});
  await drain();
  assert.equal(plainGame.api.isQA(),true);
  assert.equal(plainGame.sent.length,0);
  const cleared=harness({href:'https://play.waddlewars.io/?qa_persist=0',saved:{'ww.analytics.qa.v1':'1'}});
  await drain();
  assert.equal(cleared.api.isQA(),false);
  assert.ok(!cleared.storage.has('ww.analytics.qa.v1'));
  assert.ok(cleared.sent.length>0);
});
