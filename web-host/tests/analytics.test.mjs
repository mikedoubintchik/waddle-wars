import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { spawnSync } from 'node:child_process';
const source = readFileSync(new URL('../src/analytics.js', import.meta.url), 'utf8');
const { validateEvent, handleAnalytics, recordVerifiedCommerce, purgeExpiredAnalytics } = await import(`data:text/javascript;base64,${Buffer.from(source).toString('base64')}`);
const base = () => ({v:1,event:'app_open',event_id:'a'.repeat(32),session_id:'b'.repeat(32),consent:'anonymous',platform:'web',build:'web-123',environment:'production'});
function environment() {
 const rows = new Map(); const statements = []; let calls = 0;
 const env = {
  ANALYTICS_ENABLED:'true', ANALYTICS_CAMPAIGNS:'launch', ANALYTICS_PRODUCTS:'founder',
  ANALYTICS_LIMITER:{limit:async()=>{calls++;return {success:true}}},
  ANALYTICS_DB:{
   prepare(sql){
    return {sql,bind(...args){return {sql,args,run:async()=>{
     statements.push({sql,args}); if (!rows.has(args[0])) rows.set(args[0],args);
    }}}};
   },
   async batch(items){for(const item of items) {if(item.run) await item.run();else statements.push(item);}}
  }
 };
 return {env,rows,statements,limiterCalls:()=>calls};
}
function request(body, options={}) {return new Request('https://waddlewars.io/api/telemetry',{method:'POST',headers:{'Content-Type':'application/json','Origin':'https://play.waddlewars.io','CF-Connecting-IP':'203.0.113.1',...options.headers},body:JSON.stringify(body),...options});}
test('anonymous and retention consent enforce identifier boundary',()=>{
 assert.equal(validateEvent(base()),true);
 assert.equal(validateEvent({...base(),install_id:'c'.repeat(32)}),false);
 assert.equal(validateEvent({...base(),consent:'retention'}),false);
 assert.equal(validateEvent({...base(),consent:'retention',install_id:'c'.repeat(32)}),true);
 assert.equal(validateEvent({...base(),event_id:['a'.repeat(32)]}),false);
});
test('schema rejects arbitrary fields, PII, URLs, unknown events and numeric overflow',()=>{
 for(const patch of [{email:'test@example.com'},{source:'https://google.com?q=secret'},{event:'purchase_verified'},{duration_ms:-1},{duration_ms:86400001},{score:1.2},{distance:Infinity},{build:'has space'},{platform:'mac'},{environment:'staging'},{v:2}]) assert.equal(validateEvent({...base(),...patch}),false,JSON.stringify(patch));
 assert.equal(validateEvent({...base(),campaign:'launch'},{ANALYTICS_CAMPAIGNS:'launch'}),true);
 assert.equal(validateEvent({...base(),campaign:'unknown'},{ANALYTICS_CAMPAIGNS:'launch'}),false);
 assert.equal(validateEvent({...base(),product:'founder'},{ANALYTICS_PRODUCTS:'founder'}),true);
});
test('run and CTA events require meaningful denominator fields',()=>{
 assert.equal(validateEvent({...base(),event:'run_start'}),false);
 assert.equal(validateEvent({...base(),event:'run_end',run_id:'d'.repeat(32),duration_ms:1000,reason:'death'}),true);
 assert.equal(validateEvent({...base(),event:'run_end',run_id:'d'.repeat(32),duration_ms:1000}),false);
 assert.equal(validateEvent({...base(),event:'cta_click',destination:'app_store',placement:'hero'}),true);
 assert.equal(validateEvent({...base(),event:'cta_click',destination:'app_store'}),false);
 assert.equal(validateEvent({...base(),event:'client_error'}),false);
});
test('verification pending distinguishes reconciliation from payment outcome with bounded fields',async()=>{
 const x=environment(); const pending={...base(),event:'purchase_verification_pending',product:'founder'};
 for(const code of [undefined,'payment','network','unknown']) assert.equal(validateEvent({...pending,...(code ? {code} : {})},x.env),true);
 for(const patch of [{product:undefined},{product:'unregistered'},{code:'cancelled'},{code:'runtime'},{code:'receipt for person@example.com'},{receipt:'private'},{event:'purchase_verified'},{event:'refund'}]) assert.equal(validateEvent({...pending,...patch},x.env),false,JSON.stringify(patch));
 assert.equal((await handleAnalytics(request({...pending,code:'network'}),x.env)).status,204);
 assert.equal(x.rows.size,1);
 assert.equal([...x.rows.values()][0][2],'purchase_verification_pending');
 assert.equal(x.statements.some(item=>item.sql.includes('analytics_commerce')),false);
});
test('endpoint stores once, does not store IP and rejects QA',async()=>{
 const x=environment();
 assert.equal((await handleAnalytics(request(base()),x.env)).status,204);
 assert.equal((await handleAnalytics(request(base()),x.env)).status,204);
 assert.equal(x.rows.size,1);
 assert.equal(JSON.stringify([...x.rows.values()]).includes('203.0.113.1'),false);
 assert.equal((await handleAnalytics(request({...base(),event_id:'c'.repeat(32),environment:'qa'}),x.env)).status,204);
 assert.equal(x.rows.size,1);
});
test('fail closed when disabled, unprovisioned, rate limited or database unavailable',async()=>{
 const x=environment();
 assert.equal((await handleAnalytics(request(base()),{})).status,503);
 x.env.ANALYTICS_ENABLED='false'; assert.equal((await handleAnalytics(request(base()),x.env)).status,503);
 x.env.ANALYTICS_ENABLED='true'; x.env.ANALYTICS_LIMITER.limit=async()=>({success:false}); assert.equal((await handleAnalytics(request(base()),x.env)).status,429);
 x.env.ANALYTICS_LIMITER.limit=async()=>({success:true});x.env.ANALYTICS_DB.prepare=()=>{throw Error('db')}; assert.equal((await handleAnalytics(request(base()),x.env)).status,503);
});
test('HTTP boundaries reject hostile origins, oversized and malformed requests',async()=>{
 const {env}=environment();
 assert.equal((await handleAnalytics(request(base(),{headers:{Origin:'https://evil.example','Content-Type':'application/json'}}),env)).status,403);
 assert.equal((await handleAnalytics(request({text:'x'.repeat(2050)}),env)).status,413);
 assert.equal((await handleAnalytics(new Request('https://waddlewars.io/api/telemetry',{method:'POST',body:'{',headers:{'Content-Type':'application/json'}}),env)).status,400);
 assert.equal((await handleAnalytics(new Request('https://waddlewars.io/api/telemetry'),env)).status,405);
 assert.equal((await handleAnalytics(new Request('https://waddlewars.io/api/telemetry',{method:'OPTIONS',headers:{Origin:'https://play.waddlewars.io'}}),env)).status,204);
 assert.equal((await handleAnalytics(request(base(),{headers:{'Content-Type':'text/plain'}}),env)).status,415);
});
test('verified commerce requires trusted validated server data; duplicates idempotent',async()=>{
 const x=environment();const event={event_id:'a'.repeat(64),outcome:'purchase_verified',provider:'apple',product:'founder',amount_minor:499,currency:'USD',platform:'ios',build:'ios-1'};
 assert.equal(await recordVerifiedCommerce(x.env,event),true);await recordVerifiedCommerce(x.env,event);assert.equal(x.rows.size,1);
 for(const patch of [{event_id:'raw-store-id'},{provider:'google'},{amount_minor:-1},{amount_minor:null,currency:'USD'},{amount_minor:100,currency:null},{product:'email@example.com'},{account_id:'secret'}]) await assert.rejects(()=>recordVerifiedCommerce(x.env,{...event,...patch}),TypeError);
});
test('retention purge schedules both expiry windows',async()=>{
 const x=environment();await purgeExpiredAnalytics(x.env);assert.equal(x.statements.length,3);assert.match(x.statements[0].sql,/-35 days/);assert.match(x.statements[1].sql,/-90 days/);assert.match(x.statements[2].sql,/-400 days/);
});
test('fresh SQLite migration enforces consent and production-only rows',()=>{
 const path=new URL('../migrations/0001_analytics.sql',import.meta.url).pathname;
 const script=`import sqlite3,sys\nc=sqlite3.connect(':memory:')\nc.executescript(open(sys.argv[1]).read())\ns="INSERT INTO analytics_events (event_id,received_at,event,session_id,install_id,consent,platform,build,environment) VALUES (?,?,?,?,?,?,?,?,?)"\nfor row in [('a','2026-01-01','app_open','s',None,'anonymous','web','v1','qa'),('b','2026-01-01','app_open','s','i','anonymous','web','v1','production'),('c','2026-01-01','app_open','s',None,'retention','web','v1','production')]:\n try: c.execute(s,row); raise AssertionError('accepted invalid row')\n except sqlite3.IntegrityError: pass\nc.execute(s,('d','2026-01-01','app_open','s','i','retention','web','v1','production'))\nassert c.execute('select count(*) from analytics_events').fetchone()[0]==1\n`;
 const result=spawnSync('python3',['-c',script,path],{encoding:'utf8'});assert.equal(result.status,0,result.stderr);
});
test('real SQLite executes retention ingestion and duplicate retries without changing cohort',async()=>{
 const x=environment();const event={...base(),consent:'retention',install_id:'c'.repeat(32)};
 assert.equal((await handleAnalytics(request(event),x.env)).status,204);
 assert.equal((await handleAnalytics(request(event),x.env)).status,204);
 const schema=new URL('../migrations/0001_analytics.sql',import.meta.url).pathname;
 const script=`import sqlite3,sys,json\nc=sqlite3.connect(':memory:')\nc.executescript(open(sys.argv[1]).read())\nitems=json.load(sys.stdin)\nfor item in items: c.execute(item['sql'],item['args'])\nassert c.execute('select count(*) from analytics_events').fetchone()[0]==1\nrows=c.execute('select platform,install_id,first_seen,last_seen from analytics_installations').fetchall()\nassert len(rows)==1 and rows[0][0]=='web' and rows[0][2]==rows[0][3]\n`;
 const result=spawnSync('python3',['-c',script,schema],{input:JSON.stringify(x.statements),encoding:'utf8'});assert.equal(result.status,0,result.stderr);
});
test('Worker routes telemetry before static lookup and preserves static hosting',async()=>{
 const {default:worker}=await import('../src/worker.js'); const x=environment();let reads=0;
 x.env.SITE={get:async()=>{reads++;return null}};
 assert.equal((await worker.fetch(request(base()),x.env)).status,204);assert.equal(reads,0);
 assert.equal((await worker.fetch(new Request('https://play.waddlewars.io/missing.html'),x.env)).status,404);assert.equal(reads,1);
 let scheduled;await worker.scheduled({cron:"0 12 * * *"},x.env,{waitUntil(task){scheduled=task}});await scheduled;assert.equal(x.statements.filter(x=>x.sql.startsWith('DELETE')).length,3);
});

test('verified transaction counts allow explicitly unknown amounts without fake zero revenue',async()=>{
 const x=environment();assert.equal(await recordVerifiedCommerce(x.env,{event_id:'f'.repeat(64),outcome:'refund',provider:'google',product:'founder',amount_minor:null,currency:null,platform:'android',build:'server-1'}),true);
 assert.equal(x.statements[0].args[5],null);assert.equal(x.statements[0].args[6],null);
});
test('legacy CTA route is retired and legacy telemetry cannot write v1 rows',async()=>{
 const {default:worker}=await import('../src/worker.js');const x=environment();
 const legacy=new Request('https://waddlewars.io/api/analytics',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({event:'play_browser',placement:'hero'})});
 assert.equal((await worker.fetch(legacy,x.env)).status,410);
 assert.equal((await worker.fetch(request({event:'run_start',platform:'web',build:'old'}),x.env)).status,400);
 assert.equal(x.rows.size,0);
});
