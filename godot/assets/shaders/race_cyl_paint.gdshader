// Падающие баллоны события «ОСТОРОЖНО: ПАДАЮЩИЙ ГРУЗ!» (race_event_cylinders.gd): та же модель, что у предмета
// ТУРБО-БАЛЛОН, но своя сигнальная раскраска — яркость исходной текстуры переводится в красно-оранжевый корпус,
// тёмные места — в почти чёрные детали, а у концов — две светлые полосы, чтобы баллон читался издалека.
// Предмет в других режимах не меняется: материал ставится только на экземпляры события (surface override).
shader_type spatial;
render_mode cull_disabled;

uniform sampler2D src_albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D src_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform bool has_albedo = true;
uniform bool has_normal = false;
uniform vec3 body : source_color = vec3(1.0, 0.33, 0.08);
uniform vec3 body_dark : source_color = vec3(0.78, 0.1, 0.03);
uniform vec3 detail : source_color = vec3(0.07, 0.06, 0.055);
uniform vec3 band : source_color = vec3(1.0, 0.95, 0.84);
uniform vec3 axis = vec3(0.0, 1.0, 0.0);   // длинная ось модели (координаты сетки)
uniform vec2 span = vec2(-0.5, 0.5);       // её начало и конец
uniform vec2 bands = vec2(0.2, 0.8);       // где полосы (доли длины)
uniform float band_w = 0.045;
uniform float glow = 0.1;

varying float along;

void vertex() {
	along = (dot(VERTEX, axis) - span.x) / max(0.0001, span.y - span.x);
}

void fragment() {
	float l = 0.6;
	if (has_albedo) {
		vec3 c = texture(src_albedo, UV).rgb;
		l = dot(c, vec3(0.2126, 0.7152, 0.0722));
	}
	vec3 col = mix(body_dark, body, smoothstep(0.04, 0.45, l));
	col = mix(detail, col, smoothstep(0.012, 0.04, l));
	float b = 1.0 - smoothstep(band_w * 0.8, band_w, abs(along - bands.x));
	b = max(b, 1.0 - smoothstep(band_w * 0.8, band_w, abs(along - bands.y)));
	col = mix(col, band, b);
	ALBEDO = col;
	ROUGHNESS = mix(0.32, 0.55, b);
	METALLIC = 0.12;
	SPECULAR = 0.6;
	if (has_normal) {
		NORMAL_MAP = texture(src_normal, UV).rgb;
	}
	EMISSION = col * glow;
}
