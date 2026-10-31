from http.server import ThreadingHTTPServer, SimpleHTTPRequestHandler
from pathlib import Path
import json
root=Path('/Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/build/guest-leaderboard-release-r2/run-loading/candidate')
identity=json.loads((root/'candidate-artifacts.json').read_text())['build_id']
class Handler(SimpleHTTPRequestHandler):
 def __init__(self,*args,**kwargs):super().__init__(*args,directory=str(root/'build'),**kwargs)
 def translate_path(self,path):
  prefix='/releases/'+identity+'/'
  if path.startswith(prefix):path='/'+path[len(prefix):]
  return super().translate_path(path)
 def end_headers(self):
  self.send_header('Cache-Control','no-store')
  super().end_headers()
ThreadingHTTPServer(('127.0.0.1',8771),Handler).serve_forever()
