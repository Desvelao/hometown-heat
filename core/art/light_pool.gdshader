// Painted night light (core/art/night_lights.gd): a flat quad added over the ground, round (lamps) or one or
// two cones (headlights), its faint edge broken into halftone dots. No real light, so it costs only overdraw.
shader_type spatial;
render_mode blend_add, unshaded, depth_draw_never, cull_disabled, fog_disabled, shadows_disabled;

#include "res://core/art/toon.gdshaderinc"

uniform vec3 tint = vec3(1.0); // sRGB, times the instance colour
uniform float strength = 0.35;
uniform int beams = 0; // 0 round pool, 1 or 2 headlight cones (UV.y = 1 at the car)

float cone(vec2 uv, float centre, float width) {
	float far = 1.0 - uv.y;
	float across = abs(uv.x - centre) / (width * mix(0.3, 1.0, far));
	return (1.0 - smoothstep(0.6, 1.0, across)) * (1.0 - smoothstep(0.35, 1.0, far)) * smoothstep(0.0, 0.06, far);
}

void fragment() {
	float a;
	if (beams == 0) {
		a = 1.0 - smoothstep(0.3, 1.0, length(UV * 2.0 - 1.0));
	} else if (beams == 1) {
		a = cone(UV, 0.5, 0.5);
	} else {
		a = max(cone(UV, 0.31, 0.31), cone(UV, 0.69, 0.31));
	}
	// The faint rim prints as dots, shrinking to nothing.
	if (a < 0.5) {
		a = mix(a, toon_dots(FRAGCOORD.xy, a * 1.2) * 0.45, toon_halftone);
	}
	vec3 color = toon_srgb(tint * COLOR.rgb);
	float power = strength;
	if (OUTPUT_IS_SRGB) {
		// The compatibility renderer adds in sRGB, where light on the blue night turns grey: warm it up.
		color = pow(color, vec3(4.0));
		power *= 1.3;
	}
	ALBEDO = color;
	ALPHA = a * power * night;
}
