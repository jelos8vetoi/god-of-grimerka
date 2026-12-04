## Обрушение за развилкой: трещины → провал → восстановление. Видимая прорезь строится
## в том же объёме, где фаза down включает существующий блокиратор главной ветки.
extends RaceEvent

const AMBER := Color(1.0, 0.6, 0.08)
const RED := Color(1.0, 0.12, 0.08)

var phase := "crack"
var phase_t := 0.0
var phase_len := 4.0
var block_s := 0.0               # середина провала на главной дороге (м по пути)
var block_pos := Vector3.ZERO
var block_tan := Vector3.FORWARD
var block_w := 10.0
var body: StaticBody3D
var shape: CollisionShape3D
var crack: MeshInstance3D
var crack_m: StandardMaterial3D
var cavity: Node3D
var debris: Array[MeshInstance3D] = []
var collapse_width := 0.0
var lamps: Array = []
var lamp_m: StandardMaterial3D
var signs: Array = []
var holds := 0                   # сколько кадров ждал, пока главная освободится (для проверки)
var phases_seen: Array = []

## можно ли на этой трассе: есть срезка, и в месте провала она далеко от главной дороги
static func possible(tr: RaceTrack) -> bool:
	if tr.SP.size() < 2:
		return false
	var C: Dictionary = RaceData.EVENTS["collapse"]
	for k in 3:
		var p := tr.point(tr.short_from + float(C["at"]) + (float(k) - 1.0) * float(C["len"]) * 0.5)
		for q in tr.SP:
			if (q - p).length() < float(C["sep_min"]):
				return false
	return true

func _build() -> void:
	var tr: RaceTrack = race.track
	block_s = tr.short_from + float(cfg["at"])
	var rd := road_lerp(block_s)
	block_pos = rd[0]
	block_tan = (rd[1] as Vector3).normalized()
	block_w = float(rd[2]) * 2.0 + RaceTrack.SHOULDER * 2.0 + 2.0
	global_position = block_pos
	var rt := block_tan.cross(Vector3.UP).normalized()
	collapse_width = block_w * 0.5
	_make_damage(rt)
	# мигалки на краю провала со стороны развилки
	lamp_m = RaceEvent.glow_mat(AMBER, 4.0)
	var edge := block_pos - block_tan * (float(cfg["len"]) * 0.5 + 0.6)
	for k in 5:
		var l := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.2
		sm.height = 0.4
		sm.material = lamp_m
		l.mesh = sm
		add_child(l)
		l.global_position = edge + rt * ((float(k) / 4.0 - 0.5) * (block_w - 3.0)) + Vector3(0, 0.9, 0)
		lamps.append(l)
	# Таблички в двух точках, пока объезд открыт.
	_sign(edge + rt * (collapse_width - 1.5) + Vector3(0, 1.5, 0), block_tan, "ПРОВАЛ", Color("#b73828"))
	var fk := road_lerp(tr.short_from - 25.0)
	var into := (tr.SP[tr.short_point(12.0)] - (fk[0] as Vector3))
	into.y = 0.0
	var arrow := "ОБЪЕЗД →" if into.dot((fk[1] as Vector3).cross(Vector3.UP)) > 0.0 else "← ОБЪЕЗД"
	_sign((fk[0] as Vector3) + Vector3(0, 4.45, 0), fk[1], arrow, Color("#155484"))
	# тело: стенка через всю главную дорогу с обочинами; включается только в фазе down
	body = StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	shape = CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(block_w, 3.0, float(cfg["len"]))
	shape.shape = bs
	shape.disabled = true
	body.add_child(shape)
	add_child(body)
	body.global_transform = Transform3D(Basis(rt, Vector3.UP, rt.cross(Vector3.UP)).orthonormalized(), block_pos + Vector3(0, 1.5, 0))
	phase_len = float(cfg["crack_t"])
	stage = "warn"
	phases_seen.append("crack")

func _make_damage(rt: Vector3) -> void:
	var chip_rng := RandomNumberGenerator.new()
	chip_rng.seed = rng.seed + 1473
	var length := float(cfg["len"])
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for j in 17:
		var x := lerpf(-collapse_width + 0.28, collapse_width - 0.28, float(j) / 16.0)
		var p := Vector2(x, chip_rng.randf_range(-1.6, 1.6))
		for k in chip_rng.randi_range(2, 5):
			var next := p + Vector2(chip_rng.randf_range(-0.74, 0.74), chip_rng.randf_range(0.30, 0.87) * (1.0 if j % 2 == 0 else -1.0))
			next.x = clampf(next.x, -collapse_width, collapse_width)
			var offset := (next - p).orthogonal().normalized() * lerpf(0.098, 0.022, float(k) / 5.0)
			for point: Vector2 in [p + offset, p - offset, next + offset * 0.52, p - offset, next - offset * 0.52, next + offset * 0.52]:
				var road := road_lerp(block_s + point.y)
				var across := (road[1] as Vector3).cross(Vector3.UP).normalized()
				st.add_vertex((road[0] as Vector3) - block_pos + across * point.x + Vector3.UP * 0.049)
			p = next
	crack_m = RaceEvent.glow_mat(Color(0.021, 0.014, 0.012, 0.0))
	crack_m.cull_mode = BaseMaterial3D.CULL_DISABLED
	crack = MeshInstance3D.new()
	crack.mesh = st.commit()
	crack.material_override = crack_m
	crack.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(crack)

	cavity = Node3D.new()
	cavity.basis = Basis(-rt, Vector3.UP, Vector3.UP.cross(rt)).orthonormalized()
	add_child(cavity)
	cavity.hide()
	var soil := StandardMaterial3D.new()
	soil.albedo_color = Color("#46382b")
	soil.roughness = 0.97
	soil.cull_mode = BaseMaterial3D.CULL_DISABLED
	var base := RaceEvent.glow_mat(Color("#201b19"))
	_crate(cavity, Vector3(0, -2.40, 0), Vector3(block_w + 0.4, 0.18, length + 0.65), base)
	for side in [-1.0, 1.0]:
		_crate(cavity, Vector3(side * (collapse_width + 0.12), -1.24, 0),
			Vector3(0.26, 2.35, length + 0.60), soil)
		# Retaining faces just beneath the chipped surface. The actual hole is cut from three materials.
		for j in 9:
			var x := lerpf(-collapse_width + 0.60, collapse_width - 0.60, float(j) / 8.0)
			var edge := length * 0.5 + chip_rng.randf_range(0.10, 0.28)
			var face := _crate(cavity, Vector3(x, -1.19, side * edge), Vector3(block_w / 8.5, 2.40, 0.28), soil)
			face.rotation.z = chip_rng.randf_range(-0.12, 0.12)
			face.rotation.x = side * -0.035
	var asphalt := StandardMaterial3D.new()
	asphalt.albedo_color = Color("#262932")
	asphalt.roughness = 0.92
	for i in 16:
		var x := chip_rng.randf_range(-collapse_width + 0.6, collapse_width - 0.6)
		var z := chip_rng.randf_range(-length * 0.40, length * 0.40)
		var shard := _crate(cavity, Vector3(x, 0, z),
			Vector3(chip_rng.randf_range(0.33, 1.41), chip_rng.randf_range(0.11, 0.28), chip_rng.randf_range(0.46, 1.45)),
			asphalt if i % 4 != 0 else soil)
		shard.set_meta("lag", chip_rng.randf_range(0.0, 0.25))
		shard.rotation.y = chip_rng.randf_range(-PI, PI)
		debris.append(shard)
	# A low barricade gives the leading edge a high-contrast silhouette.
	var orange := RaceEvent.glow_mat(Color("#ffa821"), 0.20)
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color("#292f37")
	for j in 5:
		var x := (float(j) / 4.0 - 0.5) * (block_w - 1.0)
		_crate(cavity, Vector3(x, 0.39, -length * 0.5 - 0.54), Vector3(0.31, 0.82, 0.32), steel)
		_crate(cavity, Vector3(x, 0.73, -length * 0.5 - 0.73), Vector3(0.92, 0.22, 0.10), orange)

func _crate(holder: Node3D, at: Vector3, size: Vector3, mat: Material) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = mat
	instance.mesh = mesh
	instance.position = at
	holder.add_child(instance)
	return instance

func _sign(p: Vector3, tn: Vector3, words: String, color: Color) -> void:
	var holder := Node3D.new()
	add_child(holder)
	holder.global_position = p
	holder.rotation.y = atan2(-tn.x, -tn.z)
	holder.hide()
	var board_mat := RaceEvent.glow_mat(color, 0.08)
	var ivory := RaceEvent.glow_mat(Color("#ffe3a5"), 0.16)
	var w := 3.8 if words == "ПРОВАЛ" else 4.65
	_crate(holder, Vector3.ZERO, Vector3(w, 0.89, 0.12), ivory)
	_crate(holder, Vector3(0, 0, 0.067), Vector3(w - 0.10, 0.78, 0.045), board_mat)
	var label := Label3D.new()
	label.text = words
	label.font_size = 100
	label.outline_size = 0
	var font: Font = ThemeDB.fallback_font
	var text_width := font.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, label.font_size).x
	label.pixel_size = minf(0.57 / font.get_height(label.font_size), (w - 0.38) / text_width)
	label.position.z = 0.098
	label.modulate = Color("#fff1cc")
	holder.add_child(label)
	signs.append(holder)

## стадий по времени нет — свой цикл фаз (как у шлагбаума)
func advance(dt: float) -> void:
	if done:
		return
	age += dt
	phase_t += dt
	var host: bool = race.authority
	match phase:
		"crack":
			stage = "warn"
			if host and phase_t >= phase_len:
				if occupied():
					holds += 1
				else:
					set_phase("down")
		"down":
			stage = "active"
			if host and phase_t >= phase_len:
				set_phase("restore")
		"restore":
			stage = "end"
			if host and phase_t >= phase_len:
				set_phase("gone")
		"gone":
			stage = "done"
			done = true
			set_danger([])
			return
	_tick(dt)
	_meet_tick()

func set_phase(p: String, from_net := false) -> void:
	if p == phase:
		return
	phase = p
	phase_t = 0.0
	phases_seen.append(p)
	match p:
		"down":
			phase_len = rng.randf_range(float(cfg["down_t"][0]), float(cfg["down_t"][1]))
			shape.set_deferred("disabled", false)
			race.track.collapse_opening(block_pos, block_tan, Vector2(collapse_width, float(cfg["len"]) * 0.5))
			cavity.show()
			for index in 5:
				var dust_point := block_pos + block_tan.cross(Vector3.UP) * (float(index) - 2.0) * collapse_width * 0.36
				race.fx.dust(dust_point + Vector3.UP * 0.3, 10, Color("#b1a08a"), 1.9, 0.25)
			set_danger([[block_pos, block_w * 0.5]])

			if race.sound_on and race.main != null and race.local != null and race.local.global_position.distance_to(block_pos) < 120.0:
				race.main.sfx("sfx_boom", -4.0, 0.6)
		"restore":
			phase_len = float(cfg["restore_t"])
			_reset_opening()
			shape.set_deferred("disabled", true)
			set_danger([])
		"gone":
			shape.set_deferred("disabled", true)
	if race.track_events != null:
		race.track_events.on_stage(self, p)
		if race.authority and not from_net:
			race.track_events.send_phase(self, p)

## на главной дороге между развилкой и концом провала кто-то есть — проваливать нельзя (запер бы)
func _reset_opening() -> void:
	if is_instance_valid(race) and is_instance_valid(race.track):
		race.track.collapse_opening(block_pos, block_tan, Vector2.ZERO)
	if is_instance_valid(cavity):
		cavity.hide()

func cleanup() -> void:
	_reset_opening()
	super.cleanup()

func occupied() -> bool:
	var tr: RaceTrack = race.track
	var far := float(cfg["at"]) + float(cfg["len"]) * 0.5 + float(cfg["hold_len"])
	for r in race.riders:
		if r.disconnected or r.on_short:
			continue
		var rel := fposmod(float(r.s) - tr.short_from + tr.L * 0.5, tr.L) - tr.L * 0.5
		if rel > -3.0 and rel < far:
			return true
	return false

func blocking() -> bool:
	return phase == "down"

## путь закрыт или вот-вот закроется: все — на срезку
func forcing() -> bool:
	return phase in ["crack", "down"]

func _tick(dt: float) -> void:
	var pulse := 0.5 + 0.5 * sin(age * 8.0)
	var blink := fmod(age, 0.5) < 0.25
	match phase:
		"crack":
			var u := clampf(phase_t / maxf(0.1, phase_len), 0.0, 1.0)
			crack_m.albedo_color.a = 0.25 + 0.45 * u * (0.7 + 0.3 * pulse)
			lamp_m.albedo_color = AMBER
			lamp_m.emission = AMBER
			for l in lamps:
				(l as Node3D).visible = blink
			if fmod(age, 0.6) < dt:
				race.fx.dust(block_pos + block_tan * randf_range(-3.0, 3.0) + Vector3(0, 0.2, 0), 3, race.fx.DUST, 0.8)
		"down":
			crack.hide()
			for shard in debris:
				var fall := maxf(0.0, phase_t - float(shard.get_meta("lag")))
				shard.position.y = -minf(2.27, 8.5 * fall * fall)
				shard.rotation.x = minf(fall * 1.9, 0.8)
				shard.rotation.z = minf(fall * 1.4, 0.6)
			lamp_m.albedo_color = RED
			lamp_m.emission = RED
			for l in lamps:
				(l as Node3D).visible = blink
		"restore":
			var u2 := clampf(phase_t / maxf(0.1, phase_len), 0.0, 1.0)
			crack.show()
			crack_m.albedo_color.a = 0.75 * (1.0 - u2)

			for l in lamps:
				(l as Node3D).visible = false
	for sg in signs:
		(sg as Node3D).visible = phase in ["crack", "down"]

## «встреча» — человек доехал до развилки, пока путь меняется
func meet_s() -> float:
	return race.track.short_from

func meet_live() -> bool:
	return forcing()

func meet_route(_r) -> bool:
	return true

func warn_s() -> float:
	return race.track.short_from

func span() -> Vector2:
	return Vector2(race.track.short_from - 25.0, block_s + float(cfg["len"]) + 25.0)

## на главной дороге за развилкой, но до провала (и чуть за ним): тупик
func in_dead_end(r) -> bool:
	if r.on_short:
		return false
	var tr: RaceTrack = race.track
	var rel := fposmod(float(r.s) - tr.short_from + tr.L * 0.5, tr.L) - tr.L * 0.5
	return rel > -2.0 and rel < float(cfg["at"]) + float(cfg["len"]) * 0.5 + 4.0

## маршрут игрока сейчас идёт через срезку
func routes_short(r) -> bool:
	if not forcing() or r.on_short:
		return false
	var ahead := fposmod(race.track.short_from - float(r.s), race.track.L)
	return ahead < float(cfg["route_ahead"]) or in_dead_end(r)
