"""Runtime-bound reference helpers. Pillow previews are not Godot pixel-parity proof.

Bindings capture a unique named ``value``: Color/Rect2 constructor or its arguments,
number, quoted/unquoted res:// path, or a same-source string-constant expression.
All paths stay inside the repository; pinned source and asset hashes fail closed.
"""
from __future__ import annotations
import argparse
import hashlib
import json
import math
from pathlib import Path
import re
from PIL import Image, ImageDraw, ImageFont


class DesignError(ValueError):
    """Manifest/source mismatch or unsafe reference composition."""


def digest(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def _numbers(value, constructor=None):
    value = value.strip()
    if constructor and value.startswith(constructor + '(') and value.endswith(')'):
        value = value[len(constructor) + 1:-1]
    try:
        result = tuple(float(part.strip()) for part in value.split(','))
    except ValueError as error:
        raise DesignError(f'Unsupported numeric expression: {value}') from error
    if not all(math.isfinite(n) for n in result):
        raise DesignError('Non-finite numeric value')
    return result


def _color(value):
    value = value.strip()
    if value.startswith('Color(') and value.endswith(')'):
        value = value[6:-1].strip()
    text = value.strip('\"\'').lstrip('#')
    if re.fullmatch(r'[0-9a-fA-F]{6}([0-9a-fA-F]{2})?', text):
        result = tuple(int(text[i:i+2], 16) / 255 for i in range(0, len(text), 2))
    else:
        result = _numbers(value)
    if len(result) == 3:
        result += (1.0,)
    if len(result) != 4 or not all(0 <= channel <= 1 for channel in result):
        raise DesignError(f'Invalid Color: {value}')
    return result


def contrast(foreground, background):
    """WCAG relative luminance; transparency requires an opaque backdrop."""
    fg, bg = tuple(foreground), tuple(background)
    if len(fg) == 3: fg += (1.0,)
    if len(bg) == 3: bg += (1.0,)
    if bg[3] != 1:
        raise DesignError('Contrast requires opaque background, not guessed compositing')
    fg = tuple(fg[i] * fg[3] + bg[i] * (1-fg[3]) for i in range(3))
    def luminance(color):
        linear = [v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055)**2.4 for v in color[:3]]
        return sum(v*w for v,w in zip(linear, (0.2126, 0.7152, 0.0722)))
    a, b = sorted((luminance(fg), luminance(bg)))
    return (b + 0.05) / (a + 0.05)


class Kit:
    def __init__(self, root, manifest_path='docs/design-system/system.json'):
        self.root = Path(root).resolve()
        path = Path(manifest_path)
        self.manifest_path = path if path.is_absolute() else self.root / path
        self.manifest = json.loads(self.manifest_path.read_text())
        if self.manifest.get('schema_version') != 1:
            raise DesignError('Expected schema_version1')
        self.sources, self.values, self.asset_paths, self.font_paths = {}, {}, {}, {}
        self.check()

    def _path(self, value):
        path = (self.root / str(value).removeprefix('res://')).resolve()
        if not path.is_relative_to(self.root):
            raise DesignError(f'Path escapes project: {value}')
        if not path.is_file():
            raise DesignError(f'Missing source/asset: {value}')
        if path.read_bytes()[:100].startswith(b'version https://git-lfs.github.com/spec/v1'):
            raise DesignError(f'LFS pointer is not usable source: {value}')
        return path

    def _pinned(self, value, expected):
        path = self._path(value)
        if not isinstance(expected, str) or not re.fullmatch('[0-9a-f]{64}', expected):
            raise DesignError(f'Missing exact SHA256 for {value}')
        actual = digest(path)
        if actual != expected:
            raise DesignError(f'Hash drift: {value}; expected {expected}, actual {actual}')
        return path

    @staticmethod
    def _match(source, pattern):
        matches = list(re.finditer(pattern, source, re.MULTILINE))
        if len(matches) != 1 or 'value' not in matches[0].groupdict():
            raise DesignError(f'Binding needs one named value match, got {len(matches)}: {pattern}')
        return matches[0].group('value').strip()

    def _string(self, expression, source, seen=()):
        expression = expression.strip()
        if expression.startswith('res://'):
            return expression
        # Tiny string grammar, not eval: quoted literals and same-source consts.
        parts = re.split(r'\s*\+\s*(?=(?:[^\"]*\"[^\"]*\")*[^\"]*$)', expression)
        result = ''
        for part in parts:
            part = part.strip()
            if re.fullmatch(r'"[^"\n]*"', part):
                result += json.loads(part)
            elif re.fullmatch(r'[A-Za-z_]\w*', part) and part not in seen:
                match = self._match(source, rf'^const\s+{re.escape(part)}(?:\s*:\s*\w+)?\s*:?=\s*(?P<value>[^\n]+)')
                result += self._string(match.split(' #',1)[0].strip(), source, seen+(part,))
            else:
                raise DesignError(f'Unsupported/cyclic path expression: {expression}')
        return result

    def _resolve_binding(self, key):
        spec = self.manifest['bindings'][key]
        if spec['source'] not in self.sources:
            raise DesignError(f'Unknown binding source: {key}')
        source = self.sources[spec['source']]
        value = self._match(source, spec['pattern'])
        kind = spec['kind']
        if kind == 'color': return _color(value)
        if kind == 'rect':
            numbers = _numbers(value, 'Rect2')
            if len(numbers) != 4: raise DesignError(f'Rect2 requires x,y,width,height: {key}')
            return numbers
        if kind == 'number':
            numbers = _numbers(value)
            if len(numbers) != 1: raise DesignError(f'Number binding requires one value: {key}')
            return numbers[0]
        if kind == 'path':
            path = self._string(value, source)
            if 'format' in spec:
                try: path = path % spec['format']
                except (TypeError, ValueError) as error: raise DesignError(f'Invalid path format: {key}') from error
            if not path.startswith('res://'): raise DesignError(f'Expected runtime res:// path: {key}')
            return path
        raise DesignError(f'Unsupported binding kind: {kind}')

    def _asset_path(self, spec):
        if 'path_binding' in spec:
            key = spec['path_binding']
            if self.manifest['bindings'][key]['kind'] != 'path': raise DesignError('Asset needs path binding')
            value = self.values[key]
        else:
            value = spec['path']
            evidence = spec.get('source_evidence', {})
            if evidence.get('source') not in self.sources:
                raise DesignError('Direct asset path requires pinned runtime source evidence')
            source = self.sources[evidence['source']]
            matches = list(re.finditer(evidence.get('pattern', r'(?!)'), source))
            actual = str(value).removeprefix('res://')
            evidenced = False
            for match in matches:
                template = match.group().removeprefix('res://')
                allowed = re.escape(template).replace('%s', r'[A-Za-z0-9_-]+')
                if re.fullmatch(allowed, actual): evidenced = True
            if not evidenced:
                raise DesignError(f'Direct path not evidenced by exact runtime path/template: {value}')
        return self._pinned(value, spec.get('sha256'))

    def _crop(self, key, image):
        spec = self.manifest['assets'][key]
        crop = self.values[spec['crop_binding']] if spec.get('crop_binding') else (0, 0, *image.size)
        x,y,w,h = crop
        if any(int(n) != n for n in crop) or x < 0 or y < 0 or w <= 0 or h <= 0 or x+w > image.width or y+h > image.height:
            raise DesignError(f'Out-of-bounds/noninteger source crop: {key}: {crop}, source{image.size}')
        result = image.crop(tuple(map(int, (x,y,x+w,y+h))))
        if spec.get('trim_alpha'):
            bounds = result.convert('RGBA').getchannel('A').getbbox()
            if bounds is None: raise DesignError(f'Empty alpha-trimmed asset: {key}')
            result = result.crop(bounds)
        return result

    def check(self):
        self.sources = {key:self._pinned(spec['path'], spec.get('sha256')).read_text()
                        for key,spec in self.manifest.get('sources',{}).items()}
        self.values = {key:self._resolve_binding(key) for key in self.manifest.get('bindings',{})}
        self.font_paths = {key:self._asset_path(spec) for key,spec in self.manifest.get('fonts',{}).items()}
        for path in self.font_paths.values():
            try: ImageFont.truetype(str(path), 16)
            except OSError as error: raise DesignError(f'Font cannot load: {path}') from error
        self.asset_paths = {key:self._asset_path(spec) for key,spec in self.manifest.get('assets',{}).items()}
        for key,path in self.asset_paths.items():
            try:
                with Image.open(path) as image: self._crop(key,image)
            except OSError as error: raise DesignError(f'Image cannot decode: {path}') from error
            self._insets(key)
            renderer = self.manifest['assets'][key].get('renderer','contain')
            if renderer != 'contain': self._renderer(renderer)
        roles = self.manifest.get('roles',{})
        for key in self.manifest.get('required_roles',[]):
            if key not in roles: raise DesignError(f'Missing required role: {key}')
        contrasts = {}
        for key,spec in roles.items():
            if spec['font'] not in self.font_paths: raise DesignError(f'Missing font for role: {key}')
            for color_key in (spec['color'],spec['background']): self.color(color_key)
            ratio = contrast(self.values[spec['color']], self.values[spec['background']])
            if ratio < float(spec.get('min_contrast',4.5)):
                raise DesignError(f'Contrast failure: {key}: {ratio:.3f}')
            if float(spec.get('min_size_px',1)) <= 0: raise DesignError(f'Invalid type minimum: {key}')
            contrasts[key] = ratio
        return {'status':'pass','sources':len(self.sources),'bindings':len(self.values),
                'fonts':len(self.font_paths),'assets':len(self.asset_paths),'roles':len(roles),'contrast':contrasts,
                'limitations':'Pillow reference checks; Godot layout, browser/device pixels and interaction acceptance remain separate.'}

    def tokens(self):
        return {'schema_version':1,'manifest_sha256':digest(self.manifest_path),
                'bindings':{key:{'kind':self.manifest['bindings'][key]['kind'],'value':value} for key,value in self.values.items()},
                'roles':self.manifest.get('roles',{}),'assets':self.manifest.get('assets',{}),
                'fonts':self.manifest.get('fonts',{}),'renderers':self.manifest.get('renderers',{})}

    def color(self, key):
        if self.manifest['bindings'][key]['kind'] != 'color': raise DesignError(f'Not color: {key}')
        return tuple(round(v*255) for v in self.values[key])

    def font(self, key, size):
        if not math.isfinite(size) or size <= 0: raise DesignError('Invalid font size')
        font = ImageFont.truetype(str(self.font_paths[key]), round(size))
        axes = self.manifest['fonts'][key].get('variation_axes')
        if axes is not None: font.set_variation_by_axes(axes)
        return font

    def asset(self, key):
        with Image.open(self.asset_paths[key]) as image:
            return self._crop(key,image.convert('RGBA'))

    def _insets(self, key):
        spec = self.manifest['assets'][key]
        values = spec.get('safe_insets',[0,0,0,0])
        if 'safe_inset_bindings' in spec:
            values = [self.values[k] for k in spec['safe_inset_bindings']]
        if len(values) != 4 or not all(math.isfinite(v) and v >= 0 for v in values):
            raise DesignError(f'Invalid safe insets: {key}')
        return values

    def _renderer(self, key):
        spec = self.manifest.get('renderers',{}).get(key)
        if not spec: raise DesignError(f'Missing runtime renderer recipe: {key}')
        if spec.get('source') not in self.sources: raise DesignError(f'Unpinned renderer source: {key}')
        required = ['radius_fraction_binding','source_x_binding']
        if spec['kind'] == 'nine_slice': required += ['radius_cap_binding','source_y_binding']
        elif spec['kind'] != 'capsule': raise DesignError(f'Unsupported renderer: {key}')
        for field in required:
            binding = spec[field]
            if self.manifest['bindings'][binding]['source'] != spec['source'] or self.manifest['bindings'][binding]['kind'] != 'number':
                raise DesignError(f'Renderer recipe must bind its numeric source: {key}.{field}')
            if self.values[binding] <= 0: raise DesignError(f'Invalid renderer geometry: {key}.{field}')
        return spec

    @staticmethod
    def _box(canvas, box):
        if len(box) != 4 or not all(math.isfinite(v) for v in box): raise DesignError('Invalid box')
        x0,y0,x1,y1 = map(round,box)
        if not (0 <= x0 < x1 <= canvas.width and 0 <= y0 < y1 <= canvas.height):
            raise DesignError(f'Box outside canvas: {box}')
        return x0,y0,x1,y1

    def draw_text(self, canvas, text, box, role, size, align='left', valign='top', check_contrast=True):
        """Draw visible ink within box, rejecting overflow rather than shrinking."""
        x0,y0,x1,y1 = self._box(canvas,box)
        spec = self.manifest['roles'][role]
        if size < spec.get('min_size_px',1): raise DesignError(f'Text below role floor: {role}')
        font = self.font(spec['font'],size)
        raw = ImageDraw.Draw(canvas).multiline_textbbox((0,0),text,font=font,spacing=spec.get('line_spacing',4))
        width,height = raw[2]-raw[0],raw[3]-raw[1]
        if width > x1-x0 or height > y1-y0: raise DesignError(f'Text overflow: {text!r}; ink{width}x{height}, box{box}')
        if align not in ('left','center','right') or valign not in ('top','center','bottom'): raise DesignError('Invalid text alignment')
        x = x0 + ({'left':0,'center':(x1-x0-width)/2,'right':x1-x0-width}[align])
        y = y0 + ({'top':0,'center':(y1-y0-height)/2,'bottom':y1-y0-height}[valign])
        layer = Image.new('RGBA',(max(1,width),max(1,height)))
        ImageDraw.Draw(layer).multiline_text((-raw[0],-raw[1]),text,font=font,fill=self.color(spec['color']),spacing=spec.get('line_spacing',4),align=align)
        x,y = round(x),round(y)
        if check_contrast:
            fg = self.values[spec['color']]
            backgrounds = set()
            backdrop = canvas.convert('RGBA')
            for by in range(layer.height):
                for bx in range(layer.width):
                    if layer.getpixel((bx,by))[3] > 127: backgrounds.add(backdrop.getpixel((x+bx,y+by)))
            for rgba in backgrounds:
                if contrast(fg,tuple(v/255 for v in rgba)) < spec.get('min_contrast',4.5):
                    raise DesignError(f'Actual background contrast fails role: {role}')
        self._paste(canvas,layer,(x,y))
        return (x,y,x+width,y+height)

    @staticmethod
    def _paste(canvas, art, position):
        if canvas.mode == 'RGBA': canvas.alpha_composite(art,position)
        else: canvas.paste(art,position,art)

    def painted_card(self, canvas, box, asset_id, scale=1.0):
        """Mechanical contain/nine-slice from bound runtime recipe, returns safe inner box."""
        x0,y0,x1,y1 = self._box(canvas,box)
        if not math.isfinite(scale) or scale <= 0: raise DesignError('Invalid component scale')
        source = self.asset(asset_id)
        spec = self.manifest['assets'][asset_id]
        renderer = spec.get('renderer','contain')
        w,h = x1-x0,y1-y0
        if renderer == 'contain':
            factor=min(w/source.width,h/source.height)
            size=(max(1,round(source.width*factor)),max(1,round(source.height*factor)))
            art=source.resize(size,Image.Resampling.LANCZOS)
            self._paste(canvas,art,(x0+(w-size[0])//2,y0+(h-size[1])//2))
        else:
            recipe=self._renderer(renderer)
            value=lambda name:self.values[recipe[name+'_binding']]
            if recipe['kind']=='capsule':
                radius=min(h*value('radius_fraction'),w*.5)
                sx=[0,source.height*value('source_x'),source.width-source.height*value('source_x'),source.width]
                sy=[0,source.height];dy=[0,h]
            else:
                radius=min(value('radius_cap')*scale,min(w,h)*value('radius_fraction'))
                sx=[0,source.width*value('source_x'),source.width*(1-value('source_x')),source.width]
                sy=[0,source.height*value('source_y'),source.height*(1-value('source_y')),source.height]
                dy=[0,radius,h-radius,h]
            dx=[0,radius,w-radius,w]
            for xs in (sx,sy,dx,dy):
                if any(a>b for a,b in zip(xs,xs[1:])): raise DesignError('Surface recipe has reversed slices')
            for row in range(len(sy)-1):
                for col in range(3):
                    bounds=tuple(map(round,(sx[col],sy[row],sx[col+1],sy[row+1])))
                    dest=tuple(map(round,(dx[col],dy[row],dx[col+1],dy[row+1])))
                    size=(dest[2]-dest[0],dest[3]-dest[1])
                    if min(size)<=0: continue
                    if bounds[2]<=bounds[0] or bounds[3]<=bounds[1]: raise DesignError('Empty source slice')
                    art=source.crop(bounds).resize(size,Image.Resampling.LANCZOS)
                    self._paste(canvas,art,(x0+dest[0],y0+dest[1]))
        left,top,right,bottom=[v*scale for v in self._insets(asset_id)]
        inner=(x0+left,y0+top,x1-right,y1-bottom)
        self._box(canvas,inner)
        return inner

    def component(self, canvas, box, asset_id, texts, scale=1.0):
        """Text boxes are absolute canvas coordinates, all inside safe painted interior."""
        inner=self.painted_card(canvas,box,asset_id,scale)
        receipt=[]
        for item in texts:
            area=item['box']
            if area[0]<inner[0] or area[1]<inner[1] or area[2]>inner[2] or area[3]>inner[3]:
                raise DesignError(f'Text box breaches painted safe inset: {item["text"]}')
            receipt.append(self.draw_text(canvas,item['text'],area,item['role'],item['size'],item.get('align','left'),item.get('valign','top')))
        return {'safe_inner':inner,'text_ink':receipt,'kind':'Pillow component reference, not runtime capture'}


def main(argv=None):
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('command',choices=['check','export-tokens'])
    parser.add_argument('--root',type=Path,default=Path(__file__).resolve().parents[2])
    parser.add_argument('--manifest',default='docs/design-system/system.json')
    parser.add_argument('--output',type=Path)
    args=parser.parse_args(argv)
    try:
        kit=Kit(args.root,args.manifest)
        result=kit.check() if args.command=='check' else kit.tokens()
    except (DesignError,KeyError,OSError,json.JSONDecodeError,re.error) as error:
        parser.exit(1,f'design-system: {error}\n')
    rendered=json.dumps(result,indent=2)+'\n'
    if args.output: args.output.write_text(rendered)
    else: print(rendered,end='')

if __name__=='__main__': main()
