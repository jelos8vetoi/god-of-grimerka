shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled;

uniform float amount : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	vec2 x = (UV - vec2(0.5)) * 2.0;
	float r = length(x) + 0.055 * sin(x.x * 31.0 + x.y * 16.0);
	float radius = 1.0 - smoothstep(0.69, 1.0, r);
	float wave = sin(57.0 * r - TIME * 10.4) * exp(-2.2 * r);
	ALBEDO = vec3(0.033, 0.067, 0.081) + vec3(0.067, 0.12, 0.15) * abs(wave);
	ROUGHNESS = 0.18 + 0.13 * abs(wave);
	SPECULAR = 0.62;
	ALPHA = amount * radius * (0.57 + 0.22 * abs(wave));
}
