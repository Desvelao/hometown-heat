// Thick black outline as a next_pass: the mesh drawn again, pushed outwards and showing only its inside
// faces. Boxes push along each axis (`along_normal` off, so corners stay closed); round meshes (tree
// crowns) push along their normals.
shader_type spatial;
render_mode unshaded, cull_front, shadows_disabled;

uniform float width = 0.07;
uniform bool along_normal = false;
// Flat-shaded models (the vehicle packs): push along the smoothed normal stored in vertex colour G, B, A, so
// the outline does not split at hard edges.
uniform bool from_color = false;
// Off for parts resting on the ground (car bodies): the hull's bottom face, which is what shows around a
// box seen from the high camera, stays at the part's underside instead of sinking under the road.
uniform bool grow_down = true;
uniform vec4 color : source_color = vec4(0.067, 0.067, 0.067, 1.0);

void vertex() {
	vec3 push = along_normal ? NORMAL * width : sign(VERTEX) * width;
	if (from_color) {
		push = normalize(COLOR.gba * 2.0 - 1.0) * width;
	}
	if (!grow_down) {
		push.y = max(push.y, 0.0);
	}
	VERTEX += push;
}

void fragment() {
	ALBEDO = color.rgb;
}
