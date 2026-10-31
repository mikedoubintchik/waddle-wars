import copy, importlib.util, json, unittest
from pathlib import Path
P=Path(__file__).with_name('deploy-cache-host.py')
s=importlib.util.spec_from_file_location('deploy_cache_host',P);m=importlib.util.module_from_spec(s);s.loader.exec_module(m)
class GuardTests(unittest.TestCase):
 def baseline(self):
  p=m.A/'docs/review/analytics-release-20261024/disabled-backend-deployment.json'
  data=json.loads(p.read_text())['after_settings'];data=m.settings(data)
  next(b for b in data['bindings'] if b['name']=='ANALYTICS_ENABLED')['text']='true'
  return data
 def test_all_bindings_preserved_and_secrets_inherited(self):
  live=self.baseline();before=copy.deepcopy(live);meta=m.metadata(live);self.assertEqual(live,before)
  self.assertEqual({b['name'] for b in meta['bindings']},{b['name'] for b in live['bindings']})
  for b in live['bindings']:
   got=next(x for x in meta['bindings'] if x['name']==b['name'])
   if b['type']=='secret_text':self.assertEqual(got,{'name':b['name'],'type':'inherit'})
   else:
    expected=copy.deepcopy(b);expected.pop('database_id',None);self.assertEqual(got,expected)
 def test_unknown_setting_fails(self):
  live=self.baseline();live['new_option']=True
  with self.assertRaises(RuntimeError):m.metadata(live)
 def test_nondefault_setting_fails(self):
  live=self.baseline();live['placement']={'mode':'smart'}
  with self.assertRaises(RuntimeError):m.metadata(live)
 def test_flag_change_fails(self):
  live=self.baseline();next(b for b in live['bindings'] if b['name']=='ANALYTICS_ENABLED')['text']='false'
  with self.assertRaises(RuntimeError):m.metadata(live)
 def test_d1_alias_mismatch_fails(self):
  live=self.baseline();next(b for b in live['bindings'] if b['type']=='d1')['database_id']='wrong'
  with self.assertRaises(RuntimeError):m.metadata(live)
 def test_source_parity_matches_reviewed_cache_only_diff(self):
  old=m.source_map_sources((m.A/'build/analytics-backend-config/web-bundle/worker.js.map').read_bytes())['worker.js'];new=(m.A/'web-host/src/worker.js').read_text()
  self.assertEqual(m.outside_cache_policy(old),m.outside_cache_policy(new))
  self.assertNotEqual(m.outside_cache_policy(old),m.outside_cache_policy(new+'\nside_effect()'))
 def test_map_normalizes_only_representation_metadata(self):
  old=json.loads((m.A/'build/analytics-backend-config/web-bundle/worker.js.map').read_bytes());new=copy.deepcopy(old);new.pop('sourceRoot',None);new.update(file='',sourcesRoot=None)
  self.assertEqual(m.map_core(json.dumps(old)),m.map_core(json.dumps(new)))
if __name__=='__main__':unittest.main()
