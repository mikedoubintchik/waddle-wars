"""Render bounded utility-screen design targets from approved Waddle Wars art.

Outputs are code-native design references, never game/browser/device captures.
The Kit reads the immutable accepted export so ongoing runtime edits cannot be
misrepresented as validated design-system source.
"""
from __future__ import annotations

import argparse
import hashlib
import io
import json
import re
import subprocess
from pathlib import Path

from PIL import Image, ImageDraw, ImageOps

from kit import Kit, DesignError


def digest(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


class ReferenceBuilder:
    def __init__(self, root: Path, source_root: Path, manifest: Path, output: Path):
        self.root, self.source_root, self.output = root, source_root, output
        self.kit = Kit(source_root, manifest)
        self.sources: dict[str, str] = {}
        self.generated: dict[str, dict] = {}
        self.output.mkdir(parents=True, exist_ok=True)
        self.W, self.H = 360, 780
        self.ivory = self.kit.color('ivory')
        self.ink = self.kit.color('ink')
        self.blue = self.kit.color('blue')
        self.coral = self.kit.color('coral')
        self.inset = self.kit.color('inset')
        self.radius = round(self.kit.values['radius_row'])
        self._icons: dict[str,Image.Image] = {}

    def native_art(self, rel: str) -> Image.Image:
        path = self.source_root / rel
        if not path.is_file():
            raise DesignError(f'Missing accepted art: {rel}')
        self.sources[rel] = digest(path)
        with Image.open(path) as image:
            return image.convert('RGBA')

    def backdrop(self, rel: str) -> Image.Image:
        art = self.native_art(rel)
        return ImageOps.fit(art, (self.W, self.H), method=Image.Resampling.LANCZOS)

    def paste(self, canvas: Image.Image, art: Image.Image, box: tuple[int,int,int,int], trim: bool = False) -> None:
        if trim:
            bounds = art.getchannel('A').getbbox()
            if bounds: art = art.crop(bounds)
        x0,y0,x1,y1=box
        size=(x1-x0,y1-y0)
        fitted=ImageOps.contain(art,size,Image.Resampling.LANCZOS)
        canvas.alpha_composite(fitted,(x0+(size[0]-fitted.width)//2,y0+(size[1]-fitted.height)//2))

    def title(self, canvas: Image.Image, rel: str, box: tuple[int,int,int,int]) -> None:
        self.paste(canvas,self.native_art(rel),box,trim=True)

    def setting_icon(self, canvas: Image.Image, key: str, box: tuple[int,int,int,int]) -> None:
        if key not in self._icons:
            source_path='scripts/ui/settings_premium.gd'
            utility_path='scripts/ui/utility_reference_art.gd'
            atlas_keys={'camera':(42,463,367,370),'flash':(450,454,350,382),
                        'eye':(835,510,408,312),'privacy':(52,845,340,372),
                        'delete':(479,856,308,356)}
            if key in atlas_keys:
                atlas=self.native_art('assets/art/ui/menu/settings_account_reference_atlas_v2.webp')
                x,y,w,h=atlas_keys[key]
                image=atlas.crop((x,y,x+w,y+h))
            else:
                body=None
                for path in (source_path,utility_path):
                    source=self.source_root/path
                    self.sources[path]=digest(source)
                    patterns=dict(re.findall(r'"([a-z_]+)":\s*\'([^\']+)\'',source.read_text()))
                    if key in patterns and patterns[key].startswith('<'):
                        body=patterns[key];break
                if body is None: raise DesignError(f'Missing shipped icon source: {key}')
                svg=('<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64" viewBox="0 0 64 64">'
                     '<g fill="#173c60">'+body+'</g></svg>').encode()
                rendered=subprocess.run(['magick','-background','none','svg:-','png:-'],input=svg,
                                        capture_output=True,check=True).stdout
                image=Image.open(io.BytesIO(rendered)).convert('RGBA')
            bounds=image.getchannel('A').getbbox()
            if bounds:image=image.crop(bounds)
            self._icons[key]=image
        self.paste(canvas,self._icons[key],box)

    def text(self, canvas: Image.Image, label: str, box: tuple[int,int,int,int], role: str,
             size: int, align: str='left') -> None:
        self.kit.draw_text(canvas,label,box,role,size,align=align,valign='center')

    def wrapped(self, canvas: Image.Image, label: str, box: tuple[int,int,int,int], role: str,
                size: int, align: str='left') -> None:
        # Explicit line breaks at authored width. No automatic shrinking.
        spec=self.kit.manifest['roles'][role]
        font=self.kit.font(spec['font'],size)
        d=ImageDraw.Draw(canvas)
        words=label.split(); lines=[]; line=''
        for word in words:
            attempt=(line+' '+word).strip()
            if d.textbbox((0,0),attempt,font=font)[2] <= box[2]-box[0]: line=attempt
            else:
                if not line: raise DesignError(f'Word too wide: {word}')
                lines.append(line);line=word
        if line:lines.append(line)
        self.text(canvas,'\n'.join(lines),box,role,size,align)

    def bg_title(self, canvas: Image.Image, kind: str) -> None:
        if kind=='settings':
            self.paste(canvas,self.kit.asset('settings_title'),(75,52,294,115),trim=True)
        elif kind=='controls':
            self.title(canvas,'assets/art/ui/menu/controls_title_v1.webp',(66,62,294,126))
        elif kind=='feedback':
            self.title(canvas,'assets/art/ui/menu/feedback_title_v3.webp',(68,73,292,137))

    def back_icon(self, canvas: Image.Image) -> None:
        self.kit.painted_card(canvas,(10,58,59,108),'secondary_action')
        d=ImageDraw.Draw(canvas)
        d.line([(38,72),(25,83),(38,94)],fill=self.ink,width=5,joint='curve')

    def action(self, canvas: Image.Image, box: tuple[int,int,int,int], label: str,
               primary: bool=True, text_size: int=25) -> None:
        asset='primary_action' if primary else 'secondary_action'
        self.kit.painted_card(canvas,box,asset)
        # Painted coral's white-label contrast is strongest in its lower center.
        x0,y0,x1,y1=box
        inset=12 if primary else 9
        self.text(canvas,label,(x0+inset,y0+13,x1-inset,y1-6),
                  'primary_action' if primary else 'secondary_action',max(text_size,26 if primary else 24),'center')

    def row(self, canvas: Image.Image, y: int, label: str, detail: str='',
            state: str='', height: int=43) -> None:
        d=ImageDraw.Draw(canvas)
        d.rounded_rectangle((24,y,336,y+height),radius=self.radius,fill=self.ivory,outline=(215,211,200,255),width=1)
        label_box=(37,y+4,190 if state and state not in ('ON','OFF') else 233 if state else 321,y+height-4)
        self.wrapped(canvas,label,label_box,'instruction',18)
        if state:
            if state in ('ON','OFF'):
                face=self.coral if state=='ON' else self.inset
                d.rounded_rectangle((272,y+9,323,y+height-9),radius=14,fill=face)
                d.ellipse((298 if state=='ON' else 274,y+10,321 if state=='ON' else 297,y+height-10),fill=self.ivory)
            else:
                self.text(canvas,state,(191,y+5,322,y+height-5),'caption',16,'right')
        if detail:
            self.wrapped(canvas,detail,(37,y+height+2,326,y+height+49),'body',18)

    def slider_row(self, canvas: Image.Image, y: int, label: str, value: str, fraction: float,
                   height: int = 43) -> None:
        d=ImageDraw.Draw(canvas)
        d.rounded_rectangle((24,y,336,y+height),radius=self.radius,fill=self.ivory,outline=(215,211,200,255),width=1)
        self.text(canvas,label,(37,y+3,186,y+height-3),'instruction',18)
        cy=y+height//2
        d.rounded_rectangle((195,cy-3,270,cy+3),radius=3,fill=(209,207,199,255))
        d.rounded_rectangle((195,cy-3,195+round(75*fraction),cy+3),radius=3,fill=self.coral)
        knob=195+round(75*fraction)
        d.ellipse((knob-10,cy-10,knob+10,cy+10),fill=self.ivory,outline=(192,190,182,255),width=1)
        self.text(canvas,value,(276,y+4,327,y+height-4),'caption',16,'right')

    def segmented_row(self, canvas: Image.Image, y: int, label: str,
                      options: tuple[str,...], selected: str, height: int=43) -> None:
        d=ImageDraw.Draw(canvas)
        d.rounded_rectangle((24,y,336,y+height),radius=self.radius,fill=self.ivory,outline=(215,211,200,255),width=1)
        self.text(canvas,label,(37,y+3,170,y+height-3),'instruction',18)
        x0,x1=191,327
        step=(x1-x0)/len(options)
        d.rounded_rectangle((x0,y+6,x1,y+height-6),radius=10,fill=self.inset)
        for i,option in enumerate(options):
            a,b=round(x0+i*step),round(x0+(i+1)*step)
            if option==selected:
                d.rounded_rectangle((a,y+6,b,y+height-6),radius=9,fill=self.coral)
            font=self.kit.font('display',16)
            bounds=d.textbbox((0,0),option,font=font)
            d.text(((a+b-bounds[2])/2,y+(height-(bounds[3]-bounds[1]))/2-bounds[1]),
                   option,font=font,fill=self.ivory if option==selected else self.ink)

    def choice_row(self, canvas: Image.Image, y: int, label: str,
                   options: tuple[str,...], selected: str, height: int=49) -> None:
        d=ImageDraw.Draw(canvas)
        d.rounded_rectangle((24,y,336,y+height),radius=self.radius,fill=self.ivory,outline=(215,211,200,255),width=1)
        icon={'QUALITY PRESET':'hud','SHADOWS':'sun','PARTICLES':'particles',
              'ANTI-ALIASING':'aliasing','FRAME-RATE LIMIT':'gauge',
              'TOUCH CONTROLS':'touch'}.get(label)
        if icon:self.setting_icon(canvas,icon,(36,y+8,68,y+height-7))
        self.text(canvas,label,(81,y+1,326,y+23),'instruction',18)
        x0,x1=81,326
        step=(x1-x0)/len(options)
        d.rounded_rectangle((x0,y+23,x1,y+height-4),radius=7,fill=self.inset)
        font=self.kit.font('display',11 if len(options)>=4 else 14)
        for i,option in enumerate(options):
            a,b=round(x0+i*step),round(x0+(i+1)*step)
            if option==selected:
                d.rounded_rectangle((a,y+23,b,y+height-4),radius=7,fill=self.coral)
            bounds=d.textbbox((0,0),option,font=font)
            d.text(((a+b-bounds[2])/2,y+24+(height-28-(bounds[3]-bounds[1]))/2-bounds[1]),
                   option,font=font,fill=self.ivory if option==selected else self.ink)

    def settings_frame(self, tab: str, title: str) -> Image.Image:
        c=self.backdrop('assets/art/ui/menu/settings_cabin_blank_v2.webp')
        self.bg_title(c,'settings');self.back_icon(c)
        tabs=[('CONTROLS','settings_gameplay'),('COMFORT','settings_accessibility'),
              ('SOUND','settings_audio'),('ACCOUNT','settings_online'),('GRAPHICS','settings_display')]
        boxes=[(24,124,121,160),(132,124,230,160),(240,124,337,160),
               (77,168,174,204),(185,168,283,204)]
        icon_atlas=self.native_art('assets/art/ui/menu/settings_category_icons_v1.webp')
        icon_rects=[(24,205,450,370),(493,205,384,350),(908,207,376,364),
                    (1355,195,337,373),(1762,211,380,358)]
        for index,((label,key),box) in enumerate(zip(tabs,boxes)):
            self.kit.painted_card(c,box,'primary_action' if key==tab else 'secondary_action')
            face=self.ivory if key==tab else self.ink
            x,y,w,h=icon_rects[index]
            icon=icon_atlas.crop((x,y,x+w,y+h))
            bounds=icon.getchannel('A').getbbox()
            if bounds: icon=icon.crop(bounds)
            icon=ImageOps.contain(icon,(20,20),Image.Resampling.LANCZOS)
            if key==tab:
                pale=Image.new('RGBA',icon.size,self.ivory);pale.putalpha(icon.getchannel('A'));icon=pale
            c.alpha_composite(icon,(box[0]+6,box[1]+8))
            font=self.kit.font('display',14)
            d=ImageDraw.Draw(c);bb=d.textbbox((0,0),label,font=font)
            d.text((box[0]+27, (box[1]+box[3]-(bb[3]-bb[1]))/2-bb[1]),label,font=font,fill=face)
        self.kit.painted_card(c,(12,225,348,759),'snow_card')
        if tab!='settings_online':
            if tab=='settings_gameplay':
                hero=self.native_art('assets/art/ui/menu/settings_controls_header_v6.webp')
            else:
                hero=self.native_art('assets/art/ui/menu/settings_account_reference_atlas_v2.webp').crop((0,35,432,450))
            self.paste(c,hero,(270,245,333,291),trim=True)
        self.text(c,title,(36,259,322,301),'value',31)
        return c

    def settings(self, tab: str) -> Image.Image:
        title={'settings_accessibility':'COMFORT','settings_gameplay':'CONTROLS','settings_audio':'SOUND',
               'settings_display':'GRAPHICS','settings_online':'ACCOUNT'}[tab]
        c=self.settings_frame(tab,title)
        if tab=='settings_accessibility':
            self.segmented_row(c,313,'CAMERA SHAKE',('FULL','LOW','OFF'),'FULL',42)
            for i,(name,value) in enumerate([('REDUCE FLASHING','OFF'),
                  ('HIGH CONTRAST PICKUPS','OFF'),('COLORBLIND CUES','OFF'),
                  ('AUDIO VISUAL CUES','OFF'),('PAUSE ON DISCONNECT','ON')]):
                self.row(c,358+i*45,name,state=value,height=42)
            self.slider_row(c,583,'HUD SCALE','100%',0.50,42)
            self.slider_row(c,628,'UI SCALE','100%',0.50,42)
        elif tab=='settings_audio':
            for i,(name,value,frac) in enumerate([('MASTER VOLUME','90%',0.9),
                 ('MUSIC VOLUME','80%',0.8),('EFFECTS VOLUME','90%',0.9)]):
                self.slider_row(c,320+i*58,name,value,frac,51)
            self.row(c,494,'MUTE ALL',state='OFF',height=51)
            self.row(c,552,'MUTE WHEN UNFOCUSED',state='ON',height=51)
        elif tab=='settings_display':
            rows=[('QUALITY PRESET',('LOW','MEDIUM','HIGH'),'HIGH'),
                  ('SHADOWS',('OFF','LOW','MEDIUM','HIGH'),'HIGH'),
                  ('PARTICLES',('LOW','MEDIUM','HIGH'),'HIGH'),
                  ('ANTI-ALIASING',('OFF','2x','4x'),'4x'),
                  ('FRAME-RATE LIMIT',('UNCAPPED','30','60','120'),'UNCAPPED')]
            for i,(name,options,value) in enumerate(rows):
                self.choice_row(c,312+i*54,name,options,value,49)
            self.row(c,582,'V-SYNC',state='ON',height=49)
        elif tab=='settings_gameplay':
            self.row(c,311,'OPENING RUN GUIDANCE',state='ON',height=46)
            self.wrapped(c,'Optional lane, jump and slide hints during your opening runs.',(35,363,322,414),'body',18)
            self.row(c,415,'VIBRATION',state='ON',height=44)
            self.choice_row(c,463,'TOUCH CONTROLS',('AUTO','ON','OFF'),'AUTO',44)
            self.wrapped(c,'Auto enables swipes and tap-to-jump. Swipe down or press Slide for a short timed slide.',(35,511,322,590),'body',18)
            d=ImageDraw.Draw(c)
            d.rounded_rectangle((24,592,336,637),radius=self.radius,fill=self.ivory,outline=(215,211,200,255),width=1)
            self.text(c,'GAMEPAD DEADZONE',(37,594,322,616),'instruction',18)
            d.rounded_rectangle((119,623,260,629),radius=3,fill=(209,207,199,255))
            d.rounded_rectangle((119,623,157,629),radius=3,fill=self.coral)
            d.ellipse((147,616,167,636),fill=self.ivory,outline=(192,190,182,255),width=1)
            self.text(c,'20%',(271,614,326,636),'caption',16,'right')
            self.kit.painted_card(c,(48,639,312,682),'secondary_action')
            key_label='KEY & GAMEPAD BINDINGS'
            font=self.kit.font('display',18);d=ImageDraw.Draw(c);bb=d.textbbox((0,0),key_label,font=font)
            d.text((180-bb[2]/2,660-(bb[3]-bb[1])/2-bb[1]),key_label,font=font,fill=self.ink)
        else:
            self.text(c,'Guest Explorer',(38,307,322,338),'value',22)
            self.wrapped(c,'Sign-in could not open. Please try again.',(38,341,322,381),'body',18)
            self.action(c,(45,383,317,428),'RETRY SIGN IN',True,26)
            self.text(c,'LEADERBOARD NAME',(35,432,321,457),'caption',16)
            self.action(c,(45,459,317,504),'CHANGE NAME',False,24)
            self.text(c,'PRIVACY & DATA',(35,508,321,532),'caption',16)
            self.text(c,'Account deletion is not enabled\nin this pre-release build.',(38,532,322,572),'body',18)
            # Disabled in this pre-release state; retain exact action copy.
            d=ImageDraw.Draw(c)
            d.rounded_rectangle((45,574,317,610),radius=self.radius,fill=(226,225,219,255),outline=(185,185,181,255),width=2)
            self.text(c,'DELETE ACCOUNT',(58,580,304,604),'instruction',18,'center')
            self.row(c,614,'PRIVACY POLICY',height=33)
            self.row(c,651,'SUPPORT WEBSITE',height=33)
        if tab!='settings_online':
            self.text(c,'Settings save automatically.',(36,687,324,708),'caption',16,'center')
            reset={'settings_accessibility':'RESET COMFORT','settings_gameplay':'RESET CONTROLS',
                   'settings_audio':'RESET SOUND','settings_display':'RESET GRAPHICS'}[tab]
            self.action(c,(70,710,290,752),reset,False,24)
        else:
            self.text(c,'Support: support@waddlewars.io',(34,688,326,706),'caption',16,'center')
            self.text(c,'Settings save automatically.',(34,708,326,726),'caption',16,'center')
        return c

    def controls(self) -> Image.Image:
        c=self.backdrop('assets/art/ui/menu/controls_background_v2.webp')
        self.bg_title(c,'controls');self.back_icon(c)
        self.kit.painted_card(c,(17,242,343,754),'snow_card')
        self.text(c,'SWIPE TO PLAY',(35,265,325,298),'value',25)
        rows=[('Change lanes','Swipe left or right','One swipe = one lane','gesture_both'),
              ('Jump','Swipe up','Or tap to jump','gesture_up'),
              ('Slide','Swipe down','A quick timed slide','gesture_down')]
        for i,(label,instruction,note,asset) in enumerate(rows):
            y=302+i*119
            self.kit.painted_card(c,(28,y,332,y+107),'snow_card')
            self.text(c,label,(45,y+26,320,y+51),'value',22)
            self.paste(c,self.kit.asset(asset),(47,y+54,105,y+99))
            self.text(c,instruction,(113,y+58,318,y+81),'instruction',18)
            self.text(c,note,(113,y+81,319,y+101),'caption',16)
        self.wrapped(c,'Tap the pause icon in the top corner.',(45,666,315,709),'body',18)
        self.action(c,(48,710,312,752),'BACK TO SETTINGS',False,24)
        return c

    def account_name(self) -> Image.Image:
        c=self.backdrop('assets/art/ui/menu/account_background_portrait_v1.webp')
        c.alpha_composite(Image.new('RGBA',c.size,(9,28,49,125)))
        d=ImageDraw.Draw(c)
        self.kit.painted_card(c,(12,195,348,585),'snow_card')
        self.text(c,'CHANGE NAME',(37,235,323,270),'value',29,'center')
        self.wrapped(c,'Choose your name in the game and on leaderboards. Your sign-in account stays the same.',(36,277,324,348),'body',18,'center')
        d.rounded_rectangle((29,358,331,417),radius=self.radius,fill=self.ivory,outline=self.inset,width=2)
        self.text(c,'Guest Explorer',(43,371,318,403),'body',20)
        self.wrapped(c,'2–20 letters, numbers, spaces, . _ or -',(29,425,332,466),'caption',16,'center')
        self.action(c,(30,476,330,530),'SAVE NAME',True,26)
        self.action(c,(40,534,320,583),'CANCEL',False,24)
        return c

    def signin(self) -> Image.Image:
        c=self.backdrop('assets/art/ui/menu/home_background_portrait_v1.webp')
        c.alpha_composite(Image.new('RGBA',c.size,(9,28,49,135)))
        self.kit.painted_card(c,(18,169,342,611),'snow_card')
        self.paste(c,self.native_art('assets/art/ui/menu/home_profile_icon_exact_v1.webp'),(140,145,220,229),trim=True)
        self.text(c,'KEEP YOUR',(42,228,318,264),'value',29,'center')
        self.text(c,'PROGRESS',(42,265,318,301),'value',29,'center')
        self.text(c,'Save your fish, outfits\nand achievements.\nSign in to back up your\nprogress online.',(42,304,318,408),'body',18,'center')
        self.text(c,'Clearing browser data can\nremove local saves.',(42,412,318,460),'caption',16,'center')
        self.action(c,(43,477,317,533),'SIGN IN TO SAVE',True,26)
        self.action(c,(62,549,298,597),'NOT NOW',False,24)
        return c

    def feedback(self) -> Image.Image:
        c=self.backdrop('assets/art/ui/menu/feedback_background_portrait_v3.webp')
        self.bg_title(c,'feedback');self.back_icon(c)
        self.kit.painted_card(c,(12,222,348,742),'snow_card')
        self.text(c,'HELP MAKE WADDLE\nWARS BETTER',(29,271,331,315),'instruction',20,'center')
        self.text(c,'Found a bug or have an idea?',(31,318,329,344),'body',18,'center')
        for label,x0,x1,active in [('BUG',25,120,True),('IDEA',131,225,False),('OTHER',236,334,False)]:
            self.kit.painted_card(c,(x0,348,x1,392),'primary_action' if active else 'secondary_action')
            ImageDraw.Draw(c).text((x0+22,359),label,font=self.kit.font('display',17),fill=self.ivory if active else self.ink)
        self.text(c,'YOUR MESSAGE',(28,396,327,418),'caption',16)
        d=ImageDraw.Draw(c)
        d.rounded_rectangle((25,423,335,487),radius=self.radius,fill=self.ivory,outline=self.inset,width=2)
        self.wrapped(c,'What happened, or what would you like to see?',(39,431,322,478),'body',18)
        self.text(c,'0 / 2,000',(252,489,326,511),'caption',16,'right')
        self.text(c,'EMAIL (OPTIONAL)',(28,514,326,536),'caption',16)
        d.rounded_rectangle((25,541,335,589),radius=self.radius,fill=self.ivory,outline=self.inset,width=2)
        self.text(c,'So we can reply to you',(38,549,320,578),'body',18)
        self.wrapped(c,'Your message will include the game version and platform.',(29,596,328,637),'caption',16)
        self.action(c,(25,646,335,698),'SEND FEEDBACK',True,26)
        return c

    def credits(self) -> Image.Image:
        c=self.backdrop('assets/art/ui/menu/credits_background_portrait_v1.webp')
        self.back_icon(c)
        journal=self.native_art('assets/art/ui/menu/credits_journal_v2.webp')
        bounds=journal.getchannel('A').getbbox()
        if bounds: journal=journal.crop(bounds)
        c.alpha_composite(journal.resize((290,441),Image.Resampling.LANCZOS),(35,212))
        self.title(c,'assets/art/ui/menu/credits_title_v4.webp',(91,239,269,285))
        # First viewport only: attribution continues inside the actual scrollable journal.
        sections=[(297,'MADE WITH CARE','Waddle Wars:\nPenguin Panic.\nSlide. Shove.\nSnack. Repeat.',(334,420)),
                  (422,'TEAM','Game design ·\nProgramming ·\nCourse design\nNinja Consulting',(450,535)),
                  (538,'ART & MUSIC','OpenAI ImageGen ·\nOriginal game audio\nGodot Engine · Blender',(566,629))]
        for y,heading,body,(top,bottom) in sections:
            self.text(c,heading,(70,y,290,y+26),'instruction',20,'center')
            self.text(c,body,(72,top,288,bottom),'body',18,'center')
        ImageDraw.Draw(c).rounded_rectangle((299,435,302,490),radius=2,fill=self.blue)
        self.action(c,(42,658,172,705),'LICENSES',False,24)
        self.action(c,(188,658,318,705),'PRIVACY',False,24)
        self.action(c,(31,713,329,768),'BACK',True,28)
        return c

    def desktop_controls(self) -> Image.Image:
        art=self.native_art('assets/art/ui/menu/controls_background_landscape_v3.webp')
        c=ImageOps.fit(art,(1280,720),method=Image.Resampling.LANCZOS)
        self.paste(c,self.native_art('assets/art/ui/menu/controls_title_v1.webp'),(442,27,838,116),trim=True)
        self.kit.painted_card(c,(258,128,1022,678),'snow_card')
        self.text(c,'KEYBOARD / GAMEPAD',(307,165,964,206),'value',31)
        rows=[('Change Lane Left','LEFT','Press once to move one lane left.'),
              ('Change Lane Right','RIGHT','Press once to move one lane right.'),
              ('Jump','UP','Jump over low hazards and gaps.'),
              ('Slide','DOWN','Press for a short timed slide. In the air: fall faster.'),
              ('Pause','ESC','Pause the run and open the menu.')]
        for i,(name,key,explain) in enumerate(rows):
            y=218+i*77
            ImageDraw.Draw(c).rounded_rectangle((297,y,982,y+70),radius=self.radius,fill=self.ivory)
            self.text(c,name,(315,y+8,612,y+36),'value',23)
            self.text(c,key,(838,y+9,961,y+39),'value',24,'center')
            self.text(c,explain,(315,y+37,820,y+65),'body',18)
        self.text(c,'Shown keys are examples; controls can be rebound.',(307,610,973,642),'caption',16,'center')
        return c

    def component_canvas(self, background: str, size: tuple[int,int]=(430,180)) -> Image.Image:
        return ImageOps.fit(self.native_art(background),size,method=Image.Resampling.LANCZOS)

    def component(self, name: str, canvas: Image.Image, route: str,
                  actual_crop: tuple[int,int,int,int], orientation: str='mobile') -> None:
        path=self.output/f'menu-{name}-{"430" if orientation=="mobile" else "desktop"}.png'
        canvas.convert('RGB').save(path,optimize=True)
        self.generated[path.name]={'sha256':digest(path),'size':list(canvas.size),
            'kind':'code-native component target, not runtime capture',
            'route':route,'orientation':orientation,'baseline_crop_hint_pixels':list(actual_crop),
            'full_reference':str(self.root/'qa_shots/daily-ice-heading-20261022/gallery/references'/f'{orientation}-{route}.png')}

    def menu_components(self) -> None:
        d=None
        c=self.component_canvas('assets/art/ui/menu/missions_background_portrait_v1.webp',(430,110))
        d=ImageDraw.Draw(c)
        d.rounded_rectangle((18,8,412,102),radius=18,fill=self.ivory,outline=self.inset,width=2)
        self.text(c,'1 / 3 goals complete · Board reward\n+25 fish · +120 XP',
                  (35,24,395,87),'progress',20,'center')
        self.component('missions-reward',c,'missions',(6,765,424,843))

        c=self.component_canvas('assets/art/ui/menu/leaderboard_background_portrait_v1.webp',(430,86))
        ImageDraw.Draw(c).rounded_rectangle((20,7,410,79),radius=18,fill=self.ivory,outline=self.inset,width=2)
        self.text(c,'Sign-in could not open.\nPlease try again.',(43,13,387,73),'instruction',20,'center')
        self.component('leaderboard-status',c,'leaderboard',(20,745,410,790))

        for name,label,button in [('empty','CHOOSE YOUR NEXT REWARD',None),
                           ('select','MAKE THIS YOUR NEXT GOAL','SAVE FOR'),
                           ('progress','SAVING FOR THIS\n71 FISH TO GO','CLEAR GOAL'),
                           ('named','SAVING FOR COZY BEANIE\n71 FISH TO GO',None)]:
            c=self.component_canvas('assets/art/ui/menu/home_background_portrait_v1.webp',(430,100))
            ImageDraw.Draw(c).rounded_rectangle((14,8,416,92),radius=18,fill=self.ivory,outline=self.inset,width=2)
            self.text(c,label,(34,20,277 if button else 396,78),'progress',20 if not button else 18)
            if button:
                ImageDraw.Draw(c).rounded_rectangle((284,25,402,75),radius=18,fill=self.inset,outline=self.blue,width=1)
                font=self.kit.font('display',18);d=ImageDraw.Draw(c);bb=d.textbbox((0,0),button,font=font)
                d.text((343-bb[2]/2,50-(bb[3]-bb[1])/2-bb[1]),button,font=font,fill=self.ink)
            self.component('wardrobe-status-'+name,c,'customize',(12,539,418,606))

        c=self.component_canvas('assets/art/ui/menu/shop_background_portrait_v3.webp', (430,230))
        ImageDraw.Draw(c).rounded_rectangle((15,22,415,209),radius=18,fill=self.ivory,outline=self.inset,width=2)
        self.text(c,'COZY EXPEDITION',(36,36,395,69),'value',25)
        self.text(c,'Cozy Beanie  ·  Red Scarf\nSnowflake Trail',(36,77,395,140),'progress',20)
        self.text(c,'YOUR FISH: 0',(36,160,395,197),'progress',20)
        self.component('shop-support',c,'cosmetic_shop',(16,633,415,758))

        c=self.component_canvas('assets/art/ui/menu/achievements_background_portrait_v1.webp', (430,220))
        ImageDraw.Draw(c).rounded_rectangle((16,22,414,198),radius=18,fill=self.ivory,outline=self.inset,width=2)
        self.text(c,'FISH FINDER · BRONZE',(35,40,394,76),'value',25)
        self.text(c,'Pick up 750 fish during runs.',(35,86,394,126),'progress',20)
        ImageDraw.Draw(c).rounded_rectangle((36,148,394,164),radius=8,fill=self.inset)
        self.text(c,'0 / 750 FISH',(35,169,394,192),'caption',16,'center')
        self.component('achievement-objective',c,'achievements',(17,589,414,711))

        for price in ('350','2,600'):
            c=self.component_canvas('assets/art/ui/menu/home_background_portrait_v1.webp',(200,90))
            ImageDraw.Draw(c).rounded_rectangle((9,18,191,72),radius=18,fill=self.blue,outline=self.ink,width=2)
            self.paste(c,self.kit.asset('fish'),(29,33,65,56),trim=True)
            self.text(c,price,(73,30,174,59),'primary_action',26,'center')
            self.component('wardrobe-price-'+price.replace(',',''),c,
                           'equipment_hat_beanie' if price=='350' else 'equipment_trail_rainbow',
                           (885,536,990,586),'desktop')

    def controls_copy_specimen(self) -> None:
        c=self.component_canvas('assets/art/ui/menu/controls_background_landscape_v3.webp',(628,110))
        self.kit.painted_card(c,(4,9,624,101),'snow_card')
        self.text(c,'SLIDE',(31,24,600,52),'value',24)
        self.text(c,'Press for a short timed slide. In the air: fall faster.',
                  (31,53,600,85),'body',18)
        self.component('controls-slide-copy',c,'controls',(607,359,1235,420),'desktop')

    def save(self, name: str, image: Image.Image) -> None:
        if image.size != (360,780): raise DesignError(f'Unexpected phone source size: {name}')
        for suffix,size in [('360',image.size),('430',(430,932))]:
            out=self.output/f'{name}-{suffix}.png'
            final=image if suffix=='360' else image.resize(size,Image.Resampling.LANCZOS)
            final.convert('RGB').save(out,optimize=True)
            self.generated[out.name]={'sha256':digest(out),'size':list(size),'kind':'code-native design target, not runtime capture'}

    def run(self) -> None:
        for tab in ('settings_accessibility','settings_gameplay','settings_audio','settings_display','settings_online'):
            self.save(tab,self.settings(tab))
        for name,fn in [('account_name',self.account_name),
                        ('signin',self.signin),('feedback',self.feedback),('credits',self.credits)]:
            self.save(name,fn())
        self.controls_copy_specimen()
        self.menu_components()
        receipt={'assignment':'WW-20261023-UI-REFERENCE-ROLLOUT r1',
                 'source_root':str(self.source_root),'source_manifest':str(self.kit.manifest_path),
                 'source_manifest_sha256':digest(self.kit.manifest_path),
                 'kit_check':self.kit.check(), 'additional_existing_art_sha256':self.sources,
                 'recipe':{'path':'tools/design_system/build_rollout_references.py',
                           'sha256':digest(Path(__file__)),
                           'invocation':'python3 tools/design_system/build_rollout_references.py --manifest qa_shots/design-system-rollout-20261023/references/source-system-v1.json --source-root build/daily-ice-heading-20261022/export-final-r4/project'},
                 'outputs':self.generated,
                 'constraints':'At 360px physical width helper/body >=18px; caption >=16px; 430px proportional upscaling. Geometry targets require runtime/keyboard/device validation.',
                 'reference_limits':['Full-phone utility images target text hierarchy and safe spacing; unchanged controls, hero, and row icon treatments remain governed by shipped art and accepted gallery references.',
                                     'Controls timed-slide copy uses a focused specimen; accepted full Controls screenshot remains composition reference and retains rebind/gamepad actions.',
                                     'Menu target boards depict only changed component regions; baseline crop hints are not final capture coordinates or runtime acceptance.']}
        (self.output/'receipt.json').write_text(json.dumps(receipt,indent=2)+'\n')
        print(json.dumps({'count':len(self.generated),'output':str(self.output)},indent=2))


def main() -> None:
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--root',type=Path,default=Path(__file__).resolve().parents[2])
    parser.add_argument('--source-root',type=Path)
    parser.add_argument('--manifest',type=Path)
    parser.add_argument('--output',type=Path)
    args=parser.parse_args()
    root=args.root.resolve()
    source=(args.source_root or root/'build/daily-ice-heading-20261022/export-final-r4/project').resolve()
    manifest=(args.manifest or root/'qa_shots/design-system-rollout-20261023/references/source-system-v1.json').resolve()
    output=(args.output or root/'qa_shots/design-system-rollout-20261023/references').resolve()
    ReferenceBuilder(root,source,manifest,output).run()


if __name__=='__main__': main()
