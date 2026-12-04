shader_type spatial;
render_mode diffuse_burley;
#include "res://assets/racing/surfaces/collapse_cut.gdshaderinc"
varying vec2 world_xz;

void vertex() {
	world_xz = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

void fragment() {
	if (collapse_cut.z > 0.0 && inside_collapse(world_xz)) {
		discard;
	}
	ALBEDO = vec3(0.83, 0.83, 0.76);
	ROUGHNESS = 0.6;
}
