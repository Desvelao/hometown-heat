// Shop awnings: stripes of the instance colour (MultiMesh custom data) and cream, comic shading.
shader_type spatial;
render_mode cull_disabled;

#include "res://core/art/toon.gdshaderinc"

uniform float stripes = 7.0;
varying vec3 stripe_color;

void vertex() {
	stripe_color = INSTANCE_CUSTOM.rgb;
}

void fragment() {
	float s = step(0.5, fract(UV.x * stripes));
	ALBEDO = mix(toon_srgb(stripe_color), toon_srgb(vec3(1.0, 0.96, 0.85)), s);
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}
