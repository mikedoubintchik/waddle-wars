#!/usr/bin/env python3
"""Bake user-selected Draft 3 waddle only; never render or modify the source GLB."""
import argparse, hashlib, json, math, struct, sys
from pathlib import Path
import bpy
import numpy as np
from mathutils import Matrix, Quaternion, Vector

EXPECTED = '206632fc655b49dc590caa621b01f2ce83ccd3108ff4a4c82787e0e8a016eef2'
ROOT = Path(__file__).resolve().parents[2]
DEFAULT_MODEL = ROOT / 'assets/art/characters/runner_penguin_v1.glb'
C = Matrix(((1,0,0,0),(0,0,1,0),(0,-1,0,0),(0,0,0,1)))
FPS, FRAMES = 30, 36

def sha(path): return hashlib.sha256(Path(path).read_bytes()).hexdigest()
def translation(p): return Matrix.Translation(Vector(p))
def around(p, angle): return translation(p) @ Matrix.Rotation(angle,4,'Y') @ translation(-Vector(p))
def mixed(a,b,t):
    at,ar,_=a.decompose(); bt,br,_=b.decompose()
    return Matrix.LocRotScale(at.lerp(bt,t),ar.slerp(br,t),Vector((1,1,1)))

def glb(path):
    raw=path.read_bytes(); cursor=12; doc=None; binary=None
    while cursor<len(raw):
        count,kind=struct.unpack_from('<II',raw,cursor); chunk=raw[cursor+8:cursor+8+count];cursor+=8+count
        if kind==0x4e4f534a: doc=json.loads(chunk)
        elif kind==0x004e4942: binary=chunk
    return doc,binary

def accessor(doc,binary,index):
    a=doc['accessors'][index]; v=doc['bufferViews'][a['bufferView']]
    width={'SCALAR':1,'VEC2':2,'VEC3':3,'VEC4':4,'MAT4':16}[a['type']]
    dtype=np.dtype({5126:'<f4',5123:'<u2',5125:'<u4',5121:'u1'}[a['componentType']])
    return np.ndarray((a['count'],width),dtype=dtype,buffer=binary,offset=v.get('byteOffset',0)+a.get('byteOffset',0),strides=(v.get('byteStride',dtype.itemsize*width),dtype.itemsize)).copy()

def local(node):
    q=node.get('rotation',[0,0,0,1])
    return Matrix.LocRotScale(Vector(node.get('translation',[0,0,0])),Quaternion((q[3],q[0],q[1],q[2])),Vector(node.get('scale',[1,1,1])))

def source_poses(doc,binary):
    parents={child:i for i,node in enumerate(doc['nodes']) for child in node.get('children',[])}
    nodes=doc['skins'][0]['joints']; names={i:doc['nodes'][i]['name'] for i in nodes}
    def globals_for(values):
        result={}
        def get(i):
            if i not in result:result[i]=(get(parents[i]) if i in parents else Matrix.Identity(4))@local(values.get(i,doc['nodes'][i]))
            return result[i]
        return {names[i]:C.inverted()@get(i)@C for i in nodes}
    rest=globals_for({}); anim=next(x for x in doc['animations'] if x['name']=='waddle'); samples=[]
    for frame in range(FRAMES):
        values={}
        for channel in anim['channels']:
            sampler=anim['samplers'][channel['sampler']]; data=accessor(doc,binary,sampler['output'])
            assert len(data)==FRAMES+1
            values.setdefault(channel['target']['node'],{})[channel['target']['path']]=data[frame].tolist()
        pose=globals_for(values); samples.append({name:pose[name]@rest[name].inverted() for name in rest})
    return rest,samples

def ease(t):
    t=max(0.,min(1.,t));return t*t*t*(t*(t*6.-15.)+10.)

def support_roll(phase):
    # The same foot-swing clock drives body transfer. Body velocity peaks
    # with foot elevation and forward advance, and reaches the landing side
    # exactly at touchdown. Zero endpoint velocity; settled double support.
    right_swing=(phase-.97)%1.
    left_swing=(phase-.47)%1.
    if right_swing<.22:
        t=right_swing/.22
        return math.radians(-8.+16.*(.5-.5*math.cos(math.pi*t)))
    if left_swing<.22:
        t=left_swing/.22
        return math.radians(8.-16.*(.5-.5*math.cos(math.pi*t)))
    return math.radians(8. if .19<=phase<.47 else -8.)

def reference_pose(source,rest,phase,foot_points,body_surface):
    result={name:Matrix.Identity(4) for name in source}
    roll=support_roll(phase);pivot=rest['pelvis'].translation
    # Small compression at mid-step; no extra lateral body shove.
    settle=abs(roll)/math.radians(8.)
    body=translation((0,0,-.003*(1.-settle)))@around(pivot,roll)
    result.update(pelvis=body,torso=body,head=body,tail=body)
    # Keep the actual body mesh above the source author's floor margin.
    lowest=min((body@point).z for point in body_surface)
    body=translation((0,0,max(0.,.055-lowest)))@body
    result.update(pelvis=body,torso=body,head=body,tail=body)
    upper_delta=body@source['torso'].inverted()
    for side,offset in (('L',.31),('R',.81)):
        foot_phase=(phase+offset)%1.
        swing=0. if foot_phase<=.78 else (foot_phase-.78)/.22
        arc=math.sin(math.pi*swing)
        lift=.045*arc**1.45
        if foot_phase<=.78:
            forward=.05-.10*(foot_phase/.78)
        else:
            # The planted leg travels backward in this in-place walk.
            # Swing returns forward; Hermite endpoint tangents match stance
            # velocity, avoiding a pop or instant reversal at toe-off/contact.
            t=swing;tangent=-.10*.22/.78
            forward=(2*t**3-3*t*t+1)*(-.05)+(t**3-2*t*t+t)*tangent+(-2*t**3+3*t*t)*.05+(t**3-t*t)*tangent
        cap=rest['foot_'+side].translation
        rotation=translation(cap)@Matrix.Rotation(math.radians(-4.*arc),4,'X')@translation(-cap)
        floor=min((rotation@point).z for point in foot_points[side])
        foot=translation((0,forward,lift-floor))@rotation
        result['hip_'+side]=body
        result['ankle_'+side]=mixed(body,foot,.55)
        result['foot_'+side]=foot
        for part in ('flipper_','flipper_tip_'):result[part+side]=upper_delta@source[part+side]
    return result

REFERENCE_RECIPE_SHA256 = '1989c9d7b27ead1c1e96106de2cd49ffefd7d868f8d5712c6baa27b4eeac2083'


def godot_transform(matrix):
    # Godot VariantParser text format uses basis ROWS, then origin.
    # This differs from GDScript Basis(Vector3, Vector3, Vector3) columns.
    values=[matrix[r][c] for r in range(3) for c in range(3)]
    values += [matrix[r][3] for r in range(3)]
    return 'Transform3D('+', '.join(format(v,'.9g') for v in values)+')'


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output',type=Path,default=ROOT/'data/art/runner_penguin_waddle_v3.tres')
    parser.add_argument('--receipt',type=Path)
    args=parser.parse_args(sys.argv[sys.argv.index('--')+1:] if '--' in sys.argv else [])
    assert tuple(bpy.app.version[:3]) == (5,2,0)
    assert sha(DEFAULT_MODEL)==EXPECTED
    doc,binary=glb(DEFAULT_MODEL);rest,sources=source_poses(doc,binary)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(DEFAULT_MODEL),import_pack_images=True)
    meshes=[o for o in bpy.context.scene.objects if o.type=='MESH' and any(m.type=='ARMATURE' for m in o.modifiers)]
    assert len(meshes)==1
    mesh=meshes[0];groups={g.index:g.name for g in mesh.vertex_groups}
    foot_points={side:[] for side in ('L','R')};body_surface=[]
    for vertex in mesh.data.vertices:
        point=mesh.matrix_world@vertex.co
        weights={groups[g.group]:g.weight for g in vertex.groups}
        for side in ('L','R'):
            if weights.get('foot_'+side,0.)>.95:foot_points[side].append(point)
        if sum(weights.get(name,0.) for name in ('pelvis','torso','head','tail'))>.99:body_surface.append(point)
    assert all(foot_points.values()) and body_surface
    names=list(rest);rows=[];max_roundtrip=0.
    for frame in range(FRAMES):
        posed=reference_pose(sources[frame],rest,frame/FRAMES,foot_points,body_surface)
        converted=[]
        for name in names:
            transformed=C@posed[name]@C.inverted()
            roundtrip=C.inverted()@transformed@C
            max_roundtrip=max(max_roundtrip,max(abs(roundtrip[r][c]-posed[name][r][c]) for r in range(4) for c in range(4)))
            converted.append(godot_transform(transformed))
        rows.append('['+', '.join(converted)+']')
    rows.append(rows[0])
    assert max_roundtrip<1e-7 and len(rows)==37
    text='[gd_resource type="Resource" format=3]\n\n[resource]\n'
    text+='resource_name = "User-selected Draft 3 waddle poses"\n'
    text+='metadata/schema = 1\nmetadata/revision = "approved-draft-3-v1"\nmetadata/fps = 30\nmetadata/duration = 1.2\n'
    text+='metadata/source_sha256 = '+json.dumps(EXPECTED)+'\n'
    text+='metadata/reference_recipe_sha256 = '+json.dumps(REFERENCE_RECIPE_SHA256)+'\n'
    text+='metadata/bone_names = PackedStringArray('+', '.join(json.dumps(n) for n in names)+')\n'
    text+='metadata/frames = [\n'+',\n'.join(rows)+'\n]\n'
    args.output.parent.mkdir(parents=True,exist_ok=True);args.output.write_text(text)
    assert sha(DEFAULT_MODEL)==EXPECTED
    receipt={'schema':1,'status':'baked_exact_selected_draft_3','source_sha256':EXPECTED,
        'reference_recipe_sha256':REFERENCE_RECIPE_SHA256,'recipe_sha256':sha(__file__),
        'output_sha256':sha(args.output),'output_bytes':args.output.stat().st_size,
        'frames':36,'loop_endpoint_repeated':True,'fps':30,'duration_seconds':1.2,
        'bones':names,'coordinate_roundtrip_max_error':max_roundtrip,
        'source_geometry_materials_clips_unchanged':True,'rendered_frames':0,
        'motion':'Exact V3 recipe at its original 36 frame phases. No V5 changes; no foot/lean/weight-transfer correction.'}
    if args.receipt:
        args.receipt.parent.mkdir(parents=True,exist_ok=True);args.receipt.write_text(json.dumps(receipt,indent=2)+'\n')
    print('DRAFT_3_BAKE',json.dumps(receipt),flush=True)

if __name__=='__main__':main()
