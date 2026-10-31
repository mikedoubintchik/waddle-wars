from pathlib import Path
import subprocess,json,hashlib
P=Path('/Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/qa_shots/guest-leaderboard-20261024/native12-store-media/preview52')
f=P/'waddle-wars-app-preview52-tv.mp4'
cmd=['/opt/homebrew/bin/ffmpeg','-nostdin','-v','error','-n','-ss','15','-i',str(P/'portrait-gameplay-source.avi'),'-t','16','-vf','scale=in_range=pc:out_range=tv,setsar=1,format=yuv420p','-c:v','libx264','-profile:v','high','-level','4.0','-pix_fmt','yuv420p','-color_range','tv','-crf','19','-r','30','-c:a','aac','-b:a','192k','-ar','48000','-ac','2','-movflags','+faststart',str(f)]
subprocess.run(cmd,check=True)
i=json.loads(subprocess.check_output(['/opt/homebrew/bin/ffprobe','-v','error','-show_streams','-show_format','-of','json',str(f)]));v=next(x for x in i['streams'] if x['codec_type']=='video');a=next(x for x in i['streams'] if x['codec_type']=='audio')
assert (v['width'],v['height'],v['codec_name'],v['pix_fmt'],v['r_frame_rate'])==(886,1920,'h264','yuv420p','30/1')
assert a['codec_name']=='aac' and a['sample_rate']=='48000' and a['channels']==2 and 15.9<float(i['format']['duration'])<16.2
subprocess.run(['/opt/homebrew/bin/ffmpeg','-nostdin','-v','error','-i',str(f),'-f','null','-'],check=True)
subprocess.run(['/opt/homebrew/bin/ffmpeg','-nostdin','-v','error','-n','-ss','2','-i',str(f),'-vf','fps=1/5,scale=443:960,tile=3x1','-frames:v','1',str(P/'review.png')],check=True)
(P/'receipt.json').write_text(json.dumps({'state':'format_and_full_decode_verified','file':str(f),'sha256':hashlib.sha256(f.read_bytes()).hexdigest(),'dimensions':[886,1920],'seconds':float(i['format']['duration']),'source':'Actual frozen build52 Godot gameplay; autopilot input; not physical-device footage','correction':'Original encoder retained full-range flag; explicit range conversion corrects format without recapture'},indent=2)+'\n')
print('Preview encoded and verified')
