import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
const source=fs.readFileSync(new URL('../tools/qa/chrome_reference_bridge.js',import.meta.url),'utf8');
let checks=0;
function context(host='127.0.0.1',search='?qa_token=local-test',hash='') {
  const events=new Map();
  const window={__wwQABuild:{source_fingerprint:'frozen'},addEventListener(name,callback){events.set(name,callback);}};
  const c={window,URLSearchParams,Date,location:{hostname:host,search,hash,href:`http://${host}/${search}${hash}`},
    document:{hidden:false,hasFocus:()=>true,getElementById:()=>({width:1080,height:1920,clientWidth:540,clientHeight:960})},
    innerWidth:540,innerHeight:960,devicePixelRatio:2,navigator:{maxTouchPoints:5},events,
    setTimeout(){throw Error('QA bridge must not create timers');},setInterval(){throw Error('QA bridge must not sample');}};
  c.hashchange=next=>{c.location.hash=next;c.location.href=`http://${host}/${search}${next}`;events.get('hashchange')?.();};
  vm.runInNewContext(source,c);return c;
}
function check(value,message){assert.ok(value,message);checks++;}
for(const host of ['example.org','127.0.0.1.example.org','localhost.example.org'])check(!context(host).window.__wwQA,'reject nonlocal host');
check(!context('localhost','').window.__wwQA,'query token required');
const c=context(),q=c.window.__wwQA;let reads=0,last=null;
q.bind_callbacks(()=>{reads++;q._reply={status:'ready',route:'settings_audio',audio:{master_bus_muted:true}};},command=>{last=JSON.parse(command);});
let row=q.read();
check(row.audio.master_bus_muted===true,'returns real engine scalar unmodified');
check(row.build.source_fingerprint==='frozen','observed build fingerprint included');
check(row.canvas_backing.join() === '1080,1920','backing dimensions measured');
check(row.canvas_css.join() === '540,960','CSS dimensions measured');
check(row.browser_focused&&row.browser_visible&&row.touch_points===5,'browser state measured');
q.route('settings_audio');check(last.op==='route'&&last.name==='settings_audio','named route marshaled');
q.release();check(last.op==='release','explicit release marshaled');
q.stop();check(last.op==='stop','own engine stop marshaled');
check(reads===3,'no timer sampling or read history');
check(!('history' in q),'no growing history');

for(const host of ['example.org','127.0.0.1.example.org','localhost.example.org']) {
  const blocked=context(host,'?qa_token=local-test','#qa_route=main_menu');
  check(!blocked.window.__wwQA&&!blocked.events.has('hashchange'),'nongated host installs neither route bridge nor hash listener');
}
const noToken=context('localhost','','#qa_route=main_menu');
check(!noToken.window.__wwQA&&!noToken.events.has('hashchange'),'hash cannot replace required query token');
for(const host of ['127.0.0.1','localhost','[::1]']) {
  const initial=context(host,'?qa_token=local-test','#qa_route=settings_audio');
  const commands=[];let hashReads=0;
  initial.hashchange('#qa_route=settings_audio');
  check(commands.length===0,'hash navigation waits until engine callbacks bind');
  initial.window.__wwQA.bind_callbacks(()=>{hashReads++;},raw=>commands.push(JSON.parse(raw)));
  check(commands.length===1&&commands[0].op==='route'&&commands[0].name==='settings_audio','initial hash routes once after bind');
  initial.hashchange('#qa_route=settings_audio');
  initial.window.__wwQA.bind_callbacks(()=>{hashReads++;},raw=>commands.push(JSON.parse(raw)));
  check(commands.length===1,'duplicate hash events or callback binding do not reroute');
  initial.hashchange('#qa_route=equipment_trail_aurora');
  check(commands.length===2&&commands[1].name==='equipment_trail_aurora','same-document hash stages next route');
  for(const hash of ['', '#', '#other=main_menu', '#qa_route=', '#qa_route=bad%20route',
    '#qa_route=https%3A%2F%2Fexample.org', '#qa_route=main_menu&qa_route=credits', '#qa_route=%', '#qa_route='+ 'a'.repeat(97)]) initial.hashchange(hash);
  check(commands.length===2,'empty, malformed, duplicate or overlong route parameters ignored');
  initial.hashchange('#qa_route=settings_audio');
  check(commands.length===3,'returning to an earlier hash after navigation routes again');
  check(hashReads===0,'hash navigation marshals commands without engine reads or captures');
}
console.log(`[chrome-reference-shell] ${checks}/${checks} passed`);
