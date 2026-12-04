shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, diffuse_burley;

uniform float flow : hint_range(0.0, 1.0) = 1.0;
uniform float edge_softness : hint_range(0.0, 1.0) = 0.72;

float filament(vec2 uv) {
	float wobble = 0.34 * sin(uv.y * 11.0 - TIME * 9.0);
	float threads = 0.5 + 0.5 * sin((uv.x * 23.0 + wobble) * 6.28318);
	float crest = 0.5 + 0.5 * sin(uv.y * 54.0 - TIME * 27.0 + uv.x * 19.0);
	float droplets = 0.5 + 0.5 * sin(uv.y * 79.0 - TIME * 43.0 - uv.x * 32.0);
	return mix(threads, max(crest, droplets * 0.69), 0.55);
}

void fragment() {
	float t = clamp(1.0 - UV.y, 0.0, 1.0);
	float moving = filament(vec2(UV.x, t));
	float pressure = (1.0 - smoothstep(0.61, 0.99, t)) * smoothstep(0.0, 0.12, t);
	float foam = smoothstep(0.43, 0.94, moving) * pressure;
	vec3 ice = vec3(0.70, 0.91, 0.98);
	ALBEDO = mix(vec3(0.18, 0.62, 0.73), ice, foam);
	EMISSION = ice * (foam * 0.33 + 0.15);
	ROUGHNESS = 0.20 + foam * 0.21;
	SPECULAR = 0.5;
	ALPHA = flow * (0.25 + 0.50 * foam) * pressure * edge_softness;
}
