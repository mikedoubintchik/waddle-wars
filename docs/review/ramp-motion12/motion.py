from pathlib import Path
from PIL import Image
import json
O=Path('/Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/qa_shots/guest-leaderboard-20261024/ramp-motion12')
for key in ['ramp']:
 rows=json.loads((O/'motion'/key/'frames.json').read_text())
 frames=[Image.open(O/'motion'/key/r['file']).crop((650,310,950,570)).resize((600,520)) for r in rows]
 durations=[max(40,min(1000,rows[i+1]['timestamp_ms']-r['timestamp_ms'])) if i+1<len(rows) else 200 for i,r in enumerate(rows)]
 frames[0].save(O/'motion'/(key+'.gif'),save_all=True,append_images=frames[1:],duration=durations,loop=0,optimize=False)
 print(key,len(frames),sum(durations))

