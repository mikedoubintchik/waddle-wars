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
test('one-click referral field accepts only browser CTA and game start/run',()=>{
 const ref='11111111-1111-4111-8111-111111111111';
 const site={...base(),surface:'website',event:'cta_click',destination:'play_browser',placement:'hero',referral_id:ref};
 const game={...base(),surface:'web_app',event:'session_start',referral_id:ref};
 assert.equal(validateEvent(site),true);assert.equal(validateEvent(game),true);
 assert.equal(validateEvent({...game,event:'run_start',run_id:'c'.repeat(32)}),true);
 for(const bad of [{...site,destination:'app_store'},{...site,referral_id:'person@example.com'},
                   {...game,event:'app_open'},{...game,platform:'ios',surface:'ios'}])
  assert.equal(validateEvent(bad),false,JSON.stringify(bad));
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
 const x=environment();await purgeExpiredAnalytics(x.env);assert.equal(x.statements.length,4);assert.match(x.statements[0].sql,/-35 days/);assert.match(x.statements[1].sql,/-90 days/);assert.match(x.statements[2].sql,/analytics_surface_installations.*-90 days/);assert.match(x.statements[3].sql,/-400 days/);
});
test('fresh SQLite migration enforces consent and production-only rows',()=>{
 const path=new URL('../migrations/0001_analytics.sql',import.meta.url).pathname;
 const script=`import sqlite3,sys\nc=sqlite3.connect(':memory:')\nc.executescript(open(sys.argv[1]).read())\nc.executescript(open(sys.argv[2]).read())\ns="INSERT INTO analytics_events (event_id,received_at,event,session_id,install_id,consent,platform,build,environment) VALUES (?,?,?,?,?,?,?,?,?)"\nfor row in [('a','2026-01-01','app_open','s',None,'anonymous','web','v1','qa'),('b','2026-01-01','app_open','s','i','anonymous','web','v1','production'),('c','2026-01-01','app_open','s',None,'retention','web','v1','production')]:\n try: c.execute(s,row); raise AssertionError('accepted invalid row')\n except sqlite3.IntegrityError: pass\nc.execute(s,('d','2026-01-01','app_open','s','i','retention','web','v1','production'))\nassert c.execute('select count(*) from analytics_events').fetchone()[0]==1\n`;
 const result=spawnSync('python3',['-c',script,path,new URL('../migrations/0002_analytics_surface.sql',import.meta.url).pathname],{encoding:'utf8'});assert.equal(result.status,0,result.stderr);
});
test('real SQLite executes retention ingestion and duplicate retries without changing cohort',async()=>{
 const x=environment();const event={...base(),consent:'retention',install_id:'c'.repeat(32)};
 assert.equal((await handleAnalytics(request(event),x.env)).status,204);
 assert.equal((await handleAnalytics(request(event),x.env)).status,204);
 const schema=new URL('../migrations/0001_analytics.sql',import.meta.url).pathname;
 const script=`import sqlite3,sys,json\nc=sqlite3.connect(':memory:')\nfor path in sys.argv[1:]: c.executescript(open(path).read())\nitems=json.load(sys.stdin)\nfor item in items: c.execute(item['sql'],item['args'])\nassert c.execute('select count(*) from analytics_events').fetchone()[0]==1\nrows=c.execute('select platform,install_id,first_seen,last_seen from analytics_installations').fetchall()\nassert len(rows)==1 and rows[0][0]=='web' and rows[0][2]==rows[0][3]\n`;
 const migrations=['0002_analytics_surface.sql','0003_analytics_required.sql','0004_analytics_referral.sql','0007_analytics_country.sql'].map(n=>new URL('../migrations/'+n,import.meta.url).pathname);
 const result=spawnSync('python3',['-c',script,schema,...migrations],{input:JSON.stringify(x.statements),encoding:'utf8'});assert.equal(result.status,0,result.stderr);
});
test('Worker routes telemetry before static lookup and preserves static hosting',async()=>{
 const {default:worker}=await import('../src/worker.js'); const x=environment();let reads=0;
 x.env.SITE={get:async()=>{reads++;return null}};
 assert.equal((await worker.fetch(request(base()),x.env)).status,204);assert.equal(reads,0);
 assert.equal((await worker.fetch(new Request('https://play.waddlewars.io/missing.html'),x.env)).status,404);assert.equal(reads,1);
 let scheduled;await worker.scheduled({cron:"0 12 * * *"},x.env,{waitUntil(task){scheduled=task}});await scheduled;assert.equal(x.statements.filter(x=>x.sql.startsWith('DELETE')).length,4);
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

test('surface contract accepts website visits and rejects platform mismatches',()=>{
 for (const [platform,surface] of [['web','website'],['web','web_app'],['ios','ios'],['android','android']]) {
  assert.equal(validateEvent({...base(),platform,surface}),true);
 }
 assert.equal(validateEvent({...base(),event:'website_visit',surface:'website'}),true);
 for (const patch of [{surface:'other'},{surface:'ios'},{platform:'ios',surface:'website'},{platform:'android',surface:'ios'},{surface:null},{event:'website_visit'},{event:'website_visit',surface:'web_app'}]) {
  assert.equal(validateEvent({...base(),...patch}),false,JSON.stringify(patch));
 }
 assert.equal(validateEvent({...base(),platform:'ios'}),true,'old native client remains valid');
 assert.equal(validateEvent(base()),true,'old web client remains valid');
});

test('surface ingestion preserves unknown legacy web and infers only native platforms',async()=>{
 const x=environment();
 for (const [index,patch] of [{},{platform:'ios'},{platform:'android'},{surface:'website',event:'website_visit'},{surface:'web_app'}].entries()) {
  assert.equal((await handleAnalytics(request({...base(),event_id:String(index).repeat(32),...patch}),x.env)).status,204);
 }
 const inserts=x.statements.filter(s=>s.sql.startsWith('INSERT OR IGNORE INTO analytics_events'));
 for(const [i,expected] of [null,'ios','android','website','web_app'].entries()) {
  const columns=inserts[i].sql.match(/analytics_events \(([^)]+)\)/)[1].split(',');
  assert.equal(inserts[i].args[columns.indexOf('surface')],expected);
 }
 assert.equal(x.statements.some(s=>s.sql.includes('analytics_surface_installations')),false,'anonymous events create no cohort');
 const before=x.statements.length;
 await handleAnalytics(request({...base(),environment:'qa',surface:'website',event:'website_visit',consent:'retention',install_id:'c'.repeat(32)}),x.env);
 assert.equal(x.statements.length,before,'QA creates no event or cohort');
});

test('real SQLite surface cohorts separate website/game and use persisted retry identity',async()=>{
 const x=environment();const identity='c'.repeat(32);
 const site={...base(),event:'website_visit',surface:'website',consent:'retention',install_id:identity};
 const game={...base(),event_id:'d'.repeat(32),surface:'web_app',consent:'retention',install_id:identity};
 for(const body of [site,game,{...site,event:'app_open',surface:'web_app',install_id:'e'.repeat(32)},{...base(),event_id:'f'.repeat(32),platform:'ios',consent:'retention',install_id:identity}]) {
  assert.equal((await handleAnalytics(request(body),x.env)).status,204);
 }
 const script=`import sqlite3,sys,json
c=sqlite3.connect(':memory:')
for path in sys.argv[1:]: c.executescript(open(path).read())
for item in json.load(sys.stdin): c.execute(item['sql'],item.get('args',[]))
assert c.execute('select count(*) from analytics_events').fetchone()[0]==3
rows=c.execute('select surface,install_id,first_seen,last_seen from analytics_surface_installations order by surface').fetchall()
assert [r[0] for r in rows]==['ios','web_app','website'],rows
assert all(r[1]=='c'*32 and r[2]==r[3] for r in rows),rows
assert c.execute('select count(*) from analytics_installations').fetchone()[0]==2
`;
 const migrations=['0001_analytics.sql','0002_analytics_surface.sql','0003_analytics_required.sql','0004_analytics_referral.sql','0007_analytics_country.sql'].map(name=>new URL('../migrations/'+name,import.meta.url).pathname);
 const result=spawnSync('python3',['-c',script,...migrations],{input:JSON.stringify(x.statements),encoding:'utf8'});assert.equal(result.status,0,result.stderr);
});

test('upgrade migration preserves native first-seen dates and never guesses old web surface',()=>{
 const script=`import sqlite3,sys
c=sqlite3.connect(':memory:');c.executescript(open(sys.argv[1]).read())
for platform in ['web','ios','android']:
 c.execute('INSERT INTO analytics_installations VALUES(?,?,?,?)',(platform,'same','2026-08-01','2026-10-28'))
 c.execute('INSERT INTO analytics_events(event_id,received_at,event,session_id,install_id,consent,platform,build,environment) VALUES(?,?,?,?,?,?,?,?,?)',(platform,'2026-10-28','app_open','session','same','retention',platform,'51','production'))
c.executescript(open(sys.argv[2]).read())
assert c.execute('SELECT platform,surface FROM analytics_events ORDER BY platform').fetchall()==[('android','android'),('ios','ios'),('web',None)]
assert c.execute('SELECT surface,first_seen FROM analytics_surface_installations ORDER BY surface').fetchall()==[('android','2026-08-01'),('ios','2026-08-01')]
try:
 c.execute("UPDATE analytics_events SET surface='website' WHERE platform='ios'");raise AssertionError('inconsistent surface accepted')
except sqlite3.IntegrityError: pass
`;
 const migrations=['0001_analytics.sql','0002_analytics_surface.sql'].map(name=>new URL('../migrations/'+name,import.meta.url).pathname);
 const result=spawnSync('python3',['-c',script,...migrations],{encoding:'utf8'});assert.equal(result.status,0,result.stderr);
});

test('real SQLite expires surface cohorts only after existing 90-day inactivity policy',async()=>{
 const x=environment();await purgeExpiredAnalytics(x.env);
 const script=`import sqlite3,sys,json
c=sqlite3.connect(':memory:')
for path in sys.argv[1:]: c.executescript(open(path).read())
for age in [89,91]:
 c.execute("INSERT INTO analytics_surface_installations VALUES('website',?,strftime('%Y-%m-%dT%H:%M:%fZ','now','-120 days'),strftime('%Y-%m-%dT%H:%M:%fZ','now',?))",(str(age),'-'+str(age)+' days'))
for item in json.load(sys.stdin):c.execute(item['sql'])
assert c.execute('SELECT install_id FROM analytics_surface_installations').fetchall()==[('89',)]
`;
 const migrations=['0001_analytics.sql','0002_analytics_surface.sql'].map(name=>new URL('../migrations/'+name,import.meta.url).pathname);
 const result=spawnSync('python3',['-c',script,...migrations],{input:JSON.stringify(x.statements),encoding:'utf8'});assert.equal(result.status,0,result.stderr);
});

test('required policy mode is distinct from user consent and enforces stable identity',async()=>{
 const event={...base(),consent:'required',surface:'web_app',install_id:'c'.repeat(32)};
 assert.equal(validateEvent(event),true);
 for(const patch of [{install_id:undefined},{install_id:'not-an-id'},{consent:'forced'},{account_id:'private'}]) assert.equal(validateEvent({...event,...patch}),false);
 const x=environment();
 assert.equal((await handleAnalytics(request(event),x.env)).status,204);
 assert.equal((await handleAnalytics(request({...event,environment:'qa'}),x.env)).status,204);
 assert.equal(x.statements.length,3);
 assert.equal(x.rows.get(event.event_id)[5],'required');
});

test('required SQLite migration preserves every legacy field, cohort, commerce row and index',()=>{
 const script=`import sqlite3,sys,json
c=sqlite3.connect(':memory:')
for p in sys.argv[1:3]: c.executescript(open(p).read())
columns=[r[1] for r in c.execute('pragma table_info(analytics_events)')]
rows=[]
for i,(platform,surface,mode,identity) in enumerate([('web',None,'anonymous',None),('web','website','retention','web-id'),('ios','ios','retention','ios-id'),('android','android','anonymous',None)]):
 row=dict(event_id=str(i),received_at='2026-10-01T12:00:00.000Z',event='run_end',session_id='session',install_id=identity,consent=mode,platform=platform,build='old-build',environment='production',run_id='run',mode='runner',source='direct',medium='organic',campaign='launch',placement='hero',destination='play_browser',duration_ms=123,distance=45.6,score=78,fish=9,reason='death',code='runtime',product='founder',surface=surface)
 c.execute('insert into analytics_events ('+','.join(columns)+') values ('+','.join('?' for _ in columns)+')',[row[k] for k in columns])
rows=c.execute('select * from analytics_events order by event_id').fetchall()
c.execute("insert into analytics_installations values ('ios','ios-id','first','last')")
c.execute("insert into analytics_surface_installations values ('ios','ios-id','first','last')")
c.execute("insert into analytics_commerce values ('commerce','date','purchase_verified','apple','founder',null,null,'ios','old')")
c.executescript(open(sys.argv[3]).read())
assert c.execute('select * from analytics_events order by event_id').fetchall()==rows
assert [r[1] for r in c.execute('pragma table_info(analytics_events)')]==columns
assert {r[1] for r in c.execute('pragma index_list(analytics_events)')}=={'sqlite_autoindex_analytics_events_1','analytics_events_date','analytics_events_cohort','analytics_events_session','analytics_events_surface_date'}
for table in ['analytics_installations','analytics_surface_installations','analytics_commerce']: assert c.execute('select count(*) from '+table).fetchone()[0]==1
s='insert into analytics_events (event_id,received_at,event,session_id,install_id,consent,platform,build,environment,surface) values (?,?,?,?,?,?,?,?,?,?)'
c.execute(s,('required','date','app_open','session','new-id','required','android','new','production','android'))
for i,changes in enumerate([{'install_id':None},{'consent':'off'},{'environment':'qa'},{'platform':'desktop'},{'surface':'website'}]):
 row=dict(event_id='bad'+str(i),received_at='date',event='app_open',session_id='s',install_id='id',consent='required',platform='android',build='new',environment='production',surface='android');row.update(changes)
 try: c.execute(s,list(row.values()));raise AssertionError('invalid accepted')
 except sqlite3.IntegrityError: pass
assert c.execute('pragma integrity_check').fetchone()[0]=='ok'
`;
 const migrations=['0001_analytics.sql','0002_analytics_surface.sql','0003_analytics_required.sql'].map(n=>new URL('../migrations/'+n,import.meta.url).pathname);
 const result=spawnSync('python3',['-c',script,...migrations],{encoding:'utf8'});assert.equal(result.status,0,result.stderr);
});

test('real SQLite required ingestion deduplicates and preserves first-seen cohort dates',async()=>{
 const x=environment(),event={...base(),consent:'required',surface:'web_app',install_id:'c'.repeat(32)};
 assert.equal((await handleAnalytics(request(event),x.env)).status,204);
 assert.equal((await handleAnalytics(request(event),x.env)).status,204);
 const script=`import sqlite3,sys,json
c=sqlite3.connect(':memory:')
for p in sys.argv[1:]:c.executescript(open(p).read())
items=json.load(sys.stdin)
for item in items:c.execute(item['sql'],item['args'])
assert c.execute('select count(*),min(consent) from analytics_events').fetchone()==(1,'required')
event_time=c.execute('select received_at from analytics_events').fetchone()[0]
for table,key in [('analytics_installations','platform'),('analytics_surface_installations','surface')]:
 rows=c.execute('select first_seen,last_seen from '+table).fetchall();assert rows==[(event_time,event_time)]
`;
 const migrations=['0001_analytics.sql','0002_analytics_surface.sql','0003_analytics_required.sql','0004_analytics_referral.sql','0007_analytics_country.sql'].map(n=>new URL('../migrations/'+n,import.meta.url).pathname);
 const result=spawnSync('python3',['-c',script,...migrations],{input:JSON.stringify(x.statements),encoding:'utf8'});assert.equal(result.status,0,result.stderr);
});

test('referral migration preserves older events and stores only bounded new field',async()=>{
 const x=environment(),ref='11111111-1111-4111-8111-111111111111';
 const click={...base(),event:'cta_click',surface:'website',destination:'play_browser',placement:'hero',referral_id:ref};
 assert.equal((await handleAnalytics(request(click),x.env)).status,204);
 const script=`import sqlite3,sys,json
c=sqlite3.connect(':memory:')
for p in sys.argv[1:]:c.executescript(open(p).read())
c.execute("insert into analytics_events(event_id,received_at,event,session_id,consent,platform,build,environment) values ('old','2026-10-01','app_open','old','anonymous','web','old','production')")
for item in json.load(sys.stdin):c.execute(item['sql'],item['args'])
assert c.execute("select referral_id from analytics_events where event_id='old'").fetchone()==(None,)
assert c.execute("select referral_id from analytics_events where event_id=?",('a'*32,)).fetchone()==('11111111-1111-4111-8111-111111111111',)
assert any(r[1]=='analytics_events_referral' for r in c.execute('pragma index_list(analytics_events)'))
assert c.execute('pragma integrity_check').fetchone()[0]=='ok'
`;
 const migrations=['0001_analytics.sql','0002_analytics_surface.sql','0003_analytics_required.sql','0004_analytics_referral.sql','0007_analytics_country.sql'].map(n=>new URL('../migrations/'+n,import.meta.url).pathname);
 const result=spawnSync('python3',['-c',script,...migrations],{input:JSON.stringify(x.statements),encoding:'utf8'});assert.equal(result.status,0,result.stderr);
});

test('expanded sources accepted and client-supplied country fails with 400',async()=>{
 const x=environment();
 for (const src of ['duckduckgo','x','threads','pinterest','hackernews','producthunt','itch','crazygames','poki','minireview','appraven','share']) {
  assert.equal(validateEvent({...base(),surface:'website',event:'website_visit',source:src}),true,src);
 }
 assert.equal(validateEvent({...base(),surface:'website',country:'US'}),false);
 const res=await handleAnalytics(request({...base(),surface:'website',country:'US'}),x.env);
 assert.equal(res.status,400);
 assert.equal(x.rows.size,0);
});

test('coarse edge country is recorded only for web surfaces and never for native or legacy null',async()=>{
 const x=environment();
 const reqWithCf=(body,country,headers={})=>{
  const req=request(body,{headers:{'Content-Type':'application/json','Origin':'https://play.waddlewars.io','CF-Connecting-IP':'203.0.113.1',...headers}});
  if(country!==undefined) Object.defineProperty(req,'cf',{value:{country}});
  return req;
 };
 assert.equal((await handleAnalytics(reqWithCf({...base(),event_id:'1'.repeat(32),surface:'website',event:'website_visit'},'us'),x.env)).status,204);
 assert.equal((await handleAnalytics(reqWithCf({...base(),event_id:'2'.repeat(32),surface:'web_app'},undefined,{'CF-IPCountry':'gb'}),x.env)).status,204);
 assert.equal((await handleAnalytics(reqWithCf({...base(),event_id:'3'.repeat(32),surface:'website',event:'website_visit'},'XX'),x.env)).status,204);
 assert.equal((await handleAnalytics(reqWithCf({...base(),event_id:'4'.repeat(32),surface:'web_app'},'T1'),x.env)).status,204);
 assert.equal((await handleAnalytics(reqWithCf({...base(),event_id:'8'.repeat(32),surface:'web_app'},'12'),x.env)).status,204);
 assert.equal((await handleAnalytics(reqWithCf({...base(),event_id:'5'.repeat(32),platform:'ios'},'US',{'CF-IPCountry':'US'}),x.env)).status,204);
 assert.equal((await handleAnalytics(reqWithCf({...base(),event_id:'6'.repeat(32),platform:'android',surface:'android'},'CA',{'CF-IPCountry':'CA'}),x.env)).status,204);
 assert.equal((await handleAnalytics(reqWithCf({...base(),event_id:'7'.repeat(32),platform:'web'},'US',{'CF-IPCountry':'US'}),x.env)).status,204);

 const inserts=x.statements.filter(s=>s.sql.startsWith('INSERT OR IGNORE INTO analytics_events'));
 const cols=inserts[0].sql.match(/analytics_events \(([^)]+)\)/)[1].split(',');
 const countries=inserts.map(ins=>ins.args[cols.indexOf('country')]);
 assert.deepEqual(countries,['US','GB',null,null,null,null,null,null]);

 const script=`import sqlite3,sys,json
c=sqlite3.connect(':memory:')
for p in sys.argv[1:]:c.executescript(open(p).read())
for item in json.load(sys.stdin):c.execute(item['sql'],item.get('args',[]))
rows=c.execute('select event_id,surface,country from analytics_events order by event_id').fetchall()
assert rows==[
 ('1'*32,'website','US'),
 ('2'*32,'web_app','GB'),
 ('3'*32,'website',None),
 ('4'*32,'web_app',None),
 ('5'*32,'ios',None),
 ('6'*32,'android',None),
 ('7'*32,None,None),
 ('8'*32,'web_app',None),
], rows
for bad in ('us','USA','U'):
 try:
  c.execute("insert into analytics_events(event_id,received_at,event,session_id,consent,platform,build,environment,surface,country) values (?,'2026-12-17','app_open','s','anonymous','web','b','production','website',?)",('bad_'+bad,bad))
  raise AssertionError('accepted invalid country '+bad)
 except sqlite3.IntegrityError: pass
assert any(r[1]=='analytics_events_country_date' for r in c.execute('pragma index_list(analytics_events)'))
assert c.execute('pragma integrity_check').fetchone()[0]=='ok'
`;
 const migrations=['0001_analytics.sql','0002_analytics_surface.sql','0003_analytics_required.sql','0004_analytics_referral.sql','0007_analytics_country.sql'].map(n=>new URL('../migrations/'+n,import.meta.url).pathname);
 const result=spawnSync('python3',['-c',script,...migrations],{input:JSON.stringify(x.statements),encoding:'utf8'});assert.equal(result.status,0,result.stderr);
});
