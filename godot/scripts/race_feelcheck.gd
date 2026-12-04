## Замеры управления гонок для `--raceeventcheck=<папка> --ev-only=feel` (вызывает race_eventcheck.gd).
## Отдельная ровная площадка высоко над трассой (своя стена), гонка на паузе, шаги физики гонщика — вручную
## (RaceRider.simulate, Race._bumps): трасса, обочина и ветер не влияют. Печатает строки «FEEL | …» — числа
## для сравнения до/после правок столкновений и дрифта.
extends Node

const Y := 300.0
var race
var chk                         # race_eventcheck.gd: ok()

func line(s: String) -> void:
	print("FEEL | " + s)

func inp(th := 0.0, st := 0.0, drift := false, br := 0.0) -> RaceInput:
	var r := RaceInput.new()
	r.throttle = th
	r.steer = st
	r.drift = drift
	r.brake = br
	return r

func pad() -> void:
	var b := StaticBody3D.new()
	b.collision_layer = 1
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(800, 1, 800)
	cs.shape = bs
	b.add_child(cs)
	race.add_child(b)
	b.global_position = Vector3(0, Y - 0.5, 0)
	# стена поперёк оси X в x = 60
	var w := StaticBody3D.new()
	w.collision_layer = 1
	var cs2 := CollisionShape3D.new()
	var bs2 := BoxShape3D.new()
	bs2.size = Vector3(1, 4, 400)
	cs2.shape = bs2
	w.add_child(cs2)
	race.add_child(w)
	w.global_position = Vector3(60.5, Y + 2.0, 0)

func reset(r: RaceRider, pos: Vector3, yaw: float, spd: float) -> void:
	r.place(Transform3D(Basis(Vector3.UP, yaw), pos + Vector3(0, 0.05, 0)))
	r.speed = spd
	r.vdir = r.fwd()
	r.velocity = r.vdir * spd
	r.wall_push = Vector3.ZERO
	r.side_v = Vector3.ZERO
	r.wall_yaw = 0.0
	r.wall_drive_t = 0.0
	r.drifting = false
	r.drift_blend = 0.0
	r.drift_offset = 0.0
	r.yaw_rate = 0.0
	r.boost_t = 0.0
	r.drift_boost_t = 0.0
	r.slows = {}

func step(rs: Array, ins: Array) -> void:
	await get_tree().physics_frame
	var dt := 1.0 / float(Engine.physics_ticks_per_second)
	for k in rs.size():
		var r: RaceRider = rs[k]
		r.lat = 0.0
		r.half = 400.0
		r.simulate(ins[k], dt, true)
	if rs.size() > 1:
		race._bumps()

func slip(r: RaceRider) -> float:
	return absf(angle_difference(atan2(r.vdir.x, r.vdir.z), r.heading))

## удар в стену под углом ang (0 — в лоб) на скорости v, газ держится
func wall_hit(r: RaceRider, ang: float, v: float, label: String) -> Dictionary:
	# стена в x = 60, нормаль −X; едем к ней
	var yaw := PI * 0.5 - ang                     # +X — это yaw = π/2
	reset(r, Vector3(60.0 - 0.55 - 0.9 - absf(sin(ang)) * 0.0, Y, 0) - Vector3(cos(ang), 0, sin(ang)) * 0.6, yaw, v)
	var v_in := 0.0
	var n := Vector3(-1, 0, 0)
	var t := Vector3(0, 0, 1) if ang >= 0.0 else Vector3(0, 0, -1)
	var hit_f := -1
	var back := 0.0
	var bounce := 0.0
	var tang0 := (r.vdir * v).dot(t)
	var tang1 := 0.0
	var impulses := 0
	var last_push := 0.0
	var recover := -1.0
	var x_hit := 0.0
	for f in 120:
		await step([r], [inp(1.0)])
		var vel := r.get_real_velocity()
		if hit_f < 0:
			v_in = maxf(v_in, -vel.dot(n))
		if hit_f < 0 and r.is_on_wall():
			hit_f = f
			x_hit = r.global_position.x
		if hit_f >= 0:
			bounce = maxf(bounce, vel.dot(n))
			back = maxf(back, x_hit - r.global_position.x)
			if f == hit_f + 6:
				tang1 = vel.dot(t)
			var pl := r.wall_push.length()
			if pl > last_push + 0.8:
				impulses += 1
			last_push = pl
			if recover < 0.0 and f > hit_f and r.wall_drive_t <= 0.05:
				recover = float(f - hit_f) / 60.0
	var res := {"bounce": bounce, "back": back, "imp": impulses, "recover": recover, "keep": tang1 / tang0 if absf(tang0) > 0.5 else 0.0}
	line("%s: %.0f м/с (в стену %.1f) под %.0f° к нормали — отскок %.2f м/с, откат %.2f м, тангенс. скорость %.0f%%, импульсов %d, тяга вернулась за %.2f с" % [label, v, v_in, rad_to_deg(ang), bounce, back, res["keep"] * 100.0, impulses, recover])
	return res

func bump(a: RaceRider, b: RaceRider, side: bool) -> Dictionary:
	if side:
		reset(a, Vector3(-200, Y, 100), PI * 0.5, 18.0)            # A едет по +X
		reset(b, Vector3(-193.5 + 0.0, Y, 100 - 6.0), 0.0, 12.0)   # B — сбоку по +Z, в бок A
	else:
		reset(a, Vector3(-200, Y, 140), PI * 0.5, 15.0)
		reset(b, Vector3(-186, Y, 140), -PI * 0.5, 15.0)
	var a_side := 0.0
	var a_back := 0.0
	var b_back := 0.0
	for f in 50:
		await step([a, b], [inp(1.0), inp(1.0)])
		var va := a.get_real_velocity()
		var vb := b.get_real_velocity()
		a_side = maxf(a_side, va.z)
		a_back = minf(a_back, va.x)
		b_back = minf(b_back, vb.z if side else -vb.x)
	if side:
		line("бок: A 18 м/с, B 12 м/с в бок — A получил боком %.2f м/с, B отскочил %.2f м/с" % [a_side, -b_back])
	else:
		line("лоб в лоб 15+15 м/с — откат A %.2f м/с, B %.2f м/с" % [-a_back, -b_back])
	return {"a_side": a_side, "a_back": -a_back, "b_back": -b_back}

## занос: разгон, держим занос с рулём st (1 — в поворот, −0.6 — встречный), потом отпускаем
func drift_run(r: RaceRider, st: float, label: String) -> Dictionary:
	reset(r, Vector3(-100, Y, -150), 0.0, 24.0)
	for f in 20:
		await step([r], [inp(1.0)])
	var v0 := r.speed
	var slips := 0.0
	var rate_sum := 0.0
	var n := 0
	var h0 := atan2(r.vdir.x, r.vdir.z)
	var enter_t := -1.0
	var turn_sum := 0.0
	var prev := h0
	for f in 150:
		await step([r], [inp(1.0, st if f > 0 else 1.0, true)])
		if f >= 30:
			turn_sum += absf(angle_difference(prev, atan2(r.vdir.x, r.vdir.z)))
			slips += slip(r)
			n += 1
		prev = atan2(r.vdir.x, r.vdir.z)
		if enter_t < 0.0 and slip(r) > 0.15:
			enter_t = float(f) / 60.0
	var turned := absf(angle_difference(h0, atan2(r.vdir.x, r.vdir.z)))     # поворот траектории (может быть > 180° — тогда меньше)
	var v1 := r.speed
	var lvl := r.drift_lvl
	var settle := -1.0
	var over := 0.0
	for f in 120:
		await step([r], [inp(1.0)])
		over = maxf(over, slip(r))
		if settle < 0.0 and slip(r) < 0.05:
			settle = float(f) / 60.0
	turned = turn_sum / (120.0 / 60.0)
	var res := {"keep": v1 / v0, "slip": slips / maxf(1.0, n), "enter": enter_t, "settle": settle, "turned": turned, "lvl": lvl}
	line("%s: скорость %.1f→%.1f (%.0f%%), угол скольжения %.0f°, вход %.2f с, дуга %.0f°/с, уровень %d, выход — угол <3° за %.2f с" % [label, v0, v1, res["keep"] * 100.0, rad_to_deg(res["slip"]), enter_t, rad_to_deg(turned), lvl, settle])
	return res

## без заноса: резкий руль на 0,6 с и прямо — сколько корпус едет боком после
func dry(r: RaceRider) -> float:
	reset(r, Vector3(150, Y, -150), 0.0, 26.0)
	for f in 36:
		await step([r], [inp(1.0, 1.0)])
	var peak := 0.0
	var settle := -1.0
	for f in 90:
		await step([r], [inp(1.0)])
		peak = maxf(peak, slip(r))
		if settle < 0.0 and slip(r) < 0.03:
			settle = float(f) / 60.0
	line("сухой асфальт без заноса: угол после руля %.1f°, ровно за %.2f с" % [rad_to_deg(peak), settle])
	return settle

func run(r_race) -> Dictionary:
	race = r_race
	race.paused = true
	pad()
	var a: RaceRider = race.local
	var b: RaceRider = race.riders[1]
	var out := {}
	out["head"] = await wall_hit(a, 0.0, 25.0, "стена в лоб")
	out["side"] = await wall_hit(a, deg_to_rad(55.0), 25.0, "стена вбок 35°")
	out["touch"] = await wall_hit(a, deg_to_rad(82.0), 14.0, "касание 8°")
	out["scrape"] = await wall_hit(a, deg_to_rad(80.0), 25.0, "скольжение вдоль 10°")
	out["press"] = await wall_press(a)
	out["slow"] = await wall_hit(a, 0.0, 6.0, "в лоб медленно")
	out["bhead"] = await bump(a, b, false)
	out["bside"] = await bump(a, b, true)
	out["drift"] = await drift_run(a, 1.0, "занос в поворот")
	out["drift_c"] = await drift_run(a, -0.6, "занос со встречным рулём")
	out["drift_m"] = await drift_run(a, 0.3, "занос средний")
	out["dry"] = await dry(a)
	race.paused = false
	return out

## прижался к стене и держит газ 2 с: сколько раз отбросило (должно быть не больше одного)
func wall_press(r: RaceRider) -> int:
	reset(r, Vector3(60.0 - 0.55 - 0.4, Y, 30), PI * 0.5, 3.0)
	var imp := 0
	var last := 0.0
	for f in 120:
		await step([r], [inp(1.0)])
		var pl := r.wall_push.length()
		if pl > last + 0.8:
			imp += 1
		last = pl
	line("прижат к стене с газом 2 с: отбросов %d, скорость в конце %.1f" % [imp, r.speed])
	return imp
