// Comic material for the vehicle models: one surface with a colour slot per vertex (vertex red =
// (slot + 0.5) / 8, tools/modelkit/models/_vehicle.py). The other channels carry the outline's normals.
shader_type spatial;
render_mode cull_back;

#include "res://core/art/toon.gdshaderinc"

uniform vec4 paint : source_color = vec4(0.30, 0.56, 0.84, 1.0);
uniform vec4 cabin : source_color = vec4(0.23, 0.42, 0.63, 1.0);
uniform vec4 glass : source_color = vec4(0.373, 0.827, 1.0, 1.0);
uniform vec4 tyre : source_color = vec4(0.11, 0.11, 0.11, 1.0);
uniform vec4 lamp : source_color = vec4(1.0, 0.965, 0.784, 1.0);
uniform vec4 trim : source_color = vec4(0.23, 0.24, 0.27, 1.0);
uniform vec4 accent : source_color = vec4(0.957, 0.957, 0.957, 1.0);
uniform vec4 tail : source_color = vec4(1.0, 0.176, 0.333, 1.0);

varying flat int slot;

void vertex() {
	slot = int(COLOR.r * 8.0);
}

void fragment() {
	vec4 palette[8] = {paint, cabin, glass, tyre, lamp, trim, accent, tail};
	int s = clamp(slot, 0, 7);
	ALBEDO = palette[s].rgb;
	EMISSION = (s == 4 || s == 7) ? palette[s].rgb * night * 1.6 : vec3(0.0); // lamps at night
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}
