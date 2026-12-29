class_name NightLights
extends RefCounted
## Painted light at night (light_pool.gdshader): pools under lamps and headlight cones, not real lights, so
## the mobile renderers can afford hundreds. `enabled` is the `night_lights` setting. Whatever draws light is
## in GROUP and hidden while there is none to draw, so day and "off" cost no draw calls.

const SHADER := preload("res://core/art/light_pool.gdshader")
const GROUP := "night_lights"
const HEIGHT := 0.07 ## above the roads and zebra crossings

static var enabled := true
static var night := 0.0 ## 0 day .. 1 night, as the shaders' global "night"

static var _quad: ArrayMesh
static var _materials := {}


## How strongly lights show (pure): nothing by day or switched off.
static func strength(p_night: float, p_enabled: bool) -> float:
	return clampf(p_night, 0.0, 1.0) if p_enabled else 0.0


static func showing() -> bool:
	return strength(night, enabled) > 0.0


## The clock or the setting changed: every light in `tree` follows.
static func apply(tree: SceneTree, p_night: float, p_enabled: bool) -> void:
	var was := showing()
	night = p_night
	enabled = p_enabled
	if showing() != was and tree != null:
		tree.call_group(GROUP, "set_visible", showing())


## Puts a new light node under the switch.
static func register(node: Node3D) -> void:
	node.add_to_group(GROUP)
	node.visible = showing()


## The one flat 1 x 1 m quad every light is scaled from; -z is its far end (UV.y = 0).
static func quad() -> ArrayMesh:
	if _quad == null:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var corners := [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]
		for i in [0, 1, 2, 0, 2, 3]:
			var uv: Vector2 = corners[i]
			st.set_color(Color.WHITE)
			st.set_uv(uv)
			st.add_vertex(Vector3(uv.x - 0.5, 0.0, uv.y - 0.5))
		_quad = st.commit()
	return _quad


## Shared material per look (never one per lamp or car).
static func material(tint: Color, power: float, beams: int = 0) -> ShaderMaterial:
	var key := "%s %.2f %d" % [tint.to_html(), power, beams]
	if not _materials.has(key):
		var m := ShaderMaterial.new()
		m.shader = SHADER
		m.set_shader_parameter("tint", Vector3(tint.r, tint.g, tint.b))
		m.set_shader_parameter("strength", power)
		m.set_shader_parameter("beams", beams)
		_materials[key] = m
	return _materials[key]


## A flat light of `size` (width, length in metres) centred at `at` (x, z) in its parent.
static func patch(size: Vector2, at: Vector2, mat: ShaderMaterial) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = quad()
	mi.material_override = mat
	mi.scale = Vector3(size.x, 1.0, size.y)
	mi.position = Vector3(at.x, HEIGHT, at.y)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi
