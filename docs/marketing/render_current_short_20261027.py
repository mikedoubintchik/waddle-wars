import json,hashlib,subprocess,os
from pathlib import Path
p=Path('/Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/qa_shots/guest-leaderboard-20261024/marketing-daily-20261027');s=json.load(open(Path.home()/'Library/Application Support/WaddleWarsBuildRetention/state.json'));assert s['status']=='building' and s['batch_id']=='marketing-daily-20261027';os.kill(s['pid'],0)
r=json.load(open(p/'current-run/reconciled-timing.json'));sel=r[2413:2810];lines=[];duration=0;gaps=[]
for i,x in enumerate(sel):
 dt=r[2413+i+1]['timestamp']-x['timestamp']
 if dt>.3 or dt<=0:gaps.append({'file':x['file'],'gap':dt});dt=1/60
 duration+=dt;lines.extend(["file '"+str(p/'current-run'/x['file'])+"'",f'duration {dt:.8f}'])
lines.append("file '"+str(p/'current-run'/sel[-1]['file'])+"'");(p/'short-concat.txt').write_text('\n'.join(lines)+'\n')
ff='/opt/homebrew/bin/ffmpeg';out=p/'The-seal-got-me.mp4';audio='/Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/assets/audio/music_race.ogg'
subprocess.run([ff,'-v','error','-y','-f','concat','-safe','0','-i',str(p/'short-concat.txt'),'-stream_loop','-1','-i',audio,'-vf','fps=30,setsar=1','-c:v','libx264','-crf','18','-preset','fast','-pix_fmt','yuv420p','-af',f'volume=0.65,afade=t=in:d=0.15,afade=t=out:st={duration-.5}:d=0.5','-c:a','aac','-t',str(duration),'-movflags','+faststart',str(out)],check=True)
subprocess.run([ff,'-v','error','-i',str(out),'-f','null','-'],check=True)
subprocess.run([ff,'-v','error','-y','-i',str(out),'-vf','fps=2,scale=135:240,tile=6x4','-frames:v','1',str(p/'short-review.jpg')],check=True)
rec={'asset_id':'current-20261027-seal-catch','path':str(out),'sha256':hashlib.sha256(out.read_bytes()).hexdigest(),'source_build':'web-20261027-8fb12e45f2ee','duration_seconds':duration,'source_frames':[2413,2810],'gaps_hard_cut':gaps,'audio':'Game music added; not live recorded audio.','claim':'Actual crossing-seal collision and avalanche catch; no escape or record claim.','status':'decode_verified_visual_pending'};(p/'short-receipt.json').write_text(json.dumps(rec,indent=2)+'\n');print(json.dumps(rec))
manifest=[{'file':x['file'],'timestamp':x['timestamp'],'sha256':hashlib.sha256((p/'current-run'/x['file']).read_bytes()).hexdigest()} for x in r];(p/'originals-manifest.json').write_text(json.dumps(manifest,indent=2)+'\n')
