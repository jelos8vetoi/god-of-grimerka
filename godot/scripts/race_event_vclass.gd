## Попутный V-Class с действующей крышей, кинематической траекторией и отдельной моделью.
extends RaceEvent

var side := 1.0                  # у какого края: +1 — справа (по right), −1 — слева
var path_len := 0.0              # сколько чистого пути впереди, м
var car: Node3D
var look: Node3D
var body: StaticBody3D
var shape: CollisionShape3D
var car_s := 0.0                 # где машина на пути (м по главной дороге)
var car_v := Vector3.ZERO        # её скорость сейчас
var car_xf := Transform3D()
var roof := {}                   # слот → на крыше
var roof_n := 0                  # сколько раз запрыгивали (для проверки)
var carried := 0.0               # сколько метров везла гонщиков (для проверки)
var rollers: Array[Node] = []
var shell: Array[Node] = []
var kicked := {}                 # слот → уже получил импульс посадки на эту машину
var jumped := {}                 # слот → уже получил импульс прыжка с этой машины
var kick_n := 0                  # для проверки: сколько импульсов выдано
var jump_n := 0

func _build() -> void:
	side = 1.0 if rng.randf() < 0.5 else -1.0
	path_len = RaceEvents.clean_path(race.track, s, float(cfg["speed"]) * float(cfg["active"]) + 20.0, float(cfg["path_margin"]))
	# едет, пока есть путь: active короче, если чистый участок кончается раньше
	var a := float(cfg["accel_t"])
	var v := float(cfg["speed"])
	var need := (maxf(0.0, path_len - 8.0)) / v + a * 0.5
	dur["active"] = clampf(need, 2.0, float(cfg["active"]))
	global_position = center
	car = Node3D.new()
	car.name = "vclass"
	add_child(car)
	look = RaceVehicleLook.spawn(cfg, car)
	look.scale = Vector3.ONE * float(cfg.get("scale", 1.0))   # крупнее на 20 %, пропорции те же
	rollers = RaceVehicleLook.wheels(look)
	shell = look.find_children("*", "MeshInstance3D", true, false)
	var sz: Vector3 = cfg["size"]
	body = StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	shape = CollisionShape3D.new()
	shape.shape = hull(sz)
	shape.disabled = true
	body.add_child(shape)
	car.add_child(body)
	body.set_meta("move_v", Vector3.ZERO)
	_place(-2.2, 0.52)

## Кузов для столкновений: коробка по габаритам, задний верхний край скошен (chamfer_h под углом chamfer_deg) —
## по нему запрыгнувший сзади въезжает на крышу сам. Оси машины: x — поперёк, y — вверх, z — вперёд; низ в нуле.
func hull(sz: Vector3) -> ConvexPolygonShape3D:
	var w := sz.y * 0.5
	var h := sz.z
	var l := sz.x * 0.5
	var ch := clampf(float(cfg.get("chamfer_h", 0.0)), 0.0, h * 0.6)
	var cl := ch / tan(deg_to_rad(clampf(float(cfg.get("chamfer_deg", 34.0)), 10.0, 39.0)))
	var pts := PackedVector3Array()
	for x in [-w, w]:
		pts.append_array([Vector3(x, 0.0, -l), Vector3(x, 0.0, l), Vector3(x, h, l),
			Vector3(x, h, -l + cl), Vector3(x, h - ch, -l)])
	var cs := ConvexPolygonShape3D.new()
	cs.points = pts
	return cs

## путь от места появления к моменту a (с от начала active): разгон за accel_t, потом ровно; в конце пути — стоит
func dist_at(a: float) -> float:
	var v := float(cfg["speed"])
	var ac := float(cfg["accel_t"])
	var d := 0.0
	if a <= 0.0:
		d = 0.0
	elif a < ac:
		d = v * a * a / (2.0 * ac)
	else:
		d = v * (a - ac * 0.5)
	return minf(d, maxf(0.0, path_len - 8.0))

func lane_at(d: float, turnout: float) -> Vector3:
	var rd := road_lerp(s + d)
	var sz: Vector3 = cfg["size"]
	var t: Vector3 = rd[1]
	var rt := t.cross(Vector3.UP).normalized()
	var lat := side * maxf(0.0, float(rd[2]) - float(cfg["edge_gap"]) - sz.y * 0.5 + turnout)
	return (rd[0] as Vector3) + rt * lat

func pose_at(d: float, turnout := 0.0) -> Transform3D:
	var p := lane_at(d, turnout)
	var zt := (lane_at(d + 0.8, turnout) - lane_at(d - 0.8, turnout)).normalized()
	var xt := Vector3.UP.cross(zt).normalized()
	var yt := zt.cross(xt).normalized()
	return Transform3D(Basis(xt, yt, zt), p)

func _place(d: float, turnout: float) -> void:
	car_s = s + d
	car_xf = pose_at(d, turnout)
	car.global_transform = car_xf
	RaceVehicleLook.spin(rollers, d + 2.2, float(cfg.get("wheel_r", 0.338)))

func _enter(st: String) -> void:
	if st == "active":
		shape.set_deferred("disabled", false)

func _tick(dt: float) -> void:
	var a := active_t()
	if stage == "prep":
		var u := smoothstep(0.0, 1.0, stage_u())
		_place(lerpf(-2.2, 0.0, u), 0.52 * (1.0 - u))
		return
	if stage not in ["active", "end"]:
		return
	var old := car_xf
	var d := dist_at(a)
	var turnout := 0.0
	if stage == "end":
		var u := stage_u()
		d = dist_at(len_of("active")) + minf(7.7, float(cfg["speed"]) * len_of("end")) * u
		turnout = smoothstep(0.0, 1.0, u) * 0.54
	_place(d, turnout)
	car_v = (car_xf.origin - old.origin) / maxf(dt, 0.0001)
	car_v.y = 0.0
	# Reject sample spikes before reporting the moving wall's velocity.
	car_v = car_v.limit_length(float(cfg["speed"]) + 1.0)
	body.set_meta("move_v", car_v)
	_carry(old, car_xf)
	var sz: Vector3 = cfg["size"]
	var fw := car_xf.basis.z
	set_danger([[car_xf.origin + fw * sz.x * 0.33, sz.y * 0.5 + 1.1],
		[car_xf.origin, sz.y * 0.5 + 1.1], [car_xf.origin - fw * sz.x * 0.33, sz.y * 0.5 + 1.1],
		[car_xf.origin + fw * (sz.x * 0.5 + float(cfg["speed"]) * 0.6), sz.y * 0.5 + 0.8]])
	if stage == "end":
		for part: MeshInstance3D in shell:
			part.transparency = smoothstep(0.64, 1.0, stage_u())

## стоит ли гонщик на крыше (низ у крыши, в её прямоугольнике, на полу)
func on_roof(r) -> bool:
	if r.disconnected or not r.is_on_floor():
		return false
	var sz: Vector3 = cfg["size"]
	var lp: Vector3 = car_xf.affine_inverse() * (r.global_position as Vector3)
	return absf(lp.z) < sz.x * 0.5 + 0.3 and absf(lp.x) < sz.y * 0.5 + 0.3 and absf(lp.y - sz.z) < float(cfg["roof_tol"])

## машина сдвинулась old → new: стоящих на крыше — вместе с ней; встал / сошёл — пересчёт скорости между системами
func _carry(old: Transform3D, now: Transform3D) -> void:
	var yaw_d := atan2(now.basis.z.x, now.basis.z.z) - atan2(old.basis.z.x, old.basis.z.z)
	var P := RaceData.PHYS
	for r in race.riders:
		if r.disconnected or not (race.authority or r == race.local):
			continue
		var on := on_roof(r)
		if on:
			var lp: Vector3 = old.affine_inverse() * (r.global_position as Vector3)
			var np: Vector3 = now * lp
			carried += (np - (r.global_position as Vector3)).length()
			r.global_position = np
			r.heading = wrapf(float(r.heading) + yaw_d, -PI, PI)
			r.vdir = (r.vdir as Vector3).rotated(Vector3.UP, yaw_d)
			if not roof.has(r.slot):
				# встал на крышу: дальше едет относительно машины (мировая скорость та же)
				var rel: Vector3 = (r.vdir as Vector3) * float(r.speed) - car_v
				r.speed = rel.dot(r.vdir)
				roof[r.slot] = true
				r.set_meta("on_roof", true)       # race._progress: стоящий на крыше не «застрял»
				roof_n += 1
				_land_kick(r)
				r.ev("roof_on", 1 if kicked.get(r.slot, 0) == roof_n else 0)
		elif roof.has(r.slot):
			_leave(r, P)

## Посадка на крышу: сильный толчок вперёд (относительно машины) и канал ускорения турбо-баллона — разгон по
## крыше, FOV и пламя ускорения те же, что у предмета. Только власть гонки и один раз на гонщика на эту машину.
func _land_kick(r) -> void:
	if not race.authority or kicked.has(r.slot) or stage != "active":
		return
	kicked[r.slot] = roof_n
	kick_n += 1
	r.speed = float(r.speed) + float(cfg["roof_kick"])
	r.item_boost_t = maxf(float(r.item_boost_t), float(cfg["roof_boost"]))
	r.course_action("roof_land", 60)

func _leave(r, P: Dictionary) -> void:
	roof.erase(r.slot)
	r.remove_meta("on_roof")
	var along := car_v.dot(r.vdir)
	var cap := float(P["vmax"]) + float(cfg["leave_cap"])
	var jump: bool = float((r.velocity as Vector3).y) > 2.0 and race.authority and not jumped.has(r.slot) and stage == "active"
	if jump:
		# прыжок с крыши: выше и дальше — время на трюки в воздухе; один раз на машину
		jumped[r.slot] = true
		jump_n += 1
		r.velocity.y = float(r.velocity.y) + float(cfg["roof_jump_vy"])
		along += float(cfg["roof_jump_fwd"])
		r.item_boost_t = maxf(float(r.item_boost_t), float(cfg["roof_jump_boost"]))
	r.speed = minf(float(r.speed) + along, cap)
	r.side_v += car_v - (r.vdir as Vector3) * car_v.dot(r.vdir)
	r.air_src = "roof"                     # источник взлёта для бонуса при чистой посадке
	r.ev("roof_leave", 1 if jump else 0)
	if jump:
		r.course_action("roof_jump", 60, true)

func _release_all() -> void:
	for r in race.riders:
		if roof.has(r.slot):
			_leave(r, RaceData.PHYS)

func cleanup() -> void:
	_release_all()
	super.cleanup()

func meet_s() -> float:
	return car_s - 2.1

func warn_s() -> float:
	return car_s

func meet_live() -> bool:
	return stage == "active"

func span() -> Vector2:
	return Vector2(s - 12.0, s + path_len + 12.0)
