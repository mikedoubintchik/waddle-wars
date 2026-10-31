#!/usr/bin/env python3
"""Edit fresh recorded frames under the active marketing-video-set storage batch."""
import json, subprocess, hashlib, os
from pathlib import Path
ROOT=Path('/Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/qa_shots/guest-leaderboard-20261024/marketing-video-set')
STATE=Path.home()/'Library/Application Support/WaddleWarsBuildRetention/state.json'
s=json.loads(STATE.read_text()); assert s['status']=='building' and s['batch_id']=='marketing-video-set-20261026'; os.kill(s['pid'],0)
FF='/opt/homebrew/bin/ffmpeg'; FP='/opt/homebrew/bin/ffprobe'
FONT='/Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/assets/fonts/LilitaOne-Regular.ttf'
AUDIO=Path('/Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/assets/audio')
OUT=ROOT/'finished';OUT.mkdir(exist_ok=True)
PARTS=ROOT/'edit-parts';PARTS.mkdir(exist_ok=True)
# Each tuple: actual take, first frame, exclusive end frame, caption, optional replay speed.
def p(t,a,b,c='',speed=1):return (t,a,b,c,speed)
recipes={
'01-Should-have-stayed-right':[p('daily-slide',1320,1560,'I should have stayed right.'),p('daily-slide',1560,1810),p('daily-slide',1560,1690,'Replay: yep. That lane.',1.6)],
'02-One-heart-left':[p('daily',1700,1880,'One heart left.'),p('daily',1882,2230),p('daily',2230,2400,'So close.')],
'03-Left-middle-or-right':[p('daily-slide',1380,1500,'Left, middle, or right?'),p('daily-slide',1500,1501,'Pick a lane.',120),p('daily-slide',1501,1810,'I picked badly.')],
'04-Finally-got-it':[p('daily',1940,2180,'Too late.'),p('daily-third',1770,1990,'Still too late.'),p('daily-slide',1990,2300,'Finally.')],
'05-No-fish-challenge':[p('daily-clean',30,270,'Do not collect any fish.'),p('daily-clean',270,450,'Well, that was quick.')],
'06-That-slide':[p('daily-slide',2030,2280,'That slide though.'),p('daily-slide',2120,2250,'Slow replay',1.8)],
'07-703-metres':[p('run02',630,960,'703 metres. Then this.'),p('run02',970,1080,'One more run?')],
'08-Getting-ready':[p('menu',275,362,'Getting ready to cause trouble.'),p('menu',390,514),p('menu',540,663),p('menu',680,750,'This one.'),p('daily-slide',30,300)],
'09-One-more-mission':[p('menu',870,993,'One more mission.'),p('run03',600,825),p('run03',828,1150,'Board complete. +35 fish. +120 XP.')],
'10-Todays-trail':[p('daily',0,88,'Today\u2019s trail.'),p('daily',650,1050),p('daily',1882,2230),p('daily',2230,2400,'558 metres. Try again?' )],
'11-Title-to-trouble':[p('daily',100,200),p('menu',0,150,'Looks peaceful.'),p('daily-slide',1320,1810,'Give it a minute.')],
'12-Beat-the-last-run':[p('daily-retry',1710,1830,'Last run: 1,849.'),p('daily-third',1150,1570,'One more try.'),p('daily-third',1900,2037,'2,133. A little better.')],
'Trailer-portrait':[p('daily-slide',2090,2270),p('daily',110,170),p('menu',30,120),p('menu',390,510,'Pick your penguin.'),p('menu',540,650),p('daily-slide',120,360),p('daily',760,940),p('run03',720,825,'One more mission.'),p('daily',0,87,'A new daily trail.'),p('daily-slide',1810,2300,'Stay ahead of the avalanche.')],
'Trailer-landscape':[p('landscape-run',750,900),p('landscape-run',30,75),p('landscape-menu',0,140),p('landscape-menu',280,430,'Pick your penguin.'),p('landscape-menu',440,520),p('landscape-run',530,740),p('landscape-menu',570,637,'One more mission.'),p('landscape-run',950,1355,'Stay ahead of the avalanche.')]
}
records=[]
for title,parts in recipes.items():
 landscape=title.endswith('landscape'); w,h=(1280,720) if landscape else (540,960); fs=40 if landscape else 29
 rendered=[]; edits=[]
 for ix,(take,a,b,caption,speed) in enumerate(parts):
  rows=[json.loads(l) for l in (ROOT/take/'timing.ndjson').read_text().splitlines()]; sel=rows[a:b]; assert sel
  lines=[];duration=0
  for k,row in enumerate(sel):
   dt=(rows[a+k+1]['timestamp']-row['timestamp']) if a+k+1<len(rows) else 1/60
   if dt>.3: dt=1/60 # Explicit hard cut across recording gaps; no time stretching.
   dt*=speed;duration+=dt
   lines.extend(["file '"+str(ROOT/take/row['file'])+"'",f'duration {dt:.8f}'])
  lines.append("file '"+str(ROOT/take/sel[-1]['file'])+"'")
  base=PARTS/f'{title}-{ix:02}'; concat=base.with_suffix('.txt');concat.write_text('\n'.join(lines)+'\n');textfile=base.with_suffix('.caption');textfile.write_text(caption)
  vf=f'fps=30,scale={w}:{h},setsar=1'
  if caption: vf+=f",drawtext=fontfile={FONT}:textfile={textfile}:fontsize={fs}:fontcolor=white:box=1:boxcolor=0x102b43@0.88:boxborderw=12:x=(w-text_w)/2:y={h-145 if landscape else (740 if caption in ['So close.','Too late.','Still too late.','Last run: 1,849.','2,133. A little better.','558 metres. Try again?' ,'One more run?'] else 235)}"
  target=base.with_suffix('.mp4')
  subprocess.run([FF,'-v','error','-y','-f','concat','-safe','0','-i',str(concat),'-vf',vf,'-an','-c:v','libx264','-preset','fast','-crf','18','-pix_fmt','yuv420p','-t',str(duration),str(target)],check=True)
  rendered.append(target);edits.append({'take':take,'frames':[a,b],'caption':caption,'speed_multiplier':speed,'duration':duration})
 if title.startswith('Trailer'):
  target=PARTS/(title+'-card.mp4')
  background=ROOT/('landscape-menu' if landscape else 'menu')/'000030.jpg'
  vfcard='drawbox=x=0:y=0:w=iw:h=ih:color=0x102b43@0.68:t=fill'
  lines=[('WADDLE WARS',70 if landscape else 58,180),('Penguin Panic',40 if landscape else 35,270),('Play now',44,430 if landscape else 650),('play.waddlewars.io',32,495 if landscape else 720),('iPhone / iPad   Android   Browser',26 if landscape else 24,555 if landscape else 800)]
  for li,(line,size,y) in enumerate(lines):
   tf=PARTS/(title+f'-card-{li}.txt');tf.write_text(line)
   vfcard+=f',drawtext=fontfile={FONT}:textfile={tf}:fontsize={size}:fontcolor=0xfff5dd:x=(w-text_w)/2:y={y}'
  subprocess.run([FF,'-v','error','-y','-loop','1','-i',str(background),'-t','3.5','-vf',vfcard,'-r','30','-c:v','libx264','-pix_fmt','yuv420p',str(target)],check=True);rendered.append(target)
 join=PARTS/(title+'-join.txt');join.write_text(''.join("file '"+str(x)+"'\n" for x in rendered));target=OUT/(title+'.mp4')
 duration=sum(float(json.loads(subprocess.check_output([FP,'-v','error','-show_entries','format=duration','-of','json',str(x)]))['format']['duration']) for x in rendered)
 audio=AUDIO/('music_title.ogg' if title.startswith(('08','11')) else 'music_race.ogg')
 subprocess.run([FF,'-v','error','-y','-f','concat','-safe','0','-i',str(join),'-stream_loop','-1','-i',str(audio),'-map','0:v','-map','1:a','-c:v','copy','-af',f'volume=0.65,afade=t=in:d=0.15,afade=t=out:st={duration-.6}:d=0.6','-c:a','aac','-b:a','160k','-t',str(duration),'-movflags','+faststart',str(target)],check=True)
 subprocess.run([FF,'-v','error','-i',str(target),'-f','null','-'],check=True)
 subprocess.run([FF,'-v','error','-y','-i',str(target),'-vf',f'fps=1,scale={240 if landscape else 135}:{135 if landscape else 240},tile=6x6','-frames:v','1',str(OUT/(title+'-review.jpg'))],check=True)
 record={'title':title,'path':str(target),'duration_seconds':duration,'sha256':hashlib.sha256(target.read_bytes()).hexdigest(),'parts':edits,'music':str(audio),'audio_note':'Edited soundtrack from game music; screencast has no live audio.','status':'rendered_decode_verified_visual_review_pending'};records.append(record);(OUT/'manifest.json').write_text(json.dumps(records,indent=2)+'\n');print(title,round(duration,2),flush=True)
