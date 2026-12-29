// Buildings without `discard` (low quality): on phone GPUs a shader that can discard loses early depth testing
// for every building pixel. The car behind a building still shows as a silhouette.
shader_type spatial;
render_mode cull_back, depth_draw_opaque;

#include "res://core/city/building.gdshaderinc"
