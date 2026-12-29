class_name MissionMarker
extends Node3D
## A mission target in the world: a tall see-through beam, a ring on the ground (comic yellow) and a bobbing
## arrow pointing down at it (a shape, not only a colour), with an optional label. Seen from afar over the rooftops.

var radius := 5.0
var color := Color("#ffd400")
var label := ""
var _t := 0.0


func _ready() -> void:
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF # stands still; animated every frame
	var beam := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.6
	cyl.bottom_radius = 0.6
	cyl.height = 60.0
	cyl.radial_segments = 10
	beam.mesh = cyl
	beam.position.y = 30.0
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(color, 0.45)
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	beam.material_override = m
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(beam)
	var ring := MeshInstance3D.new()
	ring.name = "Ring"
	var torus := TorusMesh.new()
	torus.inner_radius = radius - 0.4
	torus.outer_radius = radius
	torus.rings = 32
	torus.ring_segments = 6
	ring.mesh = torus
	ring.position.y = 0.15
	ring.scale.y = 0.15
	var rm := StandardMaterial3D.new()
	rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rm.albedo_color = color
	ring.material_override = rm
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ring)
	var arrow := MeshInstance3D.new()
	arrow.name = "Arrow"
	var cone := CylinderMesh.new()
	cone.top_radius = 1.4
	cone.bottom_radius = 0.0
	cone.height = 2.2
	cone.radial_segments = 4 # a square cone: a comic arrow head
	arrow.mesh = cone
	arrow.position.y = 9.0
	arrow.material_override = PropBuilder._material(color)
	arrow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(arrow)
	if label != "":
		var l := PropBuilder._label(label, 90, color)
		l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		l.no_depth_test = true
		l.position.y = 6.0
		add_child(l)


func _process(dt: float) -> void:
	_t += dt
	var ring := get_node_or_null("Ring") as Node3D
	if ring != null:
		var s := 1.0 + 0.08 * sin(_t * 5.0)
		ring.scale = Vector3(s, 0.15, s)
	var arrow := get_node_or_null("Arrow") as Node3D
	if arrow != null:
		arrow.position.y = 9.0 + 0.8 * sin(_t * 3.0)
		arrow.rotation.y = _t * 1.5
