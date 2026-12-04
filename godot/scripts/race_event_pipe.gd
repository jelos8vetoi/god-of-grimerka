## Динамическое событие «ПРОРЫВ ТРУБЫ» (RaceData.EVENTS["pipe_burst"]).
## prep — из асфальта сочится вода, растёт лужа; warn — мигает оранжевое кольцо там, где ударит струя;
## active — вертикальная струя: кто въехал в неё по земле, того подбрасывает (готовый вертикальный толчок
## гонщика pop_v — как у пара теплотрассы: управление в воздухе, прыжок и двойной прыжок не трогаются;
## ramp_air включается, так что в будущем к этому подключатся трюки и комбо). Один раз за струю на гонщика.
## end — струя опадает. Струя занимает часть дороги: объехать можно всегда (RaceData.EVENTS — radius, edge).
extends RaceEvent

const WATER := Color(0.55, 0.8, 1.0, 0.75)
const WARN := Color(1.0, 0.55, 0.1, 0.9)

var jet_pos := Vector3.ZERO
var puddle: MeshInstance3D
var rim: MeshInstance3D
var rim2: MeshInstance3D
var seep: CPUParticles3D
var spray: CPUParticles3D
var rain: CPUParticles3D
var column: MeshInstance3D
var column_m: ShaderMaterial
var film_m: ShaderMaterial
var chevrons: Array[MeshInstance3D] = []
var launched := 0               # сколько раз подбросило (для проверки)

func _build() -> void:
	var edge := float(cfg["edge"])
	var room := maxf(0.0, half - edge)
	var lat := rng.randf_range(-room, room)
	jet_pos = road_at(0.0, lat)
	global_position = jet_pos
	puddle = race.fx.flat(self, "circle_05", Color(0.25, 0.42, 0.6, 0.0), 0.4, 0.04, false)
	rim = race.fx.flat(self, "circle_03", Color(WARN.r, WARN.g, WARN.b, 0.0), float(cfg["radius"]) / 0.42, 0.07, false)
	rim2 = race.fx.flat(self, "circle_02", Color(WARN.r, WARN.g, WARN.b, 0.0), float(cfg["radius"]) * 1.6 / 0.42, 0.06, false)
	seep = _parts(18, 0.7, 1.0, 2.2, 25.0, 0.06, 0.4)
	spray = _parts(90, 1.1, 13.0, 17.0, 6.0, 0.16, float(cfg["radius"]) * 0.35)
	rain = _parts(70, 1.3, 3.0, 6.0, 70.0, 0.1, 0.4)
	rain.position.y = 6.55
	rain.direction = Vector3.DOWN
	var cm := CylinderMesh.new()
	cm.top_radius = 0.53
	cm.bottom_radius = 0.35
	cm.height = 1.0
	cm.radial_segments = 24
	cm.rings = 5
	column_m = ShaderMaterial.new()
	column_m.shader = preload("res://assets/racing/surfaces/pipe_plume.gdshader")
	column = MeshInstance3D.new()
	column.mesh = cm
	column.material_override = column_m
	column.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	column.visible = false
	add_child(column)

	var film := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(4.6, 6.1)
	film.mesh = plane
	film_m = ShaderMaterial.new()
	film_m.shader = preload("res://assets/racing/surfaces/pipe_wet.gdshader")
	film.material_override = film_m
	film.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(film)
	var horizontal := Vector3(tan.x, 0, tan.z).normalized()
	film.basis = Basis(Vector3.UP, atan2(horizontal.x, horizontal.z))
	film.position = Vector3.UP * 0.031
	for j in 3:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for point: Vector3 in [Vector3(-0.88,-0.17,0), Vector3(0,0.43,0), Vector3(0,0.15,0),
				Vector3(-0.88,-0.17,0),Vector3(0,0.15,0),Vector3(-0.88,-0.43,0),
				Vector3(0.88,-0.17,0),Vector3(0,0.15,0),Vector3(0,0.43,0),
				Vector3(0.88,-0.17,0),Vector3(0.88,-0.43,0),Vector3(0,0.15,0)]:
			st.add_vertex(point)
		var marker := MeshInstance3D.new()
		marker.mesh = st.commit()
		marker.position.y = 1.17 + float(j) * 0.80
		marker.position.z = 0.60
		marker.rotation.y = atan2(tan.x,tan.z)
		var marker_m := RaceEvent.glow_mat(Color(0.28, 0.93, 1.0, 0.0), 0.8)
		marker_m.cull_mode = BaseMaterial3D.CULL_DISABLED
		marker.material_override = marker_m
		marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		marker.hide()
		add_child(marker)
		chevrons.append(marker)

func _parts(n: int, life: float, v0: float, v1: float, spread: float, size: float, area: float) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.amount = n
	p.lifetime = life
	p.emitting = false
	p.local_coords = false
	p.direction = Vector3.UP
	p.spread = spread
	p.initial_velocity_min = v0
	p.initial_velocity_max = v1
	p.gravity = Vector3(0, -16.0, 0)
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = area
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.4
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 0.9))
	g.set_color(1, Color(1, 1, 1, 0.0))
	p.color_ramp = g
	var m := SphereMesh.new()
	m.radius = size
	m.height = size * 2.0
	m.radial_segments = 6
	m.rings = 3
	var mat := RaceEvent.glow_mat(WATER, 0.4)
	mat.vertex_color_use_as_albedo = true
	m.material = mat
	p.mesh = m
	add_child(p)
	return p

func _enter(st: String) -> void:
	match st:
		"prep":
			seep.emitting = true
		"warn":
			seep.amount = 30
		"active":
			seep.emitting = false
			spray.emitting = true
			rain.emitting = true
			column.visible = true
			race.fx.pillar(jet_pos, 8.0, Color(0.85, 0.95, 1.0, 0.9), "smoke_04", 0.9)
			race.fx.dust(jet_pos + Vector3(0, 0.3, 0), 14, Color(0.8, 0.92, 1.0, 0.85), 1.8, 0.2)
			if race.sound_on and race.main != null and race.local != null and race.local.global_position.distance_to(jet_pos) < 60.0:
				race.main.sfx("sfx_wave", -6.0, 0.6)
			set_danger([[jet_pos, float(cfg["radius"]) + 1.0]])
		"end":
			spray.emitting = false
			rain.emitting = false

func _tick(dt: float) -> void:
	var R := float(cfg["radius"])
	var pulse := 0.5 + 0.5 * sin(age * 12.0)
	var film := stage_u() if stage == "prep" else (1.0 - stage_u() if stage == "end" else 1.0)
	film_m.set_shader_parameter("amount", film)
	for index in chevrons.size():
		var marker := chevrons[index]
		marker.visible = stage in ["warn", "active"]
		var lift := fposmod(age * 1.14 + float(index) / 3.0, 1.0)
		marker.position.y = 0.82 + lift * 3.6
		_alpha(marker, clampf(sin(lift * PI) * (0.63 if stage == "active" else 0.82), 0.0, 1.0))
	match stage:
		"prep":
			var u := stage_u()
			_alpha(puddle, 0.7 * u)
			puddle.scale = Vector3.ONE * lerpf(0.4, R * 1.5 / 0.42 * 0.5, u)
		"warn":
			_alpha(puddle, 0.7)
			_alpha(rim, 0.35 + 0.6 * pulse)
			_alpha(rim2, 0.25 * pulse)
			if danger.is_empty():
				set_danger([[jet_pos, R + 1.0]])
		"active":
			var u2 := clampf(stage_t() / 0.25, 0.0, 1.0)
			var h := 8.0 * u2 * (0.94 + 0.06 * sin(age * 23.0))
			column.scale = Vector3(1.0 + 0.08 * sin(age * 31.0), maxf(0.01, h), 1.0 + 0.08 * cos(age * 27.0))
			column.position.y = h * 0.5
			_alpha(rim, 0.25 + 0.3 * pulse)
			_alpha(rim2, 0.0)
			if u2 >= 0.6:
				_launch()
		"end":
			var u3 := stage_u()
			var h2 := 8.0 * (1.0 - u3)
			column.scale = Vector3(1.0 - 0.5 * u3, maxf(0.01, h2), 1.0 - 0.5 * u3)
			column.position.y = h2 * 0.5
			column_m.set_shader_parameter("flow", 1.0 - u3)
			_alpha(rim, 0.3 * (1.0 - u3))
			_alpha(puddle, 0.7 * (1.0 - u3))
			if u3 > 0.5:
				set_danger([])

## въехал в струю по земле — вверх; повторно в той же струе — нет
func _launch() -> void:
	var reach := float(cfg["radius"]) + float(RaceData.PHYS["radius"]) * 0.6
	for r in race.riders:
		if r.disconnected or hits.has(r.slot):
			continue
		if not (race.authority or r == race.local):
			continue
		var d: Vector3 = r.global_position - jet_pos
		if absf(d.y) > 2.0:
			continue
		d.y = 0.0
		if d.length() < reach and r.is_on_floor():
			hits[r.slot] = true
			r.pop_v = float(cfg["impulse"])
			r.air_src = "geyser"                   # источник взлёта для бонуса при чистой посадке
			launched += 1
			r.ev("geyser", 0)

func _alpha(mi: MeshInstance3D, a: float) -> void:
	if mi != null and mi.material_override is StandardMaterial3D:
		(mi.material_override as StandardMaterial3D).albedo_color.a = clampf(a, 0.0, 1.0)
