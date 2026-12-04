shader_type spatial;
render_mode diffuse_burley;

uniform sampler2D ground_color : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D ground_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D ground_rough : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D gravel_color : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D gravel_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D gravel_rough : filter_linear_mipmap_anisotropic, repeat_enable;
uniform float frost = 0.0;
uniform vec4 tint : source_color = vec4(1.0);
uniform bool forest_mix = false;
uniform sampler2D forest_color : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D forest_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D forest_rough : filter_linear_mipmap_anisotropic, repeat_enable;

#include "res://assets/racing/surfaces/collapse_cut.gdshaderinc"
varying vec2 world_xz;

void vertex() {
	world_xz = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

void fragment() {
	if (collapse_cut.z > 0.0 && inside_collapse(world_xz)) {
		discard;
	}
	vec2 grass_uv = world_xz / 2.10;
	vec2 stone_uv = world_xz / 1.10;
	// Mix real ground and gravel maps using a broad sample of the ground's roughness.
	float patches = textureLod(ground_rough, world_xz / 36.0 + vec2(0.23, 0.58), 3.8).r;
	float stone = smoothstep(0.42, 0.55, patches);
	vec3 grass = texture(ground_color, grass_uv).rgb;
	grass = mix(vec3(dot(grass, vec3(0.2126, 0.7152, 0.0722))), grass, 0.64) * vec3(0.73, 0.78, 0.64);
	vec3 gravel = texture(gravel_color, stone_uv).rgb * vec3(0.82, 0.78, 0.69);
	vec3 base_color = mix(grass, gravel, stone) * mix(0.80, 1.13, patches);
	vec3 relief = mix(texture(ground_normal, grass_uv).rgb, texture(gravel_normal, stone_uv).rgb, stone);
	float forest_weight = 0.0;
	float rough = mix(0.78, 1.0, mix(texture(ground_rough, grass_uv).r, texture(gravel_rough, stone_uv).r, stone));
	base_color *= tint.rgb;
	if (forest_mix) {
		float pines = smoothstep(745.0, 812.0, world_xz.x + 37.0 * (patches - 0.45));
		forest_weight = pines;
		vec2 forest_uv = world_xz / 3.05;
		base_color = mix(base_color, texture(forest_color, forest_uv).rgb * vec3(0.70, 0.76, 0.65), pines);
		relief = mix(relief, texture(forest_normal, forest_uv).rgb, pines);
		rough = mix(rough, texture(forest_rough, forest_uv).r, pines);
	}
	ALBEDO = mix(base_color, vec3(0.69, 0.74, 0.79), frost * 0.84);
	NORMAL_MAP = relief;
	NORMAL_MAP_DEPTH = mix(mix(0.55, 0.36, forest_weight), 0.28, frost);
	ROUGHNESS = rough;
}
