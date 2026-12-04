## Динамическое событие «ПАДАЮЩИЕ БАЛЛОНЫ» (RaceData.EVENTS["falling_cylinders"]).
## warn — на дороге оранжевая зона падения и красные круги там, куда ляжет каждый баллон;
## active — баллоны падают по очереди (stagger), отскакивают и катятся к ближнему краю дороги и навстречу
## гонщикам, замедляясь; через life секунд или за краем дороги тают. Не взрываются.
## Движение баллона — функция времени и зерна (одинаково у всех участников сети, без отдельного рандома
## у клиентов). Столкновение считает власть гонки: баллон — лежачий цилиндр; гонщик выше его верха —
## перепрыгнул (удара нет, событие cyl_clear), иначе удар: доля скорости, толчок вбок, короткое замедление —
## как у прочих ударов (без оглушения). Один баллон бьёт гонщика один раз. Одна «полоса» всегда свободна.
extends RaceEvent



const PAINT := preload("res://assets/shaders/race_cyl_paint.gdshader")
static var paint_cache := {}    # исходный материал → сигнальный (один на все баллоны события)

var cyls: Array = []            # {lat, d, t0, roll, back, tumble, node, out, gone}
var zone_mi: MeshInstance3D
var zone_m: StandardMaterial3D
var marks: Array = []           # красные круги мест падения
var g := 26.0
var hit_n := 0                  # для проверки: сколько ударов
var clear_n := 0                # и сколько перепрыгнули

func _build() -> void:
	g = float(RaceData.PHYS["gravity"])
	dur["warn"] = clampf(float(params.get("warn", cfg["warn"])), 0.72, 1.65)
	global_position = center
	var lane := float(cfg["lane"])
	var m := maxi(2, int(floor(2.0 * (half - 0.3) / lane)))
	var n := mini(int(params.get("n", 3)), m - 1)        # одна полоса всегда свободна
	var slots: Array = range(m)
	for k in range(slots.size() - 1, 0, -1):             # перемешивание по своему зерну — у всех одинаково
		var j := rng.randi_range(0, k)
		var tmp = slots[k]
		slots[k] = slots[j]
		slots[j] = tmp
	var spread := float(cfg["spread"])
	var free_lat := (float(slots[n]) + 0.5 - float(m) * 0.5) * lane if n < m else 99.0    # свободная полоса
	var drag := float(cfg["roll_drag"])
	for k in n:
		var lat := (float(slots[k]) + 0.5 - float(m) * 0.5) * lane
		var side := signf(lat) if absf(lat) > 0.2 else (1.0 if rng.randf() < 0.5 else -1.0)
		# катится к краю, но встаёт у бордюра (V2 — укатывался с дороги и таял раньше, чем подъезжал игрок)
		# и не заезжает в свободную полосу: путь объезда остаётся
		var room := maxf(0.0, half - float(cfg["curb"]) - float(cfg["radius"]) - absf(lat))
		if signf(free_lat - lat) == side and absf(free_lat) < 90.0:
			room = minf(room, maxf(0.0, absf(free_lat - lat) - lane * 0.5 - float(cfg["radius"])))
		var v_want := rng.randf_range(float(cfg["roll"][0]), float(cfg["roll"][1]))
		var v_room := sqrt(2.0 * drag * room)
		var c := {"lat": lat, "d": rng.randf_range(-spread * 0.5, spread * 0.5), "t0": float(k) * float(cfg["stagger"]),
			"roll": side * minf(v_want, v_room),
			"back": -rng.randf_range(float(cfg["roll_back"][0]), float(cfg["roll_back"][1])),
			"tumble": rng.randf_range(4.0, 7.0) * (1.0 if rng.randf() < 0.5 else -1.0),
			"node": _cylinder(rng.randi() % 4), "out": 0.0, "gone": false}
		(c["node"] as Node3D).visible = false
		cyls.append(c)
		var mk: MeshInstance3D = race.fx.flat(self, "circle_03", Color(1.0, 0.15, 0.1, 0.0), 2.4, 0.08, false)
		mk.position = road_at(float(c["d"]), lat) - center + Vector3(0, 0.08, 0)
		marks.append(mk)
	# зона падения: полупрозрачный прямоугольник поперёк дороги
	var q := QuadMesh.new()
	q.size = Vector2(half * 2.0, spread + 4.0)
	zone_m = RaceEvent.glow_mat(Color(1.0, 0.5, 0.05, 0.0), 0.3)
	zone_m.no_depth_test = false
	q.material = zone_m
	zone_mi = MeshInstance3D.new()
	zone_mi.mesh = q
	zone_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(zone_mi)
	zone_mi.global_transform = Transform3D(Basis(right, tan, right.cross(tan)).orthonormalized(), center + Vector3(0, 0.05, 0))   # плоскость на дороге, длинной стороной вдоль пути

func _cylinder(variant: int) -> Node3D:
	var holder := Node3D.new()
	add_child(holder)
	var id := "item_turbo_balloon"
	var model: Node3D
	if RaceProps.has(id):
		var bounds := RaceProps.bounds_of(id)
		model = RaceVehicleLook.instance("res://assets/racing/%s.glb" % id)
		var diameter := float(cfg["radius"]) * 2.0
		model.scale = Vector3(diameter, float(cfg["length"]), diameter) / bounds.size
		model.position = -bounds.get_center() * model.scale
	else:
		model = RaceVehicleLook.instance(RaceVehicleLook.EVENT_ASSETS + "helium.glb")
	holder.add_child(model)
	model.rotation.y = float(variant) * 0.75
	_paint(model)
	return holder

## Сигнальная раскраска только у баллонов события: материалы сетки заменяются на экземпляре (surface override),
## файл модели и предмет ТУРБО-БАЛЛОН остаются прежними.
func _paint(model: Node3D) -> void:
	var P: Dictionary = cfg.get("paint", {})
	if P.is_empty():
		return
	for mi: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null:
			continue
		var bb := mi.mesh.get_aabb()
		var ax := Vector3.UP
		var lo := bb.position.y
		var hi := bb.end.y
		if bb.size.x > bb.size.y and bb.size.x >= bb.size.z:
			ax = Vector3.RIGHT
			lo = bb.position.x
			hi = bb.end.x
		elif bb.size.z > bb.size.y:
			ax = Vector3.BACK
			lo = bb.position.z
			hi = bb.end.z
		for si in mi.mesh.get_surface_count():
			var src := mi.mesh.surface_get_material(si)
			var key := "%s|%s|%s" % [str(src.get_instance_id() if src != null else 0), str(ax), str(Vector2(lo, hi))]
			if not paint_cache.has(key):
				var m := ShaderMaterial.new()
				m.shader = PAINT
				var base := src as BaseMaterial3D
				var alb: Texture2D = base.albedo_texture if base != null else null
				var nrm: Texture2D = base.normal_texture if base != null and base.normal_enabled else null
				m.set_shader_parameter("has_albedo", alb != null)
				if alb != null:
					m.set_shader_parameter("src_albedo", alb)
				m.set_shader_parameter("has_normal", nrm != null)
				if nrm != null:
					m.set_shader_parameter("src_normal", nrm)
				for k in ["body", "body_dark", "detail", "band"]:
					m.set_shader_parameter(k, P[k])
				m.set_shader_parameter("axis", ax)
				m.set_shader_parameter("span", Vector2(lo, hi))
				m.set_shader_parameter("bands", P["bands"])
				m.set_shader_parameter("band_w", float(P["band_w"]))
				m.set_shader_parameter("glow", float(P["glow"]))
				paint_cache[key] = m
			mi.set_surface_override_material(si, paint_cache[key])

## где баллон в момент a (секунды от начала стадии active): [центр, базис, на земле ли]
func _pose(c: Dictionary, a: float) -> Array:
	var R := float(cfg["radius"])
	var h0 := float(cfg["drop_h"])
	var tf := sqrt(2.0 * h0 / g)
	var v1 := g * tf * float(cfg["bounce"])
	var tb := 2.0 * v1 / g
	var tau := a - float(c["t0"])
	var y := h0
	var lat := float(c["lat"])
	var d := float(c["d"])
	var spin := 0.0
	var grounded := false
	if tau <= 0.0:
		y = h0
	elif tau < tf:
		y = h0 - 0.5 * g * tau * tau
	elif tau < tf + tb:
		var t2 := tau - tf
		y = v1 * t2 - 0.5 * g * t2 * t2
	else:
		grounded = true
		y = 0.0
	var tumble := 0.0
	if tau < tf + tb:
		tumble = float(c["tumble"]) * (tau - (tf + tb))     # к приземлению лёг ровно
	if tau > tf:
		var tr := tau - tf
		var drag := float(cfg["roll_drag"])
		var vr := float(c["roll"])
		var vb := float(c["back"])
		var tstop := absf(vr) / drag
		var tt := minf(tr, tstop)
		var ds := absf(vr) * tt - 0.5 * drag * tt * tt
		lat += signf(vr) * ds
		var tstop_b := absf(vb) / drag
		var tb2 := minf(tr, tstop_b)
		d += signf(vb) * (absf(vb) * tb2 - 0.5 * drag * tb2 * tb2)
		spin = -signf(vr) * ds / R
	var p := road_at(d, lat) + Vector3.UP * (R + y)
	# лежит вдоль пути: ось баллона — касательная дороги; качение — поворот вокруг этой оси
	var b0 := Basis(right, tan, right.cross(tan))
	var b := Basis(tan, spin) * Basis(right, tumble) * b0
	return [p, b.orthonormalized(), grounded, lat, tau]

func _enter(st: String) -> void:
	match st:
		"warn":
			set_danger(_landing_danger())
		"active":
			for c in cyls:
				(c["node"] as Node3D).visible = true

func _landing_danger() -> Array:
	var out: Array = []
	for c in cyls:
		out.append([road_at(float(c["d"]), float(c["lat"])), float(cfg["length"]) * 0.5 + 0.6])
	return out


func span() -> Vector2:
	return Vector2(s - float(cfg["spread"]) * 0.5 - 6.0, s + float(cfg["spread"]) * 0.5 + 6.0)

func meet_live() -> bool:
	return stage == "active" and active_t() > sqrt(2.0 * float(cfg["drop_h"]) / g) * 0.5 and alive() > 0

func alive() -> int:
	var n := 0
	for c in cyls:
		if not c["gone"]:
			n += 1
	return n

func _tick(dt: float) -> void:
	var pulse := 0.5 + 0.5 * sin(age * 10.0)
	if stage == "warn":
		zone_m.albedo_color.a = 0.12 + 0.18 * pulse
		for mk in marks:
			(mk.material_override as StandardMaterial3D).albedo_color.a = 0.4 + 0.5 * pulse
		return
	var a := active_t()
	var fade_all := stage == "end"
	zone_m.albedo_color.a = maxf(0.0, zone_m.albedo_color.a - dt * 0.5)
	var dang: Array = []
	var R := float(cfg["radius"])
	var Lc := float(cfg["length"])
	for k in cyls.size():
		var c: Dictionary = cyls[k]
		if c["gone"]:
			continue
		var node: Node3D = c["node"]
		var ps := _pose(c, a)
		node.global_transform = Transform3D(ps[1], ps[0])
		var mk: MeshInstance3D = marks[k]
		var land_t := float(ps[4])
		var first_contact := sqrt(2.0 * float(cfg["drop_h"]) / g)
		(mk.material_override as StandardMaterial3D).albedo_color.a = 0.0 if land_t >= first_contact else 0.62 + 0.25 * pulse
		var off_road := absf(float(ps[3])) > half + 2.0
		var old := bool(ps[2]) and float(ps[4]) > float(cfg["life"])
		if fade_all or off_road or old:
			c["out"] = float(c["out"]) + dt
			node.scale = Vector3.ONE * maxf(0.01, 1.0 - float(c["out"]) / 0.4)
			if float(c["out"]) >= 0.4:
				c["gone"] = true
				node.visible = false
			continue
		if bool(ps[2]) and float(ps[4]) < 0.06 + dt:
			race.fx.dust((ps[0] as Vector3) - Vector3(0, R, 0), 10, race.fx.DUST, 1.0)
			if race.sound_on and race.main != null and race.local != null and race.local.global_position.distance_to(ps[0]) < 45.0:
				race.main.sfx("sfx_clang", -8.0, 0.55)
		if float(ps[4]) > 0.0:
			dang.append([ps[0], Lc * 0.5 + 0.5])
			if race.authority:
				_hits(k, ps[0], R, Lc)
	set_danger(dang)

func _hits(k: int, c: Vector3, R: float, Lc: float) -> void:
	var rr := float(RaceData.PHYS["radius"])
	for r in race.riders:
		if r.disconnected or r.finished:
			continue
		var key := "%d:%d" % [k, r.slot]
		if hits.has(key):
			continue
		var d: Vector3 = r.global_position - c
		var along := clampf(d.dot(tan), -Lc * 0.5, Lc * 0.5)
		var flat := d - tan * along
		var vert: float = r.global_position.y - (c.y - R)        # высота низа гонщика над низом баллона
		flat.y = 0.0
		if flat.length() > R + rr:
			continue
		if vert > 2.0 * R + float(cfg["clear"]):
			if not r.is_on_floor():
				hits[key] = "clear"                       # прошёл над баллоном в воздухе — удара нет
				clear_n += 1
				r.ev("cyl_clear", 0)
			continue
		if vert < -1.3:
			continue                                     # баллон ещё над головой
		hits[key] = "hit"
		if r.hit_by("cylinder"):
			hit_n += 1
			r.speed *= float(cfg["hit_keep"])
			var sgn := signf(flat.dot(right)) if absf(flat.dot(right)) > 0.05 else 1.0
			r.side_v += right * sgn * float(cfg["hit_push"])
			r.add_slow("cylinder", float(cfg["hit_slow"][0]), float(cfg["hit_slow"][1]))
			r.ev("hit_cyl", 0)
