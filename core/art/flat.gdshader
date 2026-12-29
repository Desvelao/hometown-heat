// Vertex-coloured comic material: roads, areas, ramps, props.
shader_type spatial;
render_mode cull_back;

#include "res://core/art/toon.gdshaderinc"

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	ALBEDO = toon_srgb(COLOR.rgb);
	if (world_pos.y < 0.06) { // roads, markings and areas, not ramps or props
		ALBEDO = toon_wet(ALBEDO, world_pos.xz, FRAGCOORD.xy);
	}
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}
