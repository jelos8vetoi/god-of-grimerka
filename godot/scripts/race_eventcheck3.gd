## Проверка DYNAMIC EVENTS V3 (вызывает race_eventcheck.gd с ключом `--ev-only=v3`; снимки — `--ev-shots`).
## 1) Режиссёр на «бумажной» гонке: гонка на паузе, положение гонщиков двигает проверка (лидер, последний,
##    рваный темп со срезкой), менеджер и события — настоящие; считаются ВСТРЕЧИ (человек проехал живое
##    событие), раскладка по кругам, наложения участков. 2) Механики на настоящей физике: баллоны лежат до
##    приезда, струя как трамплин, V-Class (едет, крыша везёт, прыжок с крыши, запрыгнуть, удар в корму,
##    боты), обрушение (ждёт, перекрывает, боты и игрок через срезку, без «НЕ ТУДА», карта и стрелка,
##    контрольные точки, шлагбаум открыт, восстановление), дворник (полоса свободна, удар, очистка).
extends Node

var chk                          # race_eventcheck.gd: ok(), put(), phys(), until(), shot()
var race: Race
var ev: RaceEvents
var L: RaceRider

func ok(c: bool, t: String) -> void:
	chk.ok(c, t)

func line(t: String) -> void:
	print("EV3 | " + t)

func run(r: Race, c) -> void:
	race = r
	chk = c
	L = race.local
	ev = race.track_events
	var shots := "--ev-shots" in OS.get_cmdline_user_args()
	if shots:
		await _shots()
		return
	var only := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--ev3-only="):
			only = a.get_slice("=", 1)
	var t0 := Time.get_ticks_msec()
	if (only == "" or "sim" in only.split(",")):
		_director_sim()
		line("режиссёр: %.1f с" % ((Time.get_ticks_msec() - t0) / 1000.0))
	ev.on = false
	if (only == "" or "cyl" in only.split(",")):
		await _cylinders()
	if (only == "" or "pipe" in only.split(",")):
		await _pipe()
	if (only == "" or "vclass" in only.split(",")):
		await _vclass()
	if (only == "" or "collapse" in only.split(",")):
		await _collapse()
	if (only == "" or "janitor" in only.split(",")):
		await _janitor()
	ev.clear_all()
	await chk.phys(2)
	ok(chk.events_in_tree(ev) == 0 and race.obstacles.size() == race.track.obstacle_pts.size(), "после всех событий ничего не осталось (узлов %d, опасных мест для ботов %d)" % [chk.events_in_tree(ev), race.obstacles.size() - race.track.obstacle_pts.size()])

# =====================================================================================================
# 1. Режиссёр: «бумажные» гонки
# =====================================================================================================
class Fake:
	var r: RaceRider
	var v := 20.0
	var base := 20.0
	var take_short := false
	var ss := -1.0
	var jitter := 0.0

func _fake_step(f: Fake, dt: float, tr: RaceTrack, t: float, e: RaceEvents) -> void:
	var r := f.r
	if r.finished:
		return
	var v := f.base
	if f.jitter > 0.0:
		v = maxf(9.0, f.base + sin(t * 0.37 + float(r.slot)) * f.jitter + sin(t * 1.3) * 2.0)
	r.speed = v
	r.prev_s = r.s
	var span := fposmod(tr.short_to - tr.short_from, tr.L)
	if f.ss >= 0.0:
		f.ss += v * dt
		if f.ss >= tr.SL:
			r.on_short = false
			r.s = fposmod(tr.short_to + f.ss - tr.SL, tr.L)
			f.ss = -1.0
		else:
			r.s = fposmod(tr.short_from + f.ss / tr.SL * span, tr.L)
	else:
		var ns := fposmod(r.s + v * dt, tr.L)
		var crossed := fposmod(tr.short_from - r.s, tr.L) < v * dt + 0.001
		if crossed and tr.SP.size() > 1 and (f.take_short or e.short_forced()):
			r.on_short = true
			f.ss = 0.0
			r.s = tr.short_from
		else:
			r.s = ns
	if fposmod(r.s - tr.start_s, tr.L) < fposmod(r.prev_s - tr.start_s, tr.L) - tr.L * 0.5:
		r.lap += 1
		if r.lap >= race.laps:
			r.finished = true
	r.dist = r.lap * tr.L + fposmod(r.s - tr.start_s, tr.L)

func _sim_race(profile: String, seed_v: int) -> Dictionary:
	var tr: RaceTrack = race.track
	var e := RaceEvents.new()
	race.add_child(e)
	race.track_events = e
	e.setup(race, true, seed_v)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v * 31 + 7
	var fakes: Array = []
	for r in race.riders:
		r.lap = 0
		r.finished = false
		r.on_short = false
		var f := Fake.new()
		f.r = r
		var spot := 0.0
		if r == L:
			match profile:
				"leader":
					f.base = 23.0
					spot = 48.0
				"last":
					f.base = 17.0
					spot = 1.0
				_:
					f.base = 20.0
					f.jitter = 6.0
					f.take_short = rng.randf() < 0.5
					spot = 20.0
		else:
			f.base = rng.randf_range(19.5, 22.5)
			f.take_short = rng.randf() < 0.3
			spot = 5.0 + float(r.slot) * 5.0
		r.s = fposmod(tr.start_s + spot - 0.5, tr.L)
		r.prev_s = r.s
		r.dist = 0.0
		fakes.append(f)
	race.t = 0.0
	var dt := 1.0 / 30.0
	var max_act := 0
	var overlap := 0
	var steps := 0
	while not L.finished and steps < 30 * 400:
		for f in fakes:
			_fake_step(f, dt, tr, race.t, e)
		race.t += dt
		e.tick(dt)
		steps += 1
		var act: Array = e.active.filter(func(x): return not bool(x.cfg.get("fixture", false)) and not x.done)
		max_act = maxi(max_act, act.size())
		for i in act.size():
			for j in range(i + 1, act.size()):
				var a: Vector2 = act[i].span()
				var b: Vector2 = act[j].span()
				if fposmod(b.x - a.x, tr.L) < a.y - a.x or fposmod(a.x - b.x, tr.L) < b.y - b.x:
					overlap += 1
	var per_lap := {}
	var gaps: Array = []
	var last_t := -99.0
	var seen := {}
	for m in e.met_log:
		if int(m[3]) != L.slot:
			continue
		var key := "%s:%d" % [m[1], m[2]]
		per_lap[key] = int(per_lap.get(key, 0)) + 1
		if last_t > -1.0:
			gaps.append(float(m[0]) - last_t)
		last_t = float(m[0])
		seen[m[1]] = true
	var res := {"met": e.met_n.duplicate(), "quota": e.quota.duplicate(), "started": e.started - e.fixtures.size(),
		"per_lap": per_lap, "max_act": max_act, "overlap": overlap, "t": race.t, "min_gap": gaps.min() if not gaps.is_empty() else 0.0}
	e.clear_all()
	race.remove_child(e)
	e.free()
	return res

func _director_sim() -> void:
	var orig := race.track_events
	race.paused = true
	var keep_xf: Array = []
	for r in race.riders:
		keep_xf.append([r.global_transform, r.lap, r.dist, r.s, r.finished])
	var kinds: Array = orig.kinds
	for profile in ["leader", "last", "mixed"]:
		var n := 10
		var sums := {}
		var lap_sums := {}
		var cyl_ok := 0
		var pipe_ok := 0
		var started := 0
		var max_act := 0
		var overlap := 0
		var t_sum := 0.0
		var min_gap := 999.0
		for k in n:
			var rs := _sim_race(profile, 1000 + k * 17 + profile.length() * 101)
			for kd in kinds:
				sums[kd] = int(sums.get(kd, 0)) + int(rs["met"].get(kd, 0))
				for lp in 2:
					var key := "%s:%d" % [kd, lp]
					lap_sums[key] = int(lap_sums.get(key, 0)) + int(rs["per_lap"].get(key, 0))
			if int(rs["met"].get("falling_cylinders", 0)) >= 2:
				cyl_ok += 1
			if int(rs["met"].get("pipe_burst", 0)) >= 4:
				pipe_ok += 1
			started += int(rs["started"])
			max_act = maxi(max_act, int(rs["max_act"]))
			overlap += int(rs["overlap"])
			t_sum += float(rs["t"])
			min_gap = minf(min_gap, float(rs["min_gap"]))
		var parts: Array = []
		for kd in kinds:
			parts.append("%s %.1f (круг 1: %.1f, круг 2: %.1f)" % [kd, float(sums[kd]) / n, float(lap_sums["%s:0" % kd]) / n, float(lap_sums["%s:1" % kd]) / n])
		line("%s: гонка %.0f с, запусков %.1f, встреч за гонку — %s" % [profile, t_sum / n, float(started) / n, ", ".join(parts)])
		line("%s: баллоны ≥2 встреч в %d/%d гонок, струи ≥4 — в %d/%d; одновременно до %d; наложений участков %d; ближайшие встречи через %.1f с" % [profile, cyl_ok, n, pipe_ok, n, max_act, overlap, min_gap])
		var cyl_avg := float(sums["falling_cylinders"]) / n
		ok(cyl_avg >= 2.0 and cyl_avg <= 3.2 and cyl_ok >= n - 2, "%s: баллоны встречаются %.1f раза за гонку (норма 2–3; ≥2 — в %d из %d)" % [profile, cyl_avg, cyl_ok, n])
		ok(float(sums["pipe_burst"]) / n >= 3.5, "%s: струи — %.1f встречи за гонку (V2 — около 2)" % [profile, float(sums["pipe_burst"]) / n])
		ok(float(sums["vclass"]) / n >= 1.5 and float(sums["janitor"]) / n >= 1.0 and float(sums["minibus"]) / n >= 1.0, "%s: V-Class %.1f, дворник %.1f, маршрутка %.1f за гонку" % [profile, float(sums["vclass"]) / n, float(sums["janitor"]) / n, float(sums["minibus"]) / n])
		ok(float(sums["collapse"]) / n >= 0.6, "%s: обрушение встречено %.1f раза за гонку (норма 1)" % [profile, float(sums["collapse"]) / n])
		var l1 := 0
		var l2 := 0
		for kd in kinds:
			l1 += int(lap_sums["%s:0" % kd])
			l2 += int(lap_sums["%s:1" % kd])
		ok(l1 > 0 and l2 > 0 and float(mini(l1, l2)) / float(maxi(l1, l2)) > 0.5, "%s: встречи на обоих кругах (%.1f и %.1f за круг)" % [profile, float(l1) / n, float(l2) / n])
		ok(overlap == 0, "%s: участки событий не накладываются" % profile)
		ok(max_act <= int(RaceData.EVENT_DIRECTOR["max_active"]), "%s: одновременно не больше %d" % [profile, RaceData.EVENT_DIRECTOR["max_active"]])
	race.track_events = orig
	for k in race.riders.size():
		var r: RaceRider = race.riders[k]
		r.global_transform = keep_xf[k][0]
		r.lap = keep_xf[k][1]
		r.dist = keep_xf[k][2]
		r.s = keep_xf[k][3]
		r.prev_s = r.s
		r.finished = keep_xf[k][4]
		r.on_short = false
	race.paused = false

# =====================================================================================================
# 2. Механики на физике
# =====================================================================================================
func _zone_for(kind: String, need_path := 0.0) -> float:
	for z in ev.zones:
		if kind in z["kinds"] and float(z.get("path", 0.0)) >= need_path:
			return float(z["s"])
	return float(ev.zones[0]["s"])

func _drive_ai(r: RaceRider, seconds: float, on_frame := Callable()) -> void:
	var ai := RaceAI.new()
	ai.setup(r, race, "hard", 99)
	for i in int(seconds * 60.0):
		r.set_meta("auto", ai.think(1.0 / 60.0))
		await get_tree().physics_frame
		if on_frame.is_valid() and bool(on_frame.call()):
			break
	r.set_meta("auto", RaceInput.new())

func _inp(th: float, jump := false, held := false) -> RaceInput:
	var i := RaceInput.new()
	i.throttle = th
	i.jump = jump
	i.jump_held = held
	return i

## баллоны: лежат на дороге, пока игрок доезжает; свободная полоса
func _cylinders() -> void:
	var tr: RaceTrack = race.track
	var C: Dictionary = RaceData.EVENTS["falling_cylinders"]
	# на «бумаге»: 120 раскладок — все остановились на дороге, всегда есть проезд шире гонщика
	var off := 0
	var narrow := 0
	var zs := _zone_for("falling_cylinders")
	for k in 120:
		var e= ev.start("falling_cylinders", zs, 5000 + k, {"n": 4 if k % 2 == 0 else 3}, race.t)
		var lats: Array = []
		for cy in e.cyls:
			var ps: Array = e._pose(cy, 30.0)
			lats.append(float(ps[3]))
			if absf(float(ps[3])) > e.half - float(C["curb"]) - float(C["radius"]) + 0.01:
				off += 1
		lats.sort()
		var edges: Array = [-e.half] + lats + [e.half]
		var gap := 0.0
		for j in edges.size() - 1:
			gap = maxf(gap, float(edges[j + 1]) - float(edges[j]) - float(C["radius"]) * (2.0 if j > 0 and j < edges.size() - 2 else 1.0))
		if gap < 2.2:
			narrow += 1
		ev.active.erase(e)
		e.cleanup()
	ok(off == 0, "баллоны: остановились на дороге у бордюра во всех 120 раскладках (с дороги ушли %d)" % off)
	ok(narrow == 0, "баллоны: проезд шире гонщика остаётся всегда (узко в %d из 120)" % narrow)
	# на физике: игрок едет ботом, событие запускается на нормальном расстоянии — к его приезду баллоны на месте
	chk.put(L, zs - 150.0, 0.0, 20.0)
	await chk.phys(30)
	var e2= ev.start("falling_cylinders", zs, 4242, {"n": 4}, race.t)
	var box := {"at": -1}
	var t_start := race.t
	await _drive_ai(L, 12.0, func():
		if e2.met.has(L.slot) and int(box["at"]) < 0:
			box["at"] = e2.alive()
		return int(box["at"]) >= 0)
	var at_pass := int(box["at"])
	ok(e2.met.has(L.slot), "баллоны: игрок проехал событие, пока оно живое (через %.1f с после запуска)" % (float(e2.met.get(L.slot, race.t)) - t_start))
	ok(at_pass == e2.cyls.size(), "баллоны: когда игрок поравнялся — на дороге все %d из %d (V2 — укатывались и таяли)" % [at_pass, e2.cyls.size()])
	ev.clear_all()

## струя: подбрасывает въехавшего, полёт помечен для будущих трюков, обычные правила прыжка
func _pipe() -> void:
	var zs := _zone_for("pipe_burst") + 6.0
	var e= ev.start("pipe_burst", zs, 777, {"x": 0}, race.t)
	var tr: RaceTrack = race.track
	var i := tr.at_s(zs)
	var lat: float = (e.jet_pos - tr.P[i]).dot(tr.T[i].cross(Vector3.UP).normalized())
	chk.put(L, zs - 45.0, lat, 18.0)
	var src := ""
	var peak := 0.0
	var landed_clear := false
	for f in 60 * 7:
		var inp := _inp(0.6)
		if src == "":
			# руль на струю (дорога изгибается): поперечный промах в системе гонщика
			var to: Vector3 = e.jet_pos - L.global_position
			to.y = 0.0
			var rt: Vector3 = (L.vdir as Vector3).cross(Vector3.UP).normalized()
			inp.steer = clampf(to.dot(rt) * 0.6, -1.0, 1.0)
		L.set_meta("auto", inp)
		await get_tree().physics_frame
		if L.air_src != "":
			src = L.air_src
		peak = maxf(peak, L.global_position.y - tr.P[i].y)
		if src != "" and L.is_on_floor() and L.air_src == "":
			landed_clear = true
			break
	L.set_meta("auto", RaceInput.new())
	ok(e.launched >= 1 and peak > 2.5, "струя: въехал — подбросило на %.1f м (импульс не менялся: %.1f м/с)" % [peak, float(RaceData.EVENTS["pipe_burst"]["impulse"])])
	ok(src == "geyser" and landed_clear, "струя: полёт помечен air_src «geyser» для будущих трюков, при приземлении метка снята")
	ev.clear_all()

## V-Class
func _vclass() -> void:
	var tr: RaceTrack = race.track
	var C: Dictionary = RaceData.EVENTS["vclass"]
	var sz: Vector3 = C["size"]
	var zs := _zone_for("vclass", float(C["path_min"]))
	chk.put(L, zs - 200.0, 0.0, 0.0)
	await chk.phys(3)
	var obs0 := race.obstacles.size()
	var e= ev.start("vclass", zs, 31337, {"x": 0}, race.t)
	ok(e.path_len >= float(C["path_min"]), "V-Class: чистый путь впереди %.0f м (едет %.1f с)" % [e.path_len, e.len_of("active")])
	await chk.until(func(): return e.stage == "active", 120)
	var s0: float = e.car_s
	await chk.phys(120)
	var moved: float = fposmod(e.car_s - s0, tr.L)
	ok(moved > float(C["speed"]) * 1.2 and moved < float(C["speed"]) * 2.2, "V-Class: едет вперёд по трассе (%.1f м за 2 с при %.0f м/с)" % [moved, float(C["speed"])])
	var lat: float = (e.car_xf.origin - tr.P[tr.at_s(e.car_s)]).dot(tr.T[tr.at_s(e.car_s)].cross(Vector3.UP).normalized())
	var half: float = tr.W[tr.at_s(e.car_s)] * 0.5
	ok(half * 2.0 - sz.y - float(C["edge_gap"]) > 7.0, "V-Class: занимает одну полосу у края (сдвиг %.1f м, свободно %.1f м дороги)" % [lat, half * 2.0 - sz.y - float(C["edge_gap"])])
	ok(race.obstacles.size() > obs0, "V-Class: боты видят машину (опасных мест %d)" % (race.obstacles.size() - obs0))
	# крыша: поставить на крышу — везёт, не «застрял», скорость в мире — как у машины
	e.kicked[L.slot] = 0                         # импульс первой посадки проверяет race_stylecheck; здесь — только перевозка
	chk.put_at(L, e.car_xf * Vector3(0, sz.z + 0.05, 0.3))
	L.heading = atan2(e.car_xf.basis.z.x, e.car_xf.basis.z.z)
	L.vdir = e.car_xf.basis.z
	L.speed = float(C["speed"])
	var p0 := L.global_position
	var stuck := false
	for f in 90:
		L.set_meta("auto", _inp(0.0))
		await get_tree().physics_frame
		if L.has_meta("fell") or L.stuck_t > 0.5:
			stuck = true
	var wv := (L.global_position - p0).length() / 1.5
	ok(e.on_roof(L) and e.roof.has(L.slot), "V-Class: стоит на крыше 1,5 с и не падает")
	ok(absf(wv - float(C["speed"])) < 2.5 and not stuck, "V-Class: крыша везёт — %.1f м/с в мире (машина %.0f), «застрял» нет" % [wv, float(C["speed"])])
	# прыжок с крыши: обычный, затем двойной; скорость машины сохраняется
	L.double_hop_cd = 0.0
	L.set_meta("auto", _inp(0.0, true, true))
	await get_tree().physics_frame
	var left: bool = not e.roof.has(L.slot)
	var dj := false
	for f in 50:
		L.set_meta("auto", _inp(0.0, f == 14, f < 14))
		await get_tree().physics_frame
		if L.double_hop_used:
			dj = true
	var hv := L.get_real_velocity()
	hv.y = 0.0
	ok(left and L.air_src == "roof" or left and not L.is_on_floor(), "V-Class: прыжок с крыши — сошёл с машины (метка air_src «roof» для будущих трюков)")
	ok(dj, "V-Class: с крыши работает двойной прыжок")
	ok(hv.length() > float(C["speed"]) * 0.6, "V-Class: спрыгнув, сохранил скорость машины (%.1f м/с)" % hv.length())
	L.set_meta("auto", RaceInput.new())
	await chk.until(func(): return L.is_on_floor(), 120)
	# запрыгнуть с дороги: сзади в её полосе, прыжок с удержанием + двойной — пробуем несколько разгонов
	var landed := false
	var tries := 0
	for gap in [3.0, 5.0, 7.0]:
		for rel in [5.0, 8.0]:
			if landed or e.stage != "active":
				break
			tries += 1
			var back: Vector3 = e.car_xf * Vector3(0, 0.1, -sz.x * 0.5 - gap)
			chk.put_at(L, back)
			L.heading = atan2(e.car_xf.basis.z.x, e.car_xf.basis.z.z)
			L.vdir = e.car_xf.basis.z
			L.speed = float(C["speed"]) + rel
			L.double_hop_cd = 0.0
			L.double_hop_used = false
			await get_tree().physics_frame
			for f in 90:
				L.set_meta("auto", _inp(0.3, f == 0 or f == 16, f < 16))
				await get_tree().physics_frame
				if e.roof.has(L.slot):
					landed = true
					break
			L.set_meta("auto", RaceInput.new())
			await chk.phys(30)
	ok(landed, "V-Class: с дороги на крышу — прыжок с удержанием и двойной (вышло с %d-й попытки разгона)" % tries)
	# удар в корму: быстрее машины, без прыжка — откидывает назад от кормы, но не останавливает в ноль
	if e.stage == "active":
		await chk.until(func(): return not e.roof.has(L.slot), 120)
		var back2: Vector3 = e.car_xf * Vector3(0, 0.1, -sz.x * 0.5 - 4.0)
		chk.put_at(L, back2)
		L.heading = atan2(e.car_xf.basis.z.x, e.car_xf.basis.z.z)
		L.vdir = e.car_xf.basis.z
		L.speed = float(C["speed"]) + 9.0
		var hit := false
		var after := 0.0
		var h_pos := Vector3.ZERO
		var h_f := -1
		for f in 60:
			L.set_meta("auto", _inp(1.0))
			await get_tree().physics_frame
			if L.wall_bounce_t > 0.0 and not hit:
				hit = true
				h_pos = L.global_position
				h_f = f
			if hit and f == h_f + 15:
				after = (L.global_position - h_pos).dot(e.car_xf.basis.z) / 0.25
				break
		L.set_meta("auto", RaceInput.new())
		var rel_after: float = after - float(C["speed"])
		ok(hit and rel_after < -0.5 and after > 2.0, "V-Class: удар в корму (сближение 9 м/с) — откинуло относительно машины на %.1f м/с, вперёд едет %.1f м/с (не встал в ноль)" % [rel_after, after])
	# конец: машина исчезает, тело и опасные места убраны
	var we: WeakRef = weakref(e)
	await chk.until(func(): return we.get_ref() == null or we.get_ref().done, 60 * 25)
	await chk.phys(3)
	ok(chk.events_in_tree(ev) == 0 and race.obstacles.size() == obs0, "V-Class: в конце убрана (узлов %d)" % chk.events_in_tree(ev))
	ev.clear_all()

## обрушение
func _collapse() -> void:
	var tr: RaceTrack = race.track
	var C: Dictionary = RaceData.EVENTS["collapse"]
	ok(RaceEvents.KINDS["collapse"].possible(tr), "обрушение: на «Иркутском тракте» есть место (срезка далеко от провала)")
	var bar= ev.barrier
	if bar == null:
		ev.start("barrier", tr.short_from, 1, {"x": 0}, race.t)
		bar = ev.barrier
	bar.set_phase("closed")
	await chk.phys(2)
	# кто-то стоит на главной между развилкой и провалом — провал не наступает
	var b1: RaceRider = race.riders[1]
	chk.put(b1, tr.short_from + 20.0, 0.0, 0.0)
	chk.put(L, tr.short_from - 160.0, 0.0, 0.0)
	await chk.phys(3)
	var e= ev.start("collapse", tr.short_from, 99, {"x": 0}, race.t)
	ok(ev.short_forced() and ev.must_short(race.riders[2]), "обрушение: трещины — путь только через срезку, боты обязаны на неё")
	await chk.phys(10)
	ok(bar.phase in ["opening", "open"], "обрушение: шлагбаум на срезке открывается (фаза %s)" % bar.phase)
	ok(ev.route_short(L), "обрушение: мини-карта ведёт игрока через срезку")
	await chk.phys(int(float(C["crack_t"]) * 60.0) + 30)
	ok(e.phase == "crack" and e.holds > 0, "обрушение: пока гонщик на главной за развилкой — провал ждёт (%d кадров)" % e.holds)
	chk.put(b1, tr.start_s - 60.0, 0.0, 0.0)
	await chk.until(func(): return e.phase == "down", 30)
	await chk.phys(3)
	ok(e.phase == "down" and not e.shape.disabled, "обрушение: гонщик уехал — дорога провалилась, проезд по главной закрыт")
	ok(not ev.block_info().is_empty(), "обрушение: провал отмечен на мини-карте")
	# игрок едет по главной прямо в провал — не проезжает; разворачивается — без «НЕ ТУДА», стрелка назад
	chk.put(L, tr.short_from + 8.0, 0.0, 18.0)
	L.on_short = false
	var max_s := 0.0
	for f in 60 * 3:
		L.set_meta("auto", _inp(1.0))
		await get_tree().physics_frame
		max_s = maxf(max_s, fposmod(L.s - tr.short_from, tr.L))
	ok(max_s < e.block_s - tr.short_from - float(C["len"]) * 0.5 + 1.0, "обрушение: по главной не проехать (дальше %.1f м от развилки, провал с %.1f м)" % [max_s, e.block_s - tr.short_from - float(C["len"]) * 0.5])
	ok(ev.dead_end(L), "обрушение: в тупике стрелка показывает назад, к развилке")
	var wmax := 0.0
	var rev := RaceInput.new()
	rev.brake = 1.0
	for f in 60 * 2:
		L.set_meta("auto", rev)
		await get_tree().physics_frame
		wmax = maxf(wmax, L.wrong_t)
	ok(wmax < float(RaceData.PHYS["wrong_way"]), "обрушение: назад к развилке — без «НЕ ТУДА» (%.2f с)" % wmax)
	# бот и игрок с подъезда: оба уходят на срезку, контрольные точки по порядку
	var bot: RaceRider = race.riders[2]
	chk.put(bot, tr.short_from - 90.0, 1.5, 18.0)
	chk.put(L, tr.short_from - 120.0, -1.5, 18.0)
	L.next_gate = _gate_after(tr.short_from - 125.0)
	L.set_meta("armed", true)
	var gates_seq: Array = []
	var cue_seen := false
	var bot_short := false
	var bot_ai := RaceAI.new()
	bot_ai.setup(bot, race, "hard", 5)
	bot_ai.go_short = false
	bot_ai.shortcut_lap = bot.lap
	var ai := RaceAI.new()
	ai.setup(L, race, "hard", 6)
	ai.go_short = false
	ai.shortcut_lap = L.lap
	var g_prev := L.next_gate
	var bot_max := -999.0
	for f in 60 * 16:
		bot.set_meta("auto", bot_ai.think(1.0 / 60.0))
		L.set_meta("auto", ai.think(1.0 / 60.0))
		await get_tree().physics_frame
		if L.next_gate != g_prev:
			gates_seq.append(g_prev)
			g_prev = L.next_gate
		if not ev.fork_cue(L).is_empty():
			cue_seen = true
		if bot.on_short:
			bot_short = true
		if not bot.on_short:
			var rb := fposmod(bot.s - tr.short_from + tr.L * 0.5, tr.L) - tr.L * 0.5
			if rb > 0.0 and rb < 200.0:
				bot_max = maxf(bot_max, rb)
		if gates_seq.size() >= 2 and not L.on_short:
			break
	bot.set_meta("auto", RaceInput.new())
	L.set_meta("auto", RaceInput.new())
	ok(bot_short and bot_max < 10.0, "обрушение: бот, не собиравшийся на срезку, свернул на неё (на главной за развилкой не дальше %.1f м)" % maxf(bot_max, 0.0))
	ok(cue_seen, "обрушение: на подъезде к развилке стрелка указывает въезд в срезку")
	var exp_seq: Array = []
	var gk := _gate_after(tr.short_from - 125.0)
	for k in gates_seq.size():
		exp_seq.append((gk + k) % tr.gates.size())
	ok(gates_seq.size() >= 2 and gates_seq == exp_seq, "обрушение: контрольные точки — по порядку через срезку (%s)" % [gates_seq])
	# восстановление
	e.phase_len = 0.0
	var seen_ph: Array = e.phases_seen
	var wc: WeakRef = weakref(e)
	await chk.until(func(): return wc.get_ref() == null or wc.get_ref().phase in ["restore", "gone"] or wc.get_ref().done, 30)
	await chk.until(func(): return wc.get_ref() == null or wc.get_ref().done, 200)
	await chk.phys(3)
	ok(not ev.short_forced() and ev.block_info().is_empty() and chk.events_in_tree(ev) == 0, "обрушение: дорога восстановлена, маршрут обычный, всё убрано")
	ok("crack" in seen_ph and "down" in seen_ph and "restore" in seen_ph, "обрушение: фазы %s" % [seen_ph])

func _gate_after(s: float) -> int:
	var tr: RaceTrack = race.track
	var best := 0
	var bd := 1e9
	for k in tr.gates.size():
		var d := fposmod(float(tr.gates[k]["s"]) - s, tr.L)
		if d < bd:
			bd = d
			best = k
	return best

## дворник
func _janitor() -> void:
	var tr: RaceTrack = race.track
	var C: Dictionary = RaceData.EVENTS["janitor"]
	var zs := _zone_for("janitor")
	var narrow := 0
	var off := 0
	var traj := {}
	for k in 80:
		var e= ev.start("janitor", zs, 9000 + k, {"x": 0}, race.t)
		var lats: Array = []
		for p in e.pieces:
			var ps: Array = e._pose(p, 30.0)
			lats.append(float(ps[3]))
			traj["%.2f/%.2f" % [float(p["tf"]), float(p["apex"])]] = true
			if absf(float(ps[3])) > e.half:
				off += 1
		lats.sort()
		var edges: Array = [-e.half] + lats + [e.half]
		var gap := 0.0
		for j in edges.size() - 1:
			gap = maxf(gap, float(edges[j + 1]) - float(edges[j]) - float(C["size"]))
		if gap < 1.9:
			narrow += 1
		ev.active.erase(e)
		e.cleanup()
	ok(off == 0 and narrow == 0, "дворник: в 80 раскладках мусор на дороге, проезд шире гонщика всегда есть (узко %d, за краем %d)" % [narrow, off])
	ok(traj.size() > 200, "дворник: траектории разные (%d разных дуг)" % traj.size())
	# удар: прямо в кусок
	chk.put(L, zs - 80.0, 0.0, 0.0)
	await chk.phys(3)
	var e2= ev.start("janitor", zs, 4321, {"x": 0}, race.t)
	await chk.until(func(): return e2.stage == "active" and e2.active_t() > 4.0, 60 * 8)
	var target: Dictionary = e2.pieces[0]
	var tp: Array = e2._pose(target, e2.active_t())
	var i := tr.at_s(zs + float(target["d"]))
	chk.put(L, zs + float(target["d"]) - 25.0, float(tp[3]), 16.0)
	var v0 := 0.0
	var v1 := 0.0
	for f in 90:
		L.set_meta("auto", _inp(0.7))
		await get_tree().physics_frame
		var hit_local: bool = false
		for k in e2.pieces.size():
			hit_local = hit_local or e2.hits.get("%d:%d" % [k, L.slot], "") == "hit"
		if not hit_local:
			v0 = L.speed
		elif v1 == 0.0:
			v1 = L.speed
			break
	L.set_meta("auto", RaceInput.new())
	ok(e2.hit_n >= 1 and v1 > 0.0 and v1 / maxf(v0, 0.1) > 0.7 and v1 / maxf(v0, 0.1) < 0.95, "дворник: удар о мусор — умеренная потеря скорости (%.1f → %.1f м/с)" % [v0, v1])
	var wj: WeakRef = weakref(e2)
	await chk.until(func(): return wj.get_ref() == null or wj.get_ref().done, 60 * 10)
	await chk.phys(3)
	ok(chk.events_in_tree(ev) == 0, "дворник: после события всё убрано")

# =====================================================================================================
# снимки (отдельный короткий прогон с картинкой)
# =====================================================================================================
func _shots() -> void:
	var tr: RaceTrack = race.track
	ev.on = false
	# V-Class: игрок на крыше
	var C: Dictionary = RaceData.EVENTS["vclass"]
	var zs := _zone_for("vclass", float(C["path_min"]))
	chk.put(L, zs - 200.0, 0.0, 0.0)
	var e= ev.start("vclass", zs, 31337, {"x": 0}, race.t)
	await chk.until(func(): return e.stage == "active", 120)
	await chk.phys(40)
	chk.put_at(L, e.car_xf * Vector3(0, float((C["size"] as Vector3).z) + 0.05, -1.0))
	L.heading = atan2(e.car_xf.basis.z.x, e.car_xf.basis.z.z)
	L.vdir = e.car_xf.basis.z
	race.cam_snap = true
	await chk.phys(50)
	await chk.shot("ev3_vclass_roof")
	ev.clear_all()
	# обрушение: подъезд к развилке
	chk.put(L, tr.short_from - 45.0, 0.0, 0.0)
	var c2= ev.start("collapse", tr.short_from, 7, {"x": 0}, race.t)
	race.cam_snap = true
	await chk.until(func(): return c2.phase == "down", 60 * 6)
	await chk.phys(20)
	await chk.shot("ev3_collapse_fork")
	chk.put(L, tr.short_from + 18.0, 0.0, 0.0)
	race.cam_snap = true
	await chk.phys(30)
	await chk.shot("ev3_collapse_block")
	ev.clear_all()
	# дворник
	var zj := _zone_for("janitor")
	chk.put(L, zj - 30.0, 0.0, 0.0)
	race.cam_snap = true
	var j= ev.start("janitor", zj, 4321, {"x": 0}, race.t)
	await chk.until(func(): return j.stage == "active" and j.active_t() > 1.6, 60 * 6)
	await chk.shot("ev3_janitor")
	ev.clear_all()
	# баллоны лежат у бордюра
	var zc := _zone_for("falling_cylinders")
	chk.put(L, zc - 28.0, 0.0, 0.0)
	race.cam_snap = true
	var cy= ev.start("falling_cylinders", zc, 4242, {"n": 4}, race.t)
	await chk.until(func(): return cy.stage == "active" and cy.active_t() > 4.0, 60 * 8)
	await chk.shot("ev3_cylinders_rest")
	ev.clear_all()
