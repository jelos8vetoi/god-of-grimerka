## Динамическое событие «БЕЗУМНЫЙ ДВОРНИК» (RaceData.EVENTS["janitor"]).
## warn — у обочины дворник машет метлой, на дороге мигают места, куда ляжет мусор; active — бросает мусор
## по очереди (stagger) по разным дугам (время полёта и высота — свои у каждого куска), упав, кусок скользит
## от дворника и встаёт; через life тает; end — дворник исчезает. Одна «полоса» всегда свободна (скольжение
## в неё не заходит). Движение — функция времени и зерна (у всех участников одинаково). Попадания считает
## власть: гонщик выше куска в воздухе — перепрыгнул; иначе умеренная потеря скорости и толчок вбок.
## Дворник, метла и мусор используют отдельные модели Blender.
extends RaceEvent



var side := 1.0
var jan_pos := Vector3.ZERO
var janitor: Node3D
var broom: Node3D
var pieces: Array = []           # {lat, d, t0, tf, apex, slide, node, gone, out}
var marks: Array = []
var hit_n := 0
var clear_n := 0

func _build() -> void:
	side = 1.0 if rng.randf() < 0.5 else -1.0
	jan_pos = road_at(0.0, side * (half + 1.3))
	global_position = center
	_figure()
	var lane := float(cfg["lane"])
	var m := maxi(2, int(floor(2.0 * (half - 0.3) / lane)))
	var n := mini(rng.randi_range(int(cfg["count"][0]), int(cfg["count"][1])), m - 1)
	var slots: Array = range(m)
	for k in range(slots.size() - 1, 0, -1):
		var j := rng.randi_range(0, k)
		var tmp = slots[k]
		slots[k] = slots[j]
		slots[j] = tmp
	var free_lat := (float(slots[n]) + 0.5 - float(m) * 0.5) * lane
	var spread := float(cfg["spread"])
	var drag := float(cfg["slide_drag"])
	var sz := float(cfg["size"])
	for k in n:
		var lat := (float(slots[k]) + 0.5 - float(m) * 0.5) * lane + rng.randf_range(-0.25, 0.25)
		# скользит от дворника: не к краю за дорогу и не в свободную полосу
		var dir := -side
		var room := maxf(0.0, half - 0.3 - sz * 0.5 - lat * dir)
		if signf(free_lat - lat) == dir:
			room = minf(room, maxf(0.0, absf(free_lat - lat) - lane * 0.5 - sz * 0.5))
		var v := minf(rng.randf_range(float(cfg["slide"][0]), float(cfg["slide"][1])), sqrt(2.0 * drag * room))
		var p := {"lat": lat, "d": rng.randf_range(-spread * 0.5, spread * 0.5), "t0": float(k) * float(cfg["stagger"]),
			"tf": rng.randf_range(float(cfg["flight"][0]), float(cfg["flight"][1])),
			"apex": rng.randf_range(float(cfg["apex"][0]), float(cfg["apex"][1])),
			"slide": dir * v, "spin": rng.randf_range(-9.0, 9.0),
			"node": _piece(rng.randi() % 4, rng.randf() < 0.5), "out": 0.0, "gone": false}
		(p["node"] as Node3D).visible = false
		pieces.append(p)
		var mk: MeshInstance3D = race.fx.flat(self, "circle_03", Color(1.0, 0.75, 0.1, 0.0), 1.6, 0.08, false)
		mk.position = road_at(float(p["d"]), lat) - center + Vector3(0, 0.08, 0)
		marks.append(mk)

func _figure() -> void:
	janitor = RaceVehicleLook.instance(RaceVehicleLook.EVENT_ASSETS + "janitor.glb")
	add_child(janitor)
	janitor.global_position = jan_pos
	var facing := -right * side
	janitor.rotation.y = atan2(facing.x, facing.z)
	broom = janitor.find_child("Sweep", true, false) as Node3D
	if broom == null:
		broom = Node3D.new()
		janitor.add_child(broom)
	for i in 3:
		var bin_bag := RaceVehicleLook.instance(RaceVehicleLook.EVENT_ASSETS + "bag.glb")
		add_child(bin_bag)
		bin_bag.global_position = jan_pos + right * side * (0.50 + i * 0.21) + tan * (0.75 + i * 0.42) + Vector3.UP * 0.13
		bin_bag.rotation.y = i * 0.7

func _piece(variant: int, bag: bool) -> Node3D:
	var holder := Node3D.new()
	add_child(holder)
	var model := RaceVehicleLook.instance(RaceVehicleLook.EVENT_ASSETS + ("bag.glb" if bag else "can.glb"))
	holder.add_child(model)
	model.rotation.y = float(variant) * 0.78
	return holder

## где кусок в момент a (с от начала active): [центр, на земле ли, сколько лежит, поперёк]
func _pose(p: Dictionary, a: float) -> Array:
	var sz := float(cfg["size"])
	var tau := a - float(p["t0"])
	var hand := janitor.to_global(Vector3(0.35, 1.29, 0.43))
	var land := road_at(float(p["d"]), float(p["lat"])) + Vector3(0, sz * 0.4, 0)
	if tau <= 0.0:
		return [hand, false, -1.0, side * (half + 1.3)]
	var tf := float(p["tf"])
	if tau < tf:
		var u := tau / tf
		var pos := hand.lerp(land, u) + Vector3.UP * (4.0 * float(p["apex"]) * u * (1.0 - u))
		return [pos, false, -1.0, lerpf(side * (half + 1.3), float(p["lat"]), u)]
	var tt := tau - tf
	var v := float(p["slide"])
	var drag := float(cfg["slide_drag"])
	var ts := minf(tt, absf(v) / drag)
	var ds := signf(v) * (absf(v) * ts - 0.5 * drag * ts * ts)
	var lat := float(p["lat"]) + ds
	return [road_at(float(p["d"]), lat) + Vector3(0, sz * 0.4, 0), true, tt, lat]

func _enter(st: String) -> void:
	match st:
		"warn":
			var dang: Array = []
			for p in pieces:
				dang.append([road_at(float(p["d"]), float(p["lat"])), float(cfg["size"]) + 0.9])
			set_danger(dang)
		"active":
			for p in pieces:
				(p["node"] as Node3D).visible = true
		"end":
			set_danger([])

func _tick(dt: float) -> void:
	var pulse := 0.5 + 0.5 * sin(age * 10.0)
	if stage == "warn":
		broom.rotation.z = sin(age * 7.0) * 0.6
		for mk in marks:
			(mk.material_override as StandardMaterial3D).albedo_color.a = 0.35 + 0.5 * pulse
		return
	var a := active_t()
	var sweep := 0.0
	if stage == "active" and a < float(cfg["stagger"]) * pieces.size():
		var beat := fposmod(a / float(cfg["stagger"]), 1.0)
		sweep = sin(beat * TAU)
	broom.rotation = Vector3(sweep * -0.36, sweep * 0.57, sweep * 0.33)
	if stage == "end":
		janitor.scale = Vector3.ONE * maxf(0.01, 1.0 - stage_u())
	var dang: Array = []
	var sz := float(cfg["size"])
	for k in pieces.size():
		var p: Dictionary = pieces[k]
		if p["gone"]:
			continue
		var node: Node3D = p["node"]
		var ps := _pose(p, a)
		node.global_position = ps[0]
		node.rotation = Vector3(float(p["spin"]) * a * 0.3, float(p["spin"]) * a, 0.0) if not bool(ps[1]) else Vector3(0, float(p["spin"]), 0)
		(marks[k].material_override as StandardMaterial3D).albedo_color.a = 0.0 if bool(ps[1]) else 0.8
		var old := bool(ps[1]) and float(ps[2]) > float(cfg["life"])
		if stage == "end" or old:
			p["out"] = float(p["out"]) + dt
			node.scale = Vector3.ONE * maxf(0.01, 1.0 - float(p["out"]) / 0.4)
			if float(p["out"]) >= 0.4:
				p["gone"] = true
				node.visible = false
			continue
		if bool(ps[1]) and float(ps[2]) < dt + 0.001:
			race.fx.dust((ps[0] as Vector3) - Vector3(0, sz * 0.3, 0), 5, race.fx.DUST, 0.6)
		if (ps[0] as Vector3).y - road_at(float(p["d"]), float(ps[3])).y < 1.4:
			dang.append([ps[0], sz * 0.5 + 0.8])
			if race.authority:
				_hits(k, ps[0])
	set_danger(dang)

func _hits(k: int, c: Vector3) -> void:
	var rr := float(RaceData.PHYS["radius"])
	var sz := float(cfg["size"])
	for r in race.riders:
		if r.disconnected or r.finished:
			continue
		var key := "%d:%d" % [k, r.slot]
		if hits.has(key):
			continue
		var d: Vector3 = r.global_position - c
		var vert: float = r.global_position.y - (c.y + sz * 0.4)         # низ гонщика над верхом куска
		d.y = 0.0
		if d.length() > sz * 0.5 + rr:
			continue
		if vert > float(cfg["clear"]):
			if not r.is_on_floor():
				hits[key] = "clear"
				clear_n += 1
				r.ev("trash_clear", 0)
			continue
		if vert < -1.6:
			continue
		hits[key] = "hit"
		if r.hit_by("trash"):
			hit_n += 1
			r.speed *= float(cfg["hit_keep"])
			var sgn := signf(d.dot(right)) if absf(d.dot(right)) > 0.05 else 1.0
			r.side_v += right * sgn * float(cfg["hit_push"])
			r.add_slow("trash", float(cfg["hit_slow"][0]), float(cfg["hit_slow"][1]))
			r.ev("hit_trash", 0)

func meet_live() -> bool:
	return stage == "active" and active_t() > 0.35 and alive() > 0

func alive() -> int:
	var n := 0
	for p in pieces:
		if not p["gone"]:
			n += 1
	return n


func span() -> Vector2:
	return Vector2(s - float(cfg["spread"]) * 0.5 - 6.0, s + float(cfg["spread"]) * 0.5 + 6.0)
