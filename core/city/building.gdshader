// Buildings with the see-through fade (high quality): building.gdshaderinc.
shader_type spatial;
render_mode cull_back, depth_draw_opaque;

#define SEE_THROUGH
#include "res://core/city/building.gdshaderinc"
