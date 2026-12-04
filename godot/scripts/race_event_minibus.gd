## Динамическое событие «БЕЗУМНАЯ МАРШРУТКА» (RaceData.EVENTS["minibus"]).
## warn — маршрутка стоит у края дороги (мигает аварийкой), поперёк дороги — пунктир её пути и стрелки;
## active — пересекает дорогу по прямой с постоянной скоростью и уезжает за другой край; end — исчезает.
## Путь и время — из места и зерна: у всех участников одинаково. Дорогу занимает только кузов (длина кузова
## меньше ширины дороги, и он движется) — объехать можно всегда. Столкновение — ориентированный ящик с высотой:
## гонщик выше крыши — перепрыгнул; иначе удар через общую систему столкновений гонщика (rider_contact:
## отскок по скорости сближения и углу, короткая потеря тяги). Один удар на гонщика.
extends RaceEvent

var dir := 1.0                  # с какой стороны: −1 — слева направо (по right), +1 — справа налево
var u := Vector3.RIGHT          # куда едет
var from := Vector3.ZERO
var to := Vector3.ZERO
var bus: Node3D
var rollers: Array[Node] = []
var lamps: Array = []
var path_marks: Array = []
var hit_n := 0
var clear_n := 0

func _build() -> void:
	dir = 1.0 if rng.randf() < 0.5 else -1.0
	var off := half + float(cfg["side_off"])
	from = road_at(0.0, -dir * off)
	to = road_at(0.0, dir * off)
	u = (to - from)
	u.y = 0.0
	u = u.normalized()
	global_position = center
	bus = Node3D.new()
	add_child(bus)
	bus.global_transform = Transform3D(Basis(Vector3.UP, atan2(u.x, u.z)), from)
	var sz: Vector3 = cfg["size"]
	rollers = RaceVehicleLook.wheels(RaceVehicleLook.spawn(cfg, bus))
	for k in 2:                                    # аварийка: два мигающих огня спереди и сзади
		var l := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.16
		sm.height = 0.32
		sm.material = RaceEvent.glow_mat(Color(1.0, 0.6, 0.1), 4.0)
		l.mesh = sm
		l.position = Vector3(0, sz.z + 0.15, (sz.x * 0.5 - 0.3) * (1.0 if k == 0 else -1.0))
		bus.add_child(l)
		lamps.append(l)
	# путь поперёк дороги: оранжевые метки через 1,6 м
	var n := int((to - from).length() / 1.6)
	for k in n:
		var mk: MeshInstance3D = race.fx.flat(self, "circle_02", Color(1.0, 0.55, 0.1, 0.0), 0.9, 0.07, false)
		mk.position = from.lerp(to, (float(k) + 0.5) / float(n)) - center + Vector3(0, 0.07, 0)
		path_marks.append(mk)

## занимает дорогу поперёк в своём месте
func span() -> Vector2:
	return Vector2(s - 10.0, s + 10.0)

## где кузов в момент a (с от начала active)
func bus_pos(a: float) -> Vector3:
	var len := (to - from).length()
	var d := clampf(a * float(cfg["speed"]), 0.0, len)
	return from.lerp(to, d / len)

func crossing_t() -> float:
	return (to - from).length() / float(cfg["speed"])

func _enter(st: String) -> void:
	match st:
		"warn":
			set_danger([[from, 3.0]])
			if race.sound_on and race.main != null and race.local != null and race.local.global_position.distance_to(center) < 90.0:
				race.main.sfx("sfx_charge", -6.0, 0.45)       # гудок (временный звук)
		"end":
			set_danger([])
			for mk in path_marks:
				(mk.material_override as StandardMaterial3D).albedo_color.a = 0.0

func _tick(dt: float) -> void:
	var blink := fmod(age, 0.5) < 0.25
	for l in lamps:
		(l as Node3D).visible = blink
	var a := active_t()
	if stage == "warn":
		var pulse := 0.5 + 0.5 * sin(age * 9.0)
		for k in path_marks.size():
			var w := 0.35 + 0.55 * clampf(pulse + 0.15 * sin(float(k) - age * 8.0), 0.0, 1.0)
			(path_marks[k].material_override as StandardMaterial3D).albedo_color.a = w
		bus.position = from - center + u * (sin(age * 30.0) * 0.03)   # мотор работает — кузов дрожит
		return
	if stage == "active":
		var p := bus_pos(a)
		bus.global_position = p
		RaceVehicleLook.spin(rollers, from.distance_to(p), 0.344)
		# метки, которые маршрутка уже проехала, гаснут
		var done_k := (p - from).length() / maxf(0.1, (to - from).length())
		for k in path_marks.size():
			var mk: MeshInstance3D = path_marks[k]
			var kk := (float(k) + 0.5) / float(path_marks.size())
			(mk.material_override as StandardMaterial3D).albedo_color.a = 0.0 if kk < done_k else 0.6
		var ahead: Array = []
		for k in 4:
			ahead.append([bus_pos(a + float(k) * 0.35), 2.8])
		set_danger(ahead)
		if race.authority:
			_hits(p)
		if a > crossing_t():
			bus.visible = false
	elif stage == "end":
		bus.visible = false

func meet_live() -> bool:
	return stage == "active" and absf((bus.global_position - center).dot(u)) < half + 2.2

func _hits(c: Vector3) -> void:
	var sz: Vector3 = cfg["size"]                  # длина, ширина, высота
	var rr := float(RaceData.PHYS["radius"])
	var hl := sz.x * 0.5
	var hw := sz.y * 0.5
	var vv := u * float(cfg["speed"])
	for r in race.riders:
		if r.disconnected or r.finished or hits.has(r.slot):
			continue
		var d: Vector3 = r.global_position - c
		var a := d.dot(u)
		var b := d.dot(tan)
		if absf(a) > hl + rr or absf(b) > hw + rr:
			continue
		var h: float = r.global_position.y - c.y
		if h > sz.z + float(cfg["clear"]):
			if not r.is_on_floor():
				hits[r.slot] = "clear"
				clear_n += 1
				r.ev("bus_clear", 0)
			continue
		hits[r.slot] = "hit"
		if not r.hit_by("minibus"):
			continue
		hit_n += 1
		# нормаль — по стороне наименьшего перекрытия: в борт (вдоль трассы) или в нос/корму
		var pen_a := hl + rr - absf(a)
		var pen_b := hw + rr - absf(b)
		var n := (tan * signf(b if absf(b) > 0.01 else -1.0)) if pen_b < pen_a else (u * signf(a if absf(a) > 0.01 else 1.0))
		var vin: Vector3 = r.get_real_velocity()
		vin.y = 0.0
		var closing := -(vin - vv).dot(n)
		closing = maxf(closing, 0.0)
		# тяжёлая машина: нормальная скорость гонщика гасится, толчок — в канал отскока (гаснет сам, руль остаётся)
		var rebound := maxf(float(cfg["min_push"]), (closing * 0.5 + RaceRider.rebound_speed(closing, 1.0)) * float(cfg["push_k"]))
		var after := vin.slide(n) * float(cfg["keep"]) + n * rebound
		r.rider_contact(n, vin, after, rebound, closing, r.global_position - n * rr)
		r.add_slow("minibus", float(cfg["hit_slow"][0]), float(cfg["hit_slow"][1]))
		r.ev("hit_bus", 0)
