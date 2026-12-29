// Comic cel shading shared by the game's materials (style E): two hard light bands, a halftone dot screen in
// the shadow band, no specular. `toon_halftone` (project.godot, shader_globals) is 0 on the "low" quality.
global uniform float toon_halftone;
global uniform float wet; // 0 dry .. 1 soaked (core/world/weather.gd): darker, puddles on the ground
global uniform float night; // 0 day .. 1 night (core/world/day_night.gd): lamps and windows glow

// sRGB colour constants and vertex colours -> the renderer's working space.
vec3 toon_srgb(vec3 c) {
	if (!OUTPUT_IS_SRGB) {
		return mix(pow((c + vec3(0.055)) * (1.0 / 1.055), vec3(2.4)), c * (1.0 / 12.92), lessThan(c, vec3(0.04045)));
	}
	return c;
}

// 1 inside a dot of a 45° screen-space grid (6 px cells), dot radius `size` (0..0.7 of a cell).
float toon_dots(vec2 frag, float size) {
	vec2 p = mat2(vec2(0.7071, 0.7071), vec2(-0.7071, 0.7071)) * frag / 6.0;
	return step(length(fract(p) - 0.5), size);
}

float toon_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	vec4 h = fract(sin(vec4(dot(i, vec2(127.1, 311.7)), dot(i + vec2(1.0, 0.0), vec2(127.1, 311.7)),
			dot(i + vec2(0.0, 1.0), vec2(127.1, 311.7)), dot(i + vec2(1.0, 1.0), vec2(127.1, 311.7)))) * 43758.5453);
	return mix(mix(h.x, h.y, f.x), mix(h.z, h.w, f.x), f.y);
}

// Painted puddles on a flat surface in the rain: flat patches of reflected sky with a hard edge, a halftone rim
// round them. `color` is the surface's albedo (linear or sRGB, as the renderer works); `at` world x/z in metres.
vec3 toon_wet(vec3 color, vec2 at, vec2 frag) {
	if (wet <= 0.0) {
		return color;
	}
	float n = toon_noise(at * 0.22) * 0.7 + toon_noise(at * 0.8) * 0.3;
	float edge = 1.0 - 0.3 * wet; // the wetter, the wider the puddles
	float inside = step(edge, n);
	float rim = step(edge - 0.06, n) * (1.0 - inside) * toon_dots(frag, 0.4) * toon_halftone;
	vec3 sky = toon_srgb(vec3(0.62, 0.76, 0.95)) * (1.0 - 0.7 * night);
	return mix(color, sky, max(inside, rim) * 0.45);
}

void light() {
	float ndl = clamp(dot(NORMAL, LIGHT), 0.0, 1.0) * ATTENUATION;
	float lit = smoothstep(0.28, 0.34, ndl);
	// Lit = exactly the palette colour (the scene has no ambient light, the sun has energy 1); shadow = 60 %
	// between the dots and 30 % on them: the printed halftone look. Same result on every renderer.
	float dots = toon_dots(FRAGCOORD.xy, 0.42) * toon_halftone;
	float shade = mix(0.6 - 0.3 * dots, 1.0, lit);
	shade *= 1.0 - 0.15 * wet; // wet weather: everything a little darker
	DIFFUSE_LIGHT += LIGHT_COLOR / PI * shade;
}
