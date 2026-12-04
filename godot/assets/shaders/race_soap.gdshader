shader_type spatial;
render_mode cull_disabled, depth_draw_opaque;

void fragment() {
	vec2 point = UV * 2.0 - 1.0;
	float radius = length(point);
	if (radius > 1.0) { discard; }
	float ripple = sin(radius * 28.0 - TIME * 1.7 + sin(atan(point.y, point.x) * 5.0) * 0.46);
	float sheen = pow(max(0.0, sin(dot(point, vec2(7.5, 4.1)) + TIME * 0.64)), 9.0);
	float foam = smoothstep(0.83, 0.96, radius);
	vec3 soap = mix(vec3(0.11, 0.38, 0.42), vec3(0.35, 0.73, 0.68), 0.21 + max(ripple, 0.0) * 0.25);
	ALBEDO = mix(soap + sheen * 0.25, vec3(0.84, 0.94, 0.72), foam * 0.76);
	ROUGHNESS = 0.24;
	SPECULAR = 0.59;
	EMISSION = ALBEDO * (0.18 + foam * 0.13);
}
