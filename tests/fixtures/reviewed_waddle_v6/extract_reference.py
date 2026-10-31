#!/usr/bin/env python3
"""Extract a test oracle from the approved standalone V6 recipe, without rendering.

Run in Blender 5.2 with --python this_file -- --reference original_recipe.py
--model runner_penguin_v1.glb --output approved_poses.json. Neither the runtime
bake tool nor its .tres data is imported. The original recipe is hash-locked.
"""
import argparse
import hashlib
import importlib.util
import json
import sys
from pathlib import Path

import bpy

REFERENCE_SHA = "0631036064378b8bca939f30f82bfeb83393a6e6f950bf856fbbce2a97933a9d"
MODEL_SHA = "206632fc655b49dc590caa621b01f2ce83ccd3108ff4a4c82787e0e8a016eef2"


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--reference", type=Path, required=True)
    parser.add_argument("--model", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:])
    assert sha(args.reference) == REFERENCE_SHA
    assert sha(args.model) == MODEL_SHA
    assert tuple(bpy.app.version[:3]) == (5, 2, 0)
    spec = importlib.util.spec_from_file_location("approved_v6_reference", args.reference)
    reference = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(reference)
    document, binary = reference.glb(args.model)
    rest, source_poses = reference.source_poses(document, binary)

    # Match the original reference's mesh-point selection, not runtime data.
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(args.model), import_pack_images=True)
    meshes = [obj for obj in bpy.context.scene.objects if obj.type == "MESH"
              and any(mod.type == "ARMATURE" for mod in obj.modifiers)]
    assert len(meshes) == 1
    mesh = meshes[0]
    groups = {group.index: group.name for group in mesh.vertex_groups}
    foot_points = {side: [] for side in ("L", "R")}
    body_surface = []
    for vertex in mesh.data.vertices:
        point = mesh.matrix_world @ vertex.co
        weights = {groups[group.group]: group.weight for group in vertex.groups}
        for side in ("L", "R"):
            if weights.get("foot_" + side, 0.0) > .95:
                foot_points[side].append(point)
        if sum(weights.get(name, 0.0) for name in ("pelvis", "torso", "head", "tail")) > .99:
            body_surface.append(point)
    assert all(foot_points.values()) and body_surface
    frames = []
    for frame in range(reference.FRAMES):
        phase = frame / reference.FRAMES
        pose = reference.reference_pose(source_poses[frame], rest, phase, foot_points, body_surface)
        frames.append({"frame": frame, "phase": phase,
                       "deformations_blender": {
                           name: [[float(pose[name][row][column]) for column in range(4)]
                                  for row in range(3)] for name in sorted(pose)}})
    result = {
        "schema": "waddle.approved-v6-pose-oracle.v1",
        "source_recipe_sha256": REFERENCE_SHA,
        "source_model_sha256": MODEL_SHA,
        "coordinate_frame": "Blender author axes; 3x4 row-major global deformation matrices",
        "duration_seconds": 1.2,
        "fps": 30,
        "sample_count": len(frames),
        "provenance": "Evaluated hash-locked user-approved Draft 6 reference directly; no runtime bake imports.",
        "frames": frames,
    }
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(result, sort_keys=True, separators=(",", ":")) + "\n")
    assert sha(args.reference) == REFERENCE_SHA and sha(args.model) == MODEL_SHA
    print("APPROVED_V6_ORACLE", json.dumps({"path": str(args.output), "bytes": args.output.stat().st_size,
                                           "sha256": sha(args.output), "samples": len(frames)}))


if __name__ == "__main__":
    main()
