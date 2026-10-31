from pathlib import Path
import subprocess,json
p=Path('/Users/ninja/Fun/waddle-wars/qa_shots/marketing-pilot/next-clips/finished');font='/Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/assets/fonts/LilitaOne-Regular.ttf';body='/Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/assets/fonts/AtkinsonHyperlegibleNext-wght.ttf'
for name,src,trim,hook,end in [('One-more-fish','fish',10.067,'Fish first. Thinking later.','WADDLE WARS'),('This-route-cost-two-hearts','survival',None,'This route looked safer...','WADDLE WARS')]:
 (p/(name+'-hook.txt')).write_text(hook);(p/'end-title.txt').write_text(end);(p/'end-subtitle.txt').write_text('Penguin Panic');(p/'end-platforms.txt').write_text('iPhone / iPad  •  Android  •  Browser');(p/'end-url.txt').write_text('play.waddlewars.io')
 video=f'[0:v]'+(f'trim=duration={trim},setpts=PTS-STARTPTS,' if trim else '')+f"drawtext=fontfile='{font}':textfile='{p/(name+'-hook.txt')}':fontsize=30:fontcolor=0xfff5df:borderw=3:bordercolor=0x153047:x=(w-tw)/2:y=235:enable='lt(t,2.6)',setsar=1[v];"
 card=f"[1:v]drawtext=fontfile='{font}':textfile='{p/'end-title.txt'}':fontsize=54:fontcolor=0xfff5df:x=(w-tw)/2:y=360,drawtext=fontfile='{font}':textfile='{p/'end-subtitle.txt'}':fontsize=38:fontcolor=0xffd268:x=(w-tw)/2:y=425,drawtext=fontfile='{body}':textfile='{p/'end-platforms.txt'}':fontsize=22:fontcolor=0xfff5df:x=(w-tw)/2:y=510,drawtext=fontfile='{font}':textfile='{p/'end-url.txt'}':fontsize=30:fontcolor=0xfff5df:x=(w-tw)/2:y=560,setsar=1[c];[v][c]concat=n=2:v=1:a=0[out]"
 (p/(name+'-filter.txt')).write_text(video+card)
 subprocess.run(['/opt/homebrew/bin/ffmpeg','-hide_banner','-loglevel','error','-i',str(p/(src+'.mp4')),'-f','lavfi','-i','color=c=0x153047:s=540x960:r=30:d=2','-filter_complex_script',str(p/(name+'-filter.txt')),'-map','[out]','-an','-c:v','libx264','-crf','18','-pix_fmt','yuv420p','-movflags','+faststart',str(p/(name+'.mp4'))],check=True)
 subprocess.run(['/opt/homebrew/bin/ffmpeg','-hide_banner','-loglevel','error','-i',str(p/(name+'.mp4')),'-vf','fps=1,scale=180:320,tile=7x3','-frames:v','1',str(p/(name+'-review.jpg'))],check=True)
 print(name,flush=True)
