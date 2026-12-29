// The building shader (building.gdshader with SEE_THROUGH, building_low.gdshader without).
// Buildings, merged per chunk (style E). Vertex data from ChunkBuilder:
//   COLOR  roof colour (sRGB)
//   UV     (kind, building height): kind 0 residential, 1 commercial, 2 office, 3 industrial, 4 civic,
//          5 roof prop (flat, no windows), 9 outline (black)
//   UV2    walls: (metres along the wall, metres up); roofs and props: (-1, -1)
// Walls are the roof colour darkened, with procedural windows per floor. Surfaces between the camera and the
// car fade out in a dithered circle around it (`occlusion_focus`, set by FollowCam).
#include "res://core/art/toon.gdshaderinc"

#ifdef SEE_THROUGH
global uniform vec3 occlusion_focus;
uniform float radius : hint_range(0.0, 1.0) = 0.16; // fraction of the screen height
uniform float max_fade : hint_range(0.0, 1.0) = 0.85; // < 1 leaves a faint ghost of the building
uniform float margin = 1.5; // metres: only surfaces this much nearer the camera than the car fade
#endif

const float FLOOR = 3.2;
const vec3 INK = vec3(0.067);
const vec3 LIT = vec3(1.0, 0.902, 0.502); // #ffe680
const vec3 GLASS = vec3(0.373, 0.827, 1.0); // #5fd3ff

float bayer4(vec2 p) {
	const float m[16] = { 0.0, 8.0, 2.0, 10.0, 12.0, 4.0, 14.0, 6.0, 3.0, 11.0, 1.0, 9.0, 15.0, 7.0, 13.0, 5.0 };
	int x = int(mod(p.x, 4.0));
	int y = int(mod(p.y, 4.0));
	return (m[y * 4 + x] + 0.5) / 16.0;
}

float hash(vec3 p) {
	return fract(sin(dot(p, vec3(12.9898, 78.233, 37.719))) * 43758.5453);
}

// 0 outside, 1 frame, 2 pane, for a rectangle [lo, hi] (metres, cell space) with a frame `f` metres thick.
float pane(vec2 p, vec2 lo, vec2 hi, float f) {
	if (any(lessThan(p, lo)) || any(greaterThan(p, hi))) {
		return 0.0;
	}
	if (any(lessThan(p, lo + f)) || any(greaterThan(p, hi - f))) {
		return 1.0;
	}
	return 2.0;
}

vec3 facade(vec3 wall, float kind, float height, vec2 w) {
	float storey = floor(w.y / FLOOR);
	float y = w.y - storey * FLOOR;
	if (w.y > height - 1.0) {
		return wall; // parapet
	}
	float cell = kind > 1.5 && kind < 2.5 ? 2.4 : (kind > 3.5 ? 2.8 : 3.0);
	float col = floor(w.x / cell);
	float x = w.x - col * cell;
	float k = 0.0;
	if (storey < 0.5 && kind < 1.5 && kind > 0.5) {
		k = pane(vec2(mod(w.x, 4.0), y), vec2(0.3, 0.4), vec2(3.7, 2.7), 0.14); // shopfront
	} else if (kind > 1.5 && kind < 2.5) {
		k = pane(vec2(x, y), vec2(0.0, 0.7), vec2(cell, 2.8), 0.1); // office glass ribbon
	} else if (kind > 2.5 && kind < 3.5) {
		k = storey * FLOOR + FLOOR > height - 1.0 ? pane(vec2(x, y), vec2(0.3, 1.6), vec2(cell - 0.3, 2.5), 0.12) : 0.0;
	} else if (kind > 3.5) {
		k = pane(vec2(x, y), vec2(0.8, 0.5), vec2(cell - 0.8, 2.9), 0.12); // civic: tall windows
	} else {
		k = pane(vec2(x, y), vec2(0.85, 0.9), vec2(cell - 0.85, 2.6), 0.13);
	}
	if (k > 1.5) {
		// At night more windows are lit (and glow, see fragment()).
		return hash(vec3(col, storey, height)) > mix(0.55, 0.35, night) ? toon_srgb(LIT) : toon_srgb(GLASS) * (1.0 - 0.7 * night);
	}
	return k > 0.5 ? toon_srgb(INK) : wall;
}

void fragment() {
	vec3 roof = toon_srgb(COLOR.rgb);
	float kind = UV.x;
	if (kind > 8.5) {
		ALBEDO = toon_srgb(INK);
	} else if (UV2.x < -0.5) {
		ALBEDO = roof;
	} else {
		ALBEDO = facade(roof * 0.62, kind, UV.y, UV2);
		if (night > 0.0 && ALBEDO == toon_srgb(LIT)) {
			EMISSION = ALBEDO * night * 1.2;
		}
	}
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;

#ifdef SEE_THROUGH
	// Perspective only: directional shadow passes are orthographic, so shadows keep their full shape.
	if (PROJECTION_MATRIX[3][3] == 0.0 && radius > 0.0 && max_fade > 0.0) {
		vec3 focus = (VIEW_MATRIX * vec4(occlusion_focus, 1.0)).xyz;
		if (-VERTEX.z < -focus.z - margin) {
			vec4 fc = PROJECTION_MATRIX * vec4(focus, 1.0);
			vec4 pc = PROJECTION_MATRIX * vec4(VERTEX, 1.0);
			float dist = length((pc.xy / pc.w - fc.xy / fc.w) * 0.5 * VIEWPORT_SIZE);
			float r = radius * VIEWPORT_SIZE.y;
			if (bayer4(FRAGCOORD.xy) < smoothstep(r, r * 0.6, dist) * max_fade) {
				discard;
			}
		}
	}
#endif
}
