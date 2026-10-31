"""Behavioral guardrails for shared references, with isolated pinned fixtures."""
from pathlib import Path
import copy
import importlib.util
import json
import shutil
import tempfile
import unittest
from PIL import Image

HERE = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location('design_kit', HERE/'kit.py')
kit_module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(kit_module)
Kit, DesignError, digest, contrast = kit_module.Kit, kit_module.DesignError, kit_module.digest, kit_module.contrast


class KitContracts(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.source = self.root/'style.gd'
        self.source.write_text('''const INK: Color = Color("10264a")
const PAPER: Color = Color(1.0, 0.976, 0.929, 1.0)
const ROOT := "res://"
const ART := ROOT + "card.png"
const FONT := "res://display.ttf"
const CROP := Rect2(2, 2, 16, 16)
const RADIUS := 42.0
const FRACTION := 0.26
const SOURCE_X := 0.18
const SOURCE_Y := 0.20
var dynamic = "res://%s_title.png"
''')
        font = HERE.parents[1]/'assets/fonts/LilitaOne-Regular.ttf'
        shutil.copyfile(font,self.root/'display.ttf')
        Image.new('RGBA',(20,20),(255,249,237,255)).save(self.root/'card.png')
        def binding(kind,pattern): return {'source':'style','kind':kind,'pattern':pattern}
        self.manifest = {
            'schema_version':1,
            'sources':{'style':{'path':'style.gd','sha256':digest(self.source)}},
            'bindings':{
                'ink':binding('color',r'const INK: Color = (?P<value>Color\([^\n]+\))'),
                'paper':binding('color',r'const PAPER: Color = Color\((?P<value>[^)]+)\)'),
                'art':binding('path',r'const ART := (?P<value>[^\n]+)'),
                'font':binding('path',r'const FONT := (?P<value>[^\n]+)'),
                'crop':binding('rect',r'const CROP := (?P<value>Rect2\([^\n]+\))'),
                **{key:binding('number',rf'const {constant} := (?P<value>[^\n]+)') for key,constant in
                   [('cap','RADIUS'),('fraction','FRACTION'),('sx','SOURCE_X'),('sy','SOURCE_Y')]},
            },
            'fonts':{'display':{'path_binding':'font','sha256':digest(self.root/'display.ttf')}},
            'renderers':{'snow':{'source':'style','kind':'nine_slice','radius_cap_binding':'cap',
                'radius_fraction_binding':'fraction','source_x_binding':'sx','source_y_binding':'sy'}},
            'assets':{'card':{'path_binding':'art','sha256':digest(self.root/'card.png'),
                'crop_binding':'crop','safe_insets':[6,6,6,6],'renderer':'snow'}},
            'roles':{'heading':{'font':'display','color':'ink','background':'paper',
                'min_contrast':4.5,'min_size_px':12}},'required_roles':['heading']}
        self.path=self.root/'system.json'
        self.save()

    def save(self): self.path.write_text(json.dumps(self.manifest))
    def load(self): self.save(); return Kit(self.root,self.path)
    def change_source(self,old,new,repin=True):
        self.source.write_text(self.source.read_text().replace(old,new))
        if repin: self.manifest['sources']['style']['sha256']=digest(self.source)

    def test_resolves_runtime_values_and_paints_safe_component(self):
        kit=self.load()
        self.assertEqual(kit.color('ink'),(16,38,74,255))
        self.assertEqual(kit.asset('card').size,(16,16))
        self.assertEqual(kit.tokens()['bindings']['paper']['value'],(1,.976,.929,1))
        canvas=Image.new('RGBA',(180,90),'white')
        receipt=kit.component(canvas,(0,0,180,90),'card',[
            {'text':'NEXT GOAL','box':(10,10,170,80),'role':'heading','size':20}])
        self.assertEqual(receipt['safe_inner'],(6,6,174,84))
        self.assertTrue(receipt['text_ink'])

    def test_source_edit_requires_new_acceptance_pin(self):
        self.change_source('10264a','12264a',repin=False)
        with self.assertRaisesRegex(DesignError,'Hash drift'): self.load()

    def test_asset_change_requires_new_pin(self):
        Image.new('RGBA',(20,20),'red').save(self.root/'card.png')
        with self.assertRaisesRegex(DesignError,'Hash drift'): self.load()

    def test_missing_asset_fails_before_render(self):
        (self.root/'card.png').unlink()
        with self.assertRaisesRegex(DesignError,'Missing'): self.load()

    def test_missing_font_fails_even_if_images_exist(self):
        (self.root/'display.ttf').unlink()
        with self.assertRaisesRegex(DesignError,'Missing'): self.load()

    def test_lfs_stub_is_not_accepted_as_asset_bytes(self):
        path=self.root/'card.png'
        path.write_text('version https://git-lfs.github.com/spec/v1\noid sha256:abcd\nsize200\n')
        self.manifest['assets']['card']['sha256']=digest(path)
        with self.assertRaisesRegex(DesignError,'LFS pointer'): self.load()

    def test_invalid_crop_cannot_synthesize_missing_pixels(self):
        self.change_source('Rect2(2, 2, 16, 16)','Rect2(2, 2, 30, 16)')
        with self.assertRaisesRegex(DesignError,'Out-of-bounds'): self.load()

    def test_ambiguous_source_binding_does_not_pick_first(self):
        self.source.write_text(self.source.read_text()+'const INK: Color = Color("10264a")\n')
        self.manifest['sources']['style']['sha256']=digest(self.source)
        with self.assertRaisesRegex(DesignError,'one named value'): self.load()

    def test_unknown_source_syntax_requires_explicit_binding_update(self):
        self.change_source('ROOT + "card.png"','get_runtime_path()')
        with self.assertRaisesRegex(DesignError,'Unsupported'): self.load()

    def test_low_contrast_role_is_rejected(self):
        self.change_source('10264a','eaeaea')
        with self.assertRaisesRegex(DesignError,'Contrast failure'): self.load()

    def test_required_role_cannot_disappear(self):
        self.manifest['roles'].clear()
        with self.assertRaisesRegex(DesignError,'Missing required role'): self.load()

    def test_text_overflow_fails_instead_of_shrinking(self):
        kit=self.load();canvas=Image.new('RGBA',(180,90),'white')
        before=canvas.tobytes()
        with self.assertRaisesRegex(DesignError,'Text overflow'):
            kit.draw_text(canvas,'NEXT GOAL',(5,5,30,30),'heading',24)
        self.assertEqual(before,canvas.tobytes())

    def test_small_text_floor_rejects_unreadable_reference(self):
        kit=self.load()
        with self.assertRaisesRegex(DesignError,'below role floor'):
            kit.draw_text(Image.new('RGBA',(180,90),'white'),'GO',(5,5,170,80),'heading',8)

    def test_component_rejects_text_on_snow_border(self):
        kit=self.load()
        with self.assertRaisesRegex(DesignError,'safe inset'):
            kit.component(Image.new('RGBA',(180,90),'white'),(0,0,180,90),'card',[
                {'text':'GO','box':(1,1,50,40),'role':'heading','size':20}])

    def test_actual_dark_paint_cannot_hide_behind_nominal_light_token(self):
        kit=self.load()
        with self.assertRaisesRegex(DesignError,'Actual background contrast'):
            kit.draw_text(Image.new('RGBA',(180,90),(16,38,74,255)), 'GO',(5,5,170,80),'heading',20)

    def test_contrast_rejects_unknown_transparent_backdrop(self):
        with self.assertRaisesRegex(DesignError,'opaque'):
            contrast((0,0,0,1),(1,1,1,.5))
        self.assertAlmostEqual(contrast((0,0,0,1),(1,1,1,1)),21)

    def test_dynamic_asset_family_requires_exact_runtime_template(self):
        shutil.copyfile(self.root/'card.png',self.root/'settings_title.png')
        self.manifest['assets']['title']={'path':'settings_title.png','sha256':digest(self.root/'settings_title.png'),
            'source_evidence':{'source':'style','pattern':r'res://%s_title\.png'}}
        self.assertEqual(self.load().asset('title').size,(20,20))
        self.manifest['assets']['title']['path']='card.png'
        with self.assertRaisesRegex(DesignError,'not evidenced'): self.load()

    def test_alpha_trim_uses_visible_source_without_new_art(self):
        path=self.root/'card.png';image=Image.new('RGBA',(20,20));image.paste((255,249,237,255),(6,5,14,13));image.save(path)
        self.manifest['assets']['card']['sha256']=digest(path)
        self.manifest['assets']['card']['trim_alpha']=True
        self.assertEqual(self.load().asset('card').size,(8,8))

    def test_paths_cannot_escape_checkout(self):
        self.manifest['sources']['style']['path']='../style.gd'
        with self.assertRaisesRegex(DesignError,'escapes'): self.load()

    def test_export_keeps_resolved_values_and_hash_identity(self):
        output=self.root/'tokens.json'
        kit_module.main(['export-tokens','--root',str(self.root),'--manifest',str(self.path),'--output',str(output)])
        result=json.loads(output.read_text())
        self.assertEqual(result['manifest_sha256'],digest(self.path))
        self.assertEqual(result['bindings']['crop']['value'],[2,2,16,16])
        self.assertIn('heading',result['roles'])


if __name__=='__main__': unittest.main()
