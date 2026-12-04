shader_type canvas_item;
render_mode unshaded;

uniform vec4 metal : source_color;
uniform vec4 rim : source_color;
uniform vec4 aura : source_color;
uniform float opacity = 1.0;
uniform float sweep = -1.0;
uniform float fragment_side = 0.0;
uniform float glow_strength = 0.6;

// Reserve room for the halo without scaling the glyph itself.
const float PADDING = 14.0;

void vertex() {
	VERTEX += (UV - vec2(0.5)) * (2.0 * PADDING);
}

void fragment() {
	vec2 px = TEXTURE_PIXEL_SIZE * 2.0;
	vec2 glyph_uv = (UV - vec2(0.5)) * (vec2(1.0) + px * (2.0 * PADDING)) + 0.5;
	float shape = texture(TEXTURE, glyph_uv).a;
	float upper = texture(TEXTURE, glyph_uv - px * vec2(0.9, 1.3)).a;
	float lower = texture(TEXTURE, glyph_uv + px * vec2(0.9, 1.3)).a;
	float left = texture(TEXTURE, glyph_uv + px * vec2(-1.3, 0.35)).a;
	float right = texture(TEXTURE, glyph_uv + px * vec2(1.3, -0.35)).a;
	float edge = max(max(upper, lower), max(left, right));
	float relief = max(shape - upper, 0.0);
	float occlusion = max(shape - lower, 0.0);
	float hairline = max(shape - texture(TEXTURE, glyph_uv - px * vec2(0.32, 0.4)).a, 0.0);
	float shadow = max(texture(TEXTURE, glyph_uv - px * vec2(-1.5, 3.2)).a, edge * 0.55);

	float axis = glyph_uv.y + 0.30 * glyph_uv.x;
	float facets = mix(0.78, 0.24, smoothstep(0.43, 0.66, axis));
	facets += 0.46 * smoothstep(0.69, 0.99, axis);
	facets += 0.30 * smoothstep(0.38, 0.41, axis) * (1.0 - smoothstep(0.41, 0.46, axis));
	float brush = sin(glyph_uv.y / TEXTURE_PIXEL_SIZE.y * 1.76 + glyph_uv.x * 32.0) * 0.018;
	vec3 face = mix(metal.rgb * 0.33, metal.rgb, facets + brush);
	face += rim.rgb * 0.042;
	face = mix(face, rim.rgb * 0.75, min(0.30, facets * 0.32));
	face = mix(face, rim.rgb, relief * 0.85);
	face = mix(face, metal.rgb * vec3(0.28, 0.26, 0.23) + rim.rgb * 0.15, occlusion * 0.63);
	face += rim.rgb * (0.32 * hairline);
	float streak = 1.0 - smoothstep(0.0, 0.08, abs(axis - sweep));
	face = mix(face, mix(vec3(1.0), rim.rgb, 0.25), 0.60 * streak * shape);

	vec3 outer = mix(vec3(0.019, 0.022, 0.031), aura.rgb * 0.66, max(edge - shape, 0.0) * 0.75);
	vec4 result = vec4(mix(outer, face, shape), max(shadow * 0.7, max(shape, edge * 0.74)) * opacity);
	float seam = glyph_uv.x - (0.16 + glyph_uv.y * 0.67 + floor(glyph_uv.y * 9.0) * 0.007);
	if (fragment_side != 0.0) {
		result.a *= smoothstep(0.0, 0.002, seam * fragment_side);
		float cut = (1.0 - smoothstep(0.0, 0.012, abs(seam))) * shape;
		result.rgb = mix(result.rgb, rim.rgb, cut * 0.85);
	} else if (shape < 0.995) {
		// Four concentric samples approximate an exponential scattering profile.
		float scatter = 0.0;
		for (int ring = 0; ring < 4; ring++) {
			float radius = 2.0 + 2.8 * float(ring);
			float weight = exp(-radius / 4.1);
			for (int tap = 0; tap < 8; tap++) {
				float angle = (float(tap) + float(ring) * 0.5) * 0.785398;
				vec2 sample_uv = glyph_uv + vec2(cos(angle), sin(angle)) * radius * px;
				scatter += texture(TEXTURE, sample_uv).a * weight;
			}
		}
		float halo = (1.0 - exp(-scatter * 0.22 * glow_strength)) * opacity;
		vec3 light = mix(aura.rgb, rim.rgb, 0.24 + 0.18 * edge);
		float behind = halo * (1.0 - result.a);
		result.rgb = (result.rgb * result.a + light * behind) / max(result.a + behind, 0.001);
		result.a += behind;
	}
	COLOR = result;
}
