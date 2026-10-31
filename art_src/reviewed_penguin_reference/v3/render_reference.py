#!/usr/bin/env python3
"""Standalone same-model waddle study. Never writes runtime/source assets."""
import argparse, hashlib, json, math, struct, sys
from pathlib import Path
import bpy
import numpy as np
from mathutils import Matrix, Quaternion, Vector

EXPECTED = '206632fc655b49dc590caa621b01f2ce83ccd3108ff4a4c82787e0e8a016eef2'
ROOT = Path(__file__).resolve().parents[3]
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

def aim(obj,target):obj.rotation_euler=(Vector(target)-obj.location).to_track_quat('-Z','Y').to_euler()
def area(name,position,power,size,color):
    light=bpy.data.lights.new(name,'AREA');light.energy=power;light.shape='DISK';light.size=size;light.color=color
    obj=bpy.data.objects.new(name,light);bpy.context.collection.objects.link(obj);obj.location=position;aim(obj,(0,0,.8))

def main():
    parser=argparse.ArgumentParser();parser.add_argument('--model',type=Path,default=DEFAULT_MODEL);parser.add_argument('--output',type=Path,default=Path(__file__).resolve().parent)
    parser.add_argument('--frame',type=int,default=0);parser.add_argument('--loop',action='store_true');parser.add_argument('--view',choices=['rear-quarter','rear'],default='rear')
    parser.add_argument('--engine',choices=['CYCLES','BLENDER_EEVEE'],default='BLENDER_EEVEE');parser.add_argument('--samples',type=int,default=8)
    args=parser.parse_args(sys.argv[sys.argv.index('--')+1:] if '--' in sys.argv else [])
    assert tuple(bpy.app.version[:3])==(5,2,0);assert sha(args.model)==EXPECTED
    args.output.mkdir(parents=True,exist_ok=True);doc,binary=glb(args.model);rest,sources=source_poses(doc,binary)
    bpy.ops.wm.read_factory_settings(use_empty=True);bpy.ops.import_scene.gltf(filepath=str(args.model),import_pack_images=True)
    rigs=[o for o in bpy.context.scene.objects if o.type=='ARMATURE'];assert len(rigs)==1;rig=rigs[0]
    rig.animation_data_clear();rig.show_in_front=False
    imported_meshes=[o for o in bpy.context.scene.objects if o.type=='MESH' and any(m.type=='ARMATURE' for m in o.modifiers)];assert len(imported_meshes)==1,[(o.name,o.type) for o in bpy.context.scene.objects]
    assert set(rest)==set(b.name for b in rig.data.bones)
    materials=[m.name for m in imported_meshes[0].data.materials]
    mesh=imported_meshes[0];groups={g.index:g.name for g in mesh.vertex_groups}
    foot_points={side:[] for side in ('L','R')};body_surface=[]
    for vertex in mesh.data.vertices:
        point=mesh.matrix_world@vertex.co
        weights={groups[g.group]:g.weight for g in vertex.groups}
        for side in ('L','R'):
            if weights.get('foot_'+side,0.)>.95:foot_points[side].append(point)
        if sum(weights.get(name,0.) for name in ('pelvis','torso','head','tail'))>.99:body_surface.append(point)
    assert all(foot_points.values()) and body_surface
    scene=bpy.context.scene;scene.render.engine=args.engine;scene.cycles.device='CPU';scene.cycles.samples=args.samples;scene.cycles.use_denoising=True
    scene.render.threads_mode='FIXED';scene.render.threads=4;scene.render.resolution_x=512;scene.render.resolution_y=640;scene.render.resolution_percentage=100
    scene.render.image_settings.file_format='PNG';scene.render.image_settings.color_mode='RGB';scene.render.fps=FPS
    scene.view_settings.view_transform='AgX';scene.world=bpy.data.worlds.new('ReferenceWorld');scene.world.use_nodes=True;scene.world.node_tree.nodes['Background'].inputs['Color'].default_value=(.10,.12,.15,1);scene.world.node_tree.nodes['Background'].inputs['Strength'].default_value=.45
    bpy.ops.mesh.primitive_plane_add(size=200,location=(0,0,-.003));floor=bpy.context.object;floor.name='ReferenceFloor'
    mat=bpy.data.materials.new('ReferenceFloor');mat.use_nodes=True;bsdf=mat.node_tree.nodes['Principled BSDF'];bsdf.inputs['Base Color'].default_value=(.54,.72,.80,1);bsdf.inputs['Roughness'].default_value=.9;floor.data.materials.append(mat)
    area('Key',(-3,-4,5),500,4,(1,.94,.86));area('Fill',(4,-1,3),260,4,(.72,.84,1));area('Rim',(0,3,4),350,3,(.9,.95,1))
    camera_data=bpy.data.cameras.new('ReferenceCamera');camera_data.type='ORTHO';camera_data.ortho_scale=2.05
    camera=bpy.data.objects.new('ReferenceCamera',camera_data);scene.collection.objects.link(camera);camera.location=(2.5,-5,1.65) if args.view=='rear-quarter' else (0,-5,1.35);aim(camera,(0,0,.83));scene.camera=camera
    frames=range(FRAMES) if args.loop else [args.frame%FRAMES];reports=[]
    for frame in frames:
        posed=reference_pose(sources[frame],rest,frame/FRAMES,foot_points,body_surface)
        # Source deform matrices are world Blender coordinates. Conjugation
        # handles the importer's armature transform without changing geometry.
        for name in rest:
            pb=rig.pose.bones[name];pb.matrix=rig.matrix_world.inverted()@posed[name]@rig.matrix_world@rig.data.bones[name].matrix_local
            bpy.context.view_layer.update()
        report={'frame':frame,'phase':frame/FRAMES,'body_lean_degrees':math.degrees(support_roll(frame/FRAMES)),'feet':{}}
        for side in ('L','R'):
            cap=rest['foot_'+side].translation
            report['feet'][side]={'source_cap_separation_m':float((sources[frame]['hip_'+side]@cap-sources[frame]['foot_'+side]@cap).length),'draft_cap_separation_m':float((posed['hip_'+side]@cap-posed['foot_'+side]@cap).length)}
        reports.append(report);scene.render.filepath=str(args.output/f'{args.view}-{frame:03d}.png');bpy.ops.render.render(write_still=True)
    assert sha(args.model)==EXPECTED
    receipt={'schema':1,'status':'standalone_reference_pending_review','game_changed':False,'source_model':str(args.model),'source_sha256':EXPECTED,'script_sha256':sha(__file__),'blender':bpy.app.version_string,'renderer':args.engine,'cycles_samples':args.samples if args.engine=='CYCLES' else None,'fps':FPS,'loop_frames':FRAMES,'duration_seconds':1.2,'resolution':[512,640],'view':args.view,'materials_imported_unchanged':materials,'motion':'V3: exact rear; 45mm swing lift, 100mm fore/aft step, 4deg foot pitch; 78% stance. Body lean uses the same swing clock: -8 to +8deg with right step, +8 to -8deg with left step. Raised-cosine velocity peaks at foot apex/advance and arrives at landing side at touchdown. 100% temporal overlap of body transfer with swing, no extra lateral translation/head counterroll. Same model/materials. Visual review pending.','frames':reports}
    (args.output/f'{args.view}-receipt.json').write_text(json.dumps(receipt,indent=2)+'\n');print('REFERENCE_READY',json.dumps(receipt))

if __name__=='__main__':main()
