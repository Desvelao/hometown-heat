// Sidewalk paving under the whole city: beige with a 2 m grid of tile joints, comic shading.
shader_type spatial;
render_mode cull_back;

#include "res://core/art/toon.gdshaderinc"

uniform vec4 paving : source_color = vec4(0.910, 0.851, 0.722, 1.0); // #e8d9b8
uniform vec4 joint : source_color = vec4(0.70, 0.64, 0.52, 1.0);
uniform float tile = 2.0;
uniform float joint_width = 0.07;

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 g = abs(fract(world_pos.xz / tile + 0.5) - 0.5) * tile;
	float line = 1.0 - step(joint_width, min(g.x, g.y));
	ALBEDO = toon_wet(mix(paving.rgb, joint.rgb, line), world_pos.xz, FRAGCOORD.xy);
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}
