from pathlib import Path
import json
import store_api as a
D=Path(__file__).parent
old=json.loads((D/'apple12-existing-media.json').read_text());out={}
for n in ['phone','duo-inner','ipad']:
 item=next(iter(json.loads((D/(n+'-upload-ledger.json')).read_text())['assets'].values()))
 r=a.apple_api('/v1/appScreenshots/'+item['id'])['data'];attrs=r['attributes'];state=attrs['assetDeliveryState']['state'];print(n,state)
 assert state=='COMPLETE' and attrs['sourceFileChecksum']==item['md5'], 'Screenshot not ready; do not remove prior'
 previous=old[item['set_id']];stale=next(x for x in previous if '-gameplay-' in x['attributes']['fileName'])
 current=a.apple_api('/v1/appScreenshotSets/'+item['set_id']+'/appScreenshots')['data']
 if stale['id'] in [x['id'] for x in current]: a.apple_api('/v1/appScreenshots/'+stale['id'],'DELETE')
 ids=[item['id'] if x['id']==stale['id'] else x['id'] for x in previous]
 a.apple_api('/v1/appScreenshotSets/'+item['set_id']+'/relationships/appScreenshots','PATCH',{'data':[{'type':'appScreenshots','id':i} for i in ids]})
 verified=a.apple_api('/v1/appScreenshotSets/'+item['set_id']+'/appScreenshots')['data'];assert [x['id'] for x in verified]==ids
 out[n]=verified
 (D/'apple52-screens-final.json').write_text(json.dumps(out,indent=2)+'\n')
(D/'apple52-screens-final.json').write_text(json.dumps(out,indent=2)+'\n')
