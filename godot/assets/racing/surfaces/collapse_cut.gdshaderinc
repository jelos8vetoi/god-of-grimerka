// Visible opening shared by the road, ground and paint during the Irkutsky collapse.
uniform vec4 collapse_cut = vec4(0.0);
uniform vec2 collapse_forward = vec2(0.0, 1.0);

bool inside_collapse(vec2 position) {
	vec2 relative = position - collapse_cut.xy;
	vec2 side = vec2(-collapse_forward.y, collapse_forward.x);
	float x = dot(relative, side);
	float along = dot(relative, collapse_forward);
	float jagged = 0.19 * sin(x * 3.9) + 0.11 * sin(x * 8.7 + 1.5);
	return abs(x) < collapse_cut.z && abs(along) < collapse_cut.w + jagged;
}
