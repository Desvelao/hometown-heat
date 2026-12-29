// Comic material for the character model: its one surface carries a colour slot per vertex
// (tools/modelkit/models/chibi: vertex red = (slot + 0.5) / 8), tinted here per person.
shader_type spatial;
render_mode cull_back;

#include "res://core/art/toon.gdshaderinc"

uniform vec4 skin : source_color = vec4(0.945, 0.761, 0.490, 1.0);
uniform vec4 shirt : source_color = vec4(1.0, 0.176, 0.333, 1.0);
uniform vec4 trousers : source_color = vec4(0.169, 0.227, 0.404, 1.0);
uniform vec4 hair : source_color = vec4(0.231, 0.141, 0.090, 1.0);
uniform vec4 shoes : source_color = vec4(0.110, 0.110, 0.110, 1.0);
uniform vec4 accent : source_color = vec4(0.957, 0.957, 0.957, 1.0); // hats, chains: characters only

varying flat int slot;

void vertex() {
	slot = int(COLOR.r * 8.0);
}

void fragment() {
	vec4 palette[6] = {skin, shirt, trousers, hair, shoes, accent};
	ALBEDO = palette[clamp(slot, 0, 5)].rgb;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}
