// Drawn on a box just larger than the car, only where something in front covers it (inverted depth test),
// so a car hidden behind a building still shows as a bright shape. The car itself sits inside the box and
// can never trigger it.
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_back, depth_test_inverted, shadows_disabled;

uniform vec4 tint : source_color = vec4(1.0, 0.76, 0.24, 0.85);

void fragment() {
	ALBEDO = tint.rgb;
	ALPHA = tint.a;
}
