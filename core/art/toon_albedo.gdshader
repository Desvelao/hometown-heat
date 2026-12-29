// One-colour comic material (car parts).
shader_type spatial;
render_mode cull_back;

#include "res://core/art/toon.gdshaderinc"

uniform vec4 albedo : source_color = vec4(1.0);
uniform float glow = 0.0; // lamps and headlights: how much they light up at night

void fragment() {
	ALBEDO = albedo.rgb;
	EMISSION = albedo.rgb * glow * night * 1.6;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}
