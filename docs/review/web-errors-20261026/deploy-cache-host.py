#!/usr/bin/env python3
"""Guarded cache-policy Worker deployment. Default preflight; one explicit execution."""
from pathlib import Path
import argparse, copy, datetime, hashlib, importlib.util, json, re, uuid
A = Path('/Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars')
OUT = A/'build/guest-leaderboard-release-r2/cache-v12'
BUNDLE = OUT/'worker-bundle'
PREVIOUS = A/'build/analytics-backend-config/activate-web.py'
EXPECTED_PREVIOUS_MODULE = 'b6d29d118702aebaeff79d9a8ebfd8c354ec605637101d4f2103221c54fe8718'
spec=importlib.util.spec_from_file_location('previous_transport',PREVIOUS)
transport=importlib.util.module_from_spec(spec);spec.loader.exec_module(transport)

def require(value, message):
    if not value: raise RuntimeError(message)

def sha(value):
    if not isinstance(value, bytes): value=json.dumps(value,sort_keys=True,separators=(',',':')).encode()
    return hashlib.sha256(value).hexdigest()

def now(): return datetime.datetime.now(datetime.timezone.utc).isoformat()

def settings(value):
    result=copy.deepcopy(value); result['bindings']=sorted(result['bindings'],key=lambda x:x['name'])
    require(len({x['name'] for x in result['bindings']})==len(result['bindings']),'Duplicate bindings')
    return result

def map_core(raw):
    result=json.loads(raw)
    return {k:result[k] for k in ('version','sources','sourcesContent','names','mappings')}

def source_map_sources(raw):
    result=map_core(raw)
    require(len(result['sources'])==len(result['sourcesContent']),'Invalid source map')
    output={Path(name).name:content for name,content in zip(result['sources'],result['sourcesContent'])}
    require(len(output)==len(result['sources']),'Duplicate source basenames')
    return output

def outside_cache_policy(source):
    # The only reviewed runtime difference includes this policy's explanatory comment.
    start=source.index('// The engine and its data change') if '// The engine and its data change' in source else source.index('// Release directories bind public game bytes')
    end=source.index('function seoHeaders(',start)
    return source[:start]+'CACHE_POLICY\n'+source[end:]

def metadata(live):
    require(set(live)=={'bindings','placement','compatibility_date','compatibility_flags','usage_model','tags','tail_consumers','logpush','observability','annotations'},'Unknown Worker setting; preservation review needed')
    require(live['placement']=={} and live['compatibility_flags']==[] and live['usage_model']=='standard' and live['tags']==[] and live['tail_consumers']==[] and live['annotations']=={'workers/triggered_by':'upload'},'Non-default settings require explicit preservation update')
    bindings=copy.deepcopy(live['bindings'])
    for i,b in enumerate(bindings):
        if b['type']=='secret_text': bindings[i]={'name':b['name'],'type':'inherit'}
        elif b['type']=='d1' and 'database_id' in b:
            require(b['id']==b['database_id'],'D1 identity aliases differ');del b['database_id']
    flags={b['name']:b for b in bindings}
    require(flags['ANALYTICS_ENABLED']=={'name':'ANALYTICS_ENABLED','type':'plain_text','text':'true'},'Analytics live flag changed')
    return {'main_module':'worker.js','bindings':bindings,'compatibility_date':live['compatibility_date'],'keep_bindings':['secret_text','secret_key','plain_text','json'],'logpush':live['logpush'],'observability':copy.deepcopy(live['observability'])}

def inspect(client):
    live=settings(client.api(transport.WORKER,'/settings'))
    active=transport.deployed_version(client.api(transport.WORKER,'/deployments'))
    latest=transport.latest_version(client.api(transport.WORKER,'/versions'))
    require(active==latest,'Active/latest version drift')
    schedules=sorted(client.api(transport.WORKER,'/schedules')['schedules'],key=lambda x:x['cron'])
    modules=client.modules()
    require(set(modules)=={'worker.js','worker.js.map'},'Unexpected deployed modules')
    return live,active,schedules,modules

def prepare(client):
    live,active,schedules,modules=inspect(client)
    require(sha(modules['worker.js'])==EXPECTED_PREVIOUS_MODULE,'Live bundle differs from reviewed baseline')
    old=source_map_sources(modules['worker.js.map'])
    require(set(old)=={'feedback.js','analytics.js','worker.js'},'Unexpected previous source modules')
    for name in ('feedback.js','analytics.js'):
        require(old[name]==(A/'web-host/src'/name).read_text(),'Unrelated source changed: '+name)
    local_worker=(A/'web-host/src/worker.js').read_text()
    require(outside_cache_policy(old['worker.js'])==outside_cache_policy(local_worker),'Worker change exceeds cache policy')
    local_modules={name:(BUNDLE/name).read_bytes() for name in ('worker.js','worker.js.map')}
    new=source_map_sources(local_modules['worker.js.map'])
    require(set(new)==set(old),'Unexpected new source modules')
    for name in new:require(new[name]==(A/'web-host/src'/name).read_text(),'New bundle source mismatch: '+name)
    meta=metadata(live)
    input_hashes={str(A/'web-host/src'/name):sha((A/'web-host/src'/name).read_bytes()) for name in new}
    input_hashes.update({str(BUNDLE/name):sha(value) for name,value in local_modules.items()})
    input_hashes[str(Path(__file__).resolve())]=sha(Path(__file__).read_bytes())
    input_hashes[str(PREVIOUS)]=sha(PREVIOUS.read_bytes())
    identity={'active_version':active,'settings_sha256':sha(live),'schedules_sha256':sha(schedules),'previous_module_sha256':sha(modules['worker.js']),'metadata_sha256':sha(meta),'input_hashes':input_hashes}
    return identity,live,schedules,meta,local_modules

def payload(meta,modules):
    boundary='waddle-cache-'+uuid.uuid4().hex
    parts=[('metadata','application/json',json.dumps(meta).encode()),('worker.js','application/javascript+module',modules['worker.js']),('worker.js.map','application/source-map',modules['worker.js.map'])]
    body=b''.join((f'--{boundary}\r\nContent-Disposition: form-data; name="{name}"; filename="{name}"\r\nContent-Type: {mime}\r\n\r\n'.encode()+value+b'\r\n') for name,mime,value in parts)+f'--{boundary}--\r\n'.encode()
    return body,'multipart/form-data; boundary='+boundary

def save(path,value,exclusive=False):
    with path.open('x' if exclusive else 'w') as f:
        json.dump(value,f,indent=2);f.write('\n');f.flush();__import__('os').fsync(f.fileno())

def main():
    parser=argparse.ArgumentParser(description=__doc__);parser.add_argument('--execute',action='store_true');args=parser.parse_args()
    require(OUT.is_dir(),'Prepared batch output missing')
    client=transport.Client();identity,before,schedules,meta,modules=prepare(client)
    preflight=OUT/'host-cache-preflight.json';attempt=OUT/'host-cache-deployment.json'
    if not args.execute:
        save(preflight,{'state':'read_only_preflight_passed','utc':now(),'identity':identity,'preserved_binding_names':[x['name'] for x in before['bindings']]})
        print(json.dumps({'state':'read_only_preflight_passed','active_version':identity['active_version'],'receipt':str(preflight)}));return
    require(preflight.exists(),'Run and review preflight first')
    approved=json.loads(preflight.read_text());require(approved['state']=='read_only_preflight_passed' and approved['identity']==identity,'Preflight identity changed')
    require(not attempt.exists(),'Attempt exists; reconcile read-only, never repeat upload')
    body,ctype=payload(meta,modules)
    receipt={'state':'mutation_about_to_start','started_utc':now(),'identity':identity,'automatic_retry_allowed':False,'only_change':'versioned public asset cache headers'}
    save(attempt,receipt,exclusive=True)
    try:
        client.api(transport.WORKER,'?bindings_inherit=strict','PUT',body,ctype)
        receipt['state']='upload_returned_success';save(attempt,receipt)
        after,active,after_schedules,remote=inspect(client)
        require(active!=identity['active_version'],'New version not active')
        require(after==before,'Worker settings changed')
        require(after_schedules==schedules,'Worker schedules changed')
        require(remote['worker.js']==modules['worker.js'],'Worker module readback differs')
        require(map_core(remote['worker.js.map'])==map_core(modules['worker.js.map']),'Source map code/mappings differ')
        receipt.update(state='verified',finished_utc=now(),after_version=active,after_module_sha256=sha(remote['worker.js']),settings_preserved=True,schedules_preserved=True,secret_names_inherited=True)
        save(attempt,receipt);print(json.dumps({'state':'verified','version':active,'receipt':str(attempt)}))
    except BaseException as error:
        receipt.update(state='unknown_outcome_stop_no_retry',error_type=type(error).__name__,http_status=getattr(error,'code',None),stopped_utc=now());save(attempt,receipt);raise
if __name__=='__main__':
    try:main()
    except Exception as error:
        print(json.dumps({'state':'stopped','reason':str(error) if isinstance(error,RuntimeError) else type(error).__name__,'http_status':getattr(error,'code',None)}));raise SystemExit(1)
