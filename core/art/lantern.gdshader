// Hanging lanterns: the instance colour (MultiMesh custom data), glowing at night.
shader_type spatial;
render_mode cull_back;

#include "res://core/art/toon.gdshaderinc"

varying vec3 lamp_color;

void vertex() {
	lamp_color = INSTANCE_CUSTOM.rgb;
}

void fragment() {
	ALBEDO = toon_srgb(lamp_color);
	EMISSION = toon_srgb(lamp_color) * (0.25 + night * 1.6);
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}
