class_name RunnerReferenceSeal
extends RefCounted
const Art = preload("res://scripts/runner/runner_reference_hazard_art.gd")

static func mesh() -> QuadMesh:
	return Art.mesh(&"seal")

static func material(flipped: bool = false) -> StandardMaterial3D:
	return Art.material(&"seal", flipped)
