from pathlib import Path
import json
import store_api as a
D=Path(__file__).parent
v='df4d48d6-e9af-43e5-993a-4dd1f9aa6054';bid='a4a322f8-b8c7-42b0-afc4-1f5c76910c9c'
asset=next(iter(json.loads((D/'preview-upload-ledger.json').read_text())['assets'].values()))
p=a.apple_api('/v1/appPreviews/'+asset['id'])['data'];attrs=p['attributes']
if attrs['assetDeliveryState']['state']!='COMPLETE' or attrs['videoDeliveryState']['state']!='COMPLETE':
 print('Apple preview still processing; no submission changes');raise SystemExit(3)
assert attrs['sourceFileChecksum']==asset['md5']
current=a.apple_api('/v1/appPreviewSets/'+asset['set_id']+'/appPreviews')['data']
old='5eaec773-828e-4b2d-a267-1e9de50d6b62'
if any(x['id']==old for x in current):a.apple_api('/v1/appPreviews/'+old,'DELETE')
(D/'apple52-preview-final.json').write_text(json.dumps(a.apple_api('/v1/appPreviewSets/'+asset['set_id']+'/appPreviews'),indent=2)+'\n')
version=a.apple_api('/v1/appStoreVersions/'+v+'?include=build')['data']
assert version['attributes']['releaseType']=='AFTER_APPROVAL' and version['attributes']['versionString']=='1.2.0'
assert version['relationships']['build']['data']['id']==bid
b=a.apple_api('/v1/builds/'+bid)['data'];assert b['attributes']['processingState']=='VALID' and b['attributes']['usesNonExemptEncryption'] is False
rpath=D/'apple52-review-created.json'
if rpath.exists():review=json.loads(rpath.read_text())
else:
 review=a.apple_api('/v1/reviewSubmissions','POST',{'data':{'type':'reviewSubmissions','attributes':{'platform':'IOS'},'relationships':{'app':{'data':{'type':'apps','id':'6818416048'}}}}})
 rpath.write_text(json.dumps(review,indent=2)+'\n')
rid=review['data']['id'];ipath=D/'apple52-review-item.json'
if not ipath.exists():
 item=a.apple_api('/v1/reviewSubmissionItems','POST',{'data':{'type':'reviewSubmissionItems','relationships':{'reviewSubmission':{'data':{'type':'reviewSubmissions','id':rid}},'appStoreVersion':{'data':{'type':'appStoreVersions','id':v}}}}})
 ipath.write_text(json.dumps(item,indent=2)+'\n')
result=a.apple_api('/v1/reviewSubmissions/'+rid,'PATCH',{'data':{'type':'reviewSubmissions','id':rid,'attributes':{'submitted':True}}})
(D/'apple52-submitted.json').write_text(json.dumps(result,indent=2)+'\n')
readback={'review':a.apple_api('/v1/reviewSubmissions/'+rid),'version':a.apple_api('/v1/appStoreVersions/'+v+'?include=build')}
(D/'apple52-submission-readback.json').write_text(json.dumps(readback,indent=2)+'\n')
print('Apple review:',readback['review']['data']['attributes']['state'],'version:',readback['version']['data']['attributes']['appStoreState'])
