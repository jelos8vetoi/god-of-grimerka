## Проверка STYLE RANK и ощущения игры (вызывает race_eventcheck.gd с ключом `--ev-only=style`):
## `--fixed-fps 60 --disable-vsync --resolution 1600x900 -- --raceeventcheck=<папка> --ev-only=style`.
## Данные рангов и бафов → защита от спама и прыжков на ровном → повышение ранга и бафы (тяга, турбо, предел скорости
## не растёт) → длинное комбо и турбо-импульс → шкала стоит в трюке → физика трюка (длительность от полёта, профиль
## раскрутки, инерция тела, камера) → недокрученный трюк расходует шанс → лёгкое касание и потери → V-Class
## (размер, скос, запрыгивание, импульс посадки один раз, прыжок с крыши один раз) → яркие баллоны (предмет не тронут)
## → сеть (событие «style», мусор не принимается, финиш сбрасывает) → снимки HUD на D, A, S, SSS (st_*.png, крупно
## st_*_zoom.png), вспышка повышения и разрез при потере.
extends Node

var chk                          # race_eventcheck.gd: ok(), put(), phys(), until(), shot()
var race: Race
var ev: RaceEvents
var L: RaceRider
var D := RaceStyleData

func ok(c: bool, t: String) -> void:
	chk.ok(c, "STYLE: " + t)

func line(t: String) -> void:
	print("STYLE | " + t)

func _inp(th: float, jump := false, held := false, trick := 0) -> RaceInput:
	var i := RaceInput.new()
	i.throttle = th
	i.jump = jump
	i.jump_held = held
	i.trick = trick
	return i

func _zone_for(kind: String, need_path := 0.0) -> float:
	for z in ev.zones:
		if kind in z["kinds"] and float(z.get("path", 0.0)) >= need_path:
			return float(z["s"])
	return float(ev.zones[0]["s"])

func _set_pts(p: float) -> void:
	L.style.pts = p
	L.style.hold_t = 0.0
	L.style._update_rank()

func _had(r: RaceRider, k: String, from: int) -> bool:
	for i in range(from, r.events.size()):
		if r.events[i][0] == k:
			return true
	return false

func run(r: Race, c) -> void:
	race = r
	chk = c
	L = race.local
	ev = race.track_events
	ev.on = false
	var t0 := Time.get_ticks_msec()
	_data()
	await _spam()
	await _buffs()
	await _combo()
	await _tricks()
	await _losses()
	await _vclass()
	await _cylinders()
	_net()
	await _hud_shots()
	line("время проверки: %.1f с" % ((Time.get_ticks_msec() - t0) / 1000.0))

## ранги, пороги, бафы — как в задании
func _data() -> void:
	var want := [[0, 0], [2, 3], [4, 5], [6, 8], [10, 12], [15, 20], [20, 25]]
	var good := D.RANKS.size() == 7
	for i in D.RANKS.size():
		var R: Dictionary = D.RANKS[i]
		good = good and roundi(float(R["accel"]) * 100.0) == want[i][0] and roundi(float(R["turbo"]) * 100.0) == want[i][1]
		if i > 0:
			good = good and float(R["at"]) > float(D.RANKS[i - 1]["at"])
	ok(good, "7 рангов D…SSS, пороги растут, бафы разгон/турбо = 0/0, 2/3, 4/5, 6/8, 10/12, 15/20, 20/25 %")
	ok(ResourceLoader.exists(D.FONT) and FileAccess.file_exists("res://assets/fonts/GrenzeGotisch-OFL.txt"), "шрифт Grenze Gotisch и его лицензия OFL лежат в проекте")

## Повторы приносят меньше очков; трюк с ровной дороги оплачивается после посадки.
func _spam() -> void:
	chk.put(L, race.track.start_s + 40.0, 0.0, 0.0)
	await chk.phys(3)
	L.style.reset()
	var gains: Array = []
	for i in 6:
		L.clear_combo(false)
		var before := L.style.pts
		L.course_action("drift", 40, false, 1.0)
		gains.append(L.style.pts - before)
	line("занос I шесть раз подряд: " + ", ".join(gains.map(func(g): return "%.0f" % g)))
	ok(float(gains[1]) < float(gains[0]) * 0.5 and float(gains[5]) < float(gains[0]) * 0.1, "спам одним действием: второй раз %.0f из %.0f, шестой %.0f — почти ничего" % [gains[1], gains[0], gains[5]])
	ok(L.style.rank < 1, "шесть одинаковых заносов не поднимают выше D (%.0f очков)" % L.style.pts)
	L.style.reset()
	L.clear_combo(false)
	L.air_src = ""
	L.air_actions.clear()
	L.trick_mode = 1
	L.trick_t = 0.01
	L._trick_step(0, 0.02)
	ok(is_zero_approx(L.style.pts), "очки за докрученный трюк ждут посадки")
	L._finish_air(-2.0, false)
	L.settle_air_landing()
	ok(is_equal_approx(L.style.pts, 25.0) and is_zero_approx(L.style.combo_pts), "чистый трюк с ровной дороги даёт стиль без вклада в комбо-турбо")

## разные действия поднимают ранг; бафы ощутимы: тяга и турбо, но предел скорости не растёт
func _buffs() -> void:
	L.style.reset()
	L.clear_combo(false)
	var ranks: Array = []
	var cb := func(rk: int, _p: int): ranks.append(rk)
	L.style.rank_changed.connect(cb)
	for a in ["ring", "geyser", "air_4", "land", "roof_land", "bus_clear", "air_2", "cyl_clear", "air_5", "roof_jump"]:
		L.course_action(a, 50, false, 1.0)
	L.style.rank_changed.disconnect(cb)
	line("10 разных действий: очков %.0f, ранг %s, путь %s" % [L.style.pts, _rid(L.style.rank), str(ranks.map(func(x): return _rid(x)))])
	ok(L.style.rank >= 3 and ranks.size() >= 3, "разные действия подряд — ранг растёт по ступеням до %s, событие смены ранга %d раз" % [_rid(L.style.rank), ranks.size()])
	# турбо: заряд с бафом
	_set_pts(float(D.RANKS[4]["at"]) + 20.0)
	L.turbo = 0.0
	L.gain_turbo(10.0)
	ok(is_equal_approx(L.style.accel_mul(), 1.10) and absf(L.turbo - 11.2) < 0.01, "ранг S: тяга ×%.2f, заряд турбо 10 → %.1f" % [L.style.accel_mul(), L.turbo])
	L.turbo = 0.0
	# разгон 6 → 20 м/с на прямой: без ранга, A, S и SSS
	var res := []
	for rk in [-1, 3, 4, 6]:
		chk.put(L, race.track.start_s + 30.0, 0.0, 6.0)
		await chk.phys(2)
		_set_pts(0.0 if rk < 0 else float(D.RANKS[rk]["at"]) + 10.0)
		L.speed = 6.0
		var tt := 0.0
		for f in 240:
			L.style.hold_t = 0.0
			L.set_meta("auto", _inp(1.0))
			await get_tree().physics_frame
			tt += 1.0 / 60.0
			if L.speed >= 20.0:
				break
		res.append(tt)
	line("разгон 6 → 20 м/с: без ранга %.2f с, A %.2f с, S %.2f с, SSS %.2f с" % [res[0], res[1], res[2], res[3]])
	ok(float(res[3]) < float(res[0]) * 0.92 and float(res[2]) < float(res[0]), "ранг ощутим в разгоне: SSS быстрее на %.0f %%, S на %.0f %%" % [100.0 * (1.0 - float(res[3]) / float(res[0])), 100.0 * (1.0 - float(res[2]) / float(res[0]))])
	# предел скорости: на SSS без ускорителей выше vmax не уезжает
	chk.put(L, race.track.start_s + 30.0, 0.0, float(RaceData.PHYS["vmax"]) - 1.0)
	await chk.phys(2)
	_set_pts(float(D.RANKS[6]["at"]) + 100.0)
	L.speed = float(RaceData.PHYS["vmax"]) - 1.0
	var top := 0.0
	for f in 150:
		L.style.hold_t = 0.0
		L.set_meta("auto", _inp(1.0))
		await get_tree().physics_frame
		if L.boost_t <= 0.0 and L.item_boost_t <= 0.0 and not L.turbo_on:
			top = maxf(top, L.speed)
	ok(top <= float(RaceData.PHYS["vmax"]) + 0.3, "предел скорости на SSS не вырос: %.2f м/с при vmax %.0f" % [top, float(RaceData.PHYS["vmax"])])
	L.set_meta("auto", RaceInput.new())

## длинное комбо закончилось чисто — турбо-импульс, один раз
func _combo() -> void:
	chk.put(L, race.track.start_s + 40.0, 0.0, 0.0)
	await chk.phys(3)
	L.style.reset()
	L.clear_combo(false)
	L.boost_t = 0.0
	L.turbo = 0.0
	var e0 := L.events.size()
	for a in ["ring", "geyser", "air_2", "land", "ramp"]:
		L.course_action(a, 50, false, 1.0)
	var n := L.combo
	await chk.until(func(): return _had(L, "combo_finish", e0), 260)
	ok(_had(L, "combo_finish", e0) and L.turbo > 15.0, "комбо ×%d закончилось — турбо-импульс: заряд %.0f, ускорение было" % [n, L.turbo])
	var cnt := 0
	for i in range(e0, L.events.size()):
		if L.events[i][0] == "combo_finish":
			cnt += 1
	ok(cnt == 1, "награда за комбо — один раз (%d)" % cnt)
	# шкала стоит, пока идёт трюк
	_set_pts(700.0)
	L.style.hold_t = 10.0
	var p0 := L.style.pts
	L.style.tick(1.0, true)
	var p1 := L.style.pts
	L.style.tick(1.0, false)
	ok(is_equal_approx(p0, p1) and L.style.pts < p1, "в трюке шкала не тает (%.0f → %.0f), на земле после паузы тает (→ %.0f)" % [p0, p1, L.style.pts])

## физика трюка: длительность от полёта, профиль раскрутки, инерция, камера; недокрутил — весь стиль долой
func _tricks() -> void:
	# длительность от вертикальной скорости (на земле, без полёта): сальто дольше бочки, сильный толчок — резче
	chk.put(L, race.track.start_s + 40.0, 0.0, 0.0)
	await chk.phys(3)
	var d := {}
	for vy in [3.0, 10.0, 16.0]:
		L.velocity = Vector3(0, vy, 0)
		d[vy] = [L.trick_duration(2), L.trick_duration(4)]
	L.velocity = Vector3.ZERO
	line("длительность бочка/сальто: vy 3 → %.2f/%.2f с, vy 10 → %.2f/%.2f с, vy 16 → %.2f/%.2f с" % [d[3.0][0], d[3.0][1], d[10.0][0], d[10.0][1], d[16.0][0], d[16.0][1]])
	ok(float(d[16.0][1]) > float(d[10.0][1]) and float(d[10.0][1]) > float(d[3.0][1]) * 0.98 and float(d[10.0][0]) < float(d[10.0][1]), "длительность трюка зависит от полёта и вида: долгий полёт — размашистее, сальто тяжелее бочки")
	var pr: Array = RaceData.AIR.spin_prof[4]
	var v_lo := L.spin_profile(0.05, pr).y
	var v_mid := L.spin_profile(0.5, pr).y
	var v_hi := L.spin_profile(0.98, pr).y
	ok(v_lo < v_mid * 0.3 and v_hi < v_mid * 0.5 and is_equal_approx(L.spin_profile(1.0, pr).x, 1.0), "профиль сальто: раскрутка %.2f → %.2f → торможение %.2f, ровно один оборот" % [v_lo, v_mid, v_hi])
	# настоящий трюк с трамплина: сальто вперёд рано — докрутил, тело отстаёт и уходит вперёд, камера реагирует
	var rmp: Dictionary = race.track.ramps[0]
	var rlat := float((race.track.data.get("ramps", [{}])[0] as Dictionary).get("lat", 0.0))
	chk.put(L, float(rmp["s0"]) - 26.0, rlat, 21.0)
	_set_pts(float(D.RANKS[2]["at"]) + 10.0)
	var e0 := L.events.size()
	var pressed := false
	var lag_min := 0.0
	var lag_max := 0.0
	var cam_max := 0.0
	var settle := false
	for f in 240:
		var a := _inp(1.0)
		if not pressed and L.ramp_air and L.air_t > 0.1:
			a.trick = 4
			pressed = true
		L.set_meta("auto", a)
		await get_tree().physics_frame
		await get_tree().process_frame
		if L.trick_visual_t > 0.0:
			lag_min = minf(lag_min, L.vis.lag.x)
			lag_max = maxf(lag_max, L.vis.lag.x)
			cam_max = maxf(cam_max, absf(L.trick_cam.x))
		if L.trick_settle_t >= 0.0:
			settle = true
		if _had(L, "land", e0) and f > 30:
			break
	await chk.phys(20)
	line("сальто вперёд: инерция тела %.2f…%.2f рад, камера %.3f рад, «довращение» %s, полёт трюка %.2f с" % [lag_min, lag_max, cam_max, settle, L.trick_dur])
	ok(_had(L, "trick_land", e0) and lag_min < -0.05 and lag_max > 0.03, "сальто: в раскрутке тело отстаёт (%.2f), в торможении уходит вперёд (%.2f)" % [lag_min, lag_max])
	ok(cam_max > 0.01 and cam_max < 0.12 and settle, "камера отвечает умеренно (%.3f рад), после докрученного — «довращение»" % cam_max)
	ok(L.style.pts > float(D.RANKS[2]["at"]), "докрученный трюк с трамплина добавил стиль (%.0f)" % L.style.pts)
	# Поздний трюк расходует один шанс, сохраняя ранг и бафы.
	L.style.reset()
	chk.put(L, float(rmp["s0"]) - 26.0, rlat, 21.0)
	_set_pts(float(D.RANKS[4]["at"]) + 50.0)
	e0 = L.events.size()
	pressed = false
	var h_press := 0.0
	for f in 240:
		var a := _inp(1.0)
		if not pressed and L.ramp_air and L.velocity.y < 0.0 and L._height_above_ground() < 0.8:
			a.trick = 4
			pressed = true
			h_press = L._height_above_ground()
		L.set_meta("auto", a)
		await get_tree().physics_frame
		if _had(L, "land", e0) and pressed:
			break
	await chk.phys(3)
	line("поздний трюк: нажат %s на высоте %.2f м, трюк %s, «не докрутил» %s" % [pressed, h_press, _had(L, "trick", e0), _had(L, "trick_fail", e0)])
	ok(_had(L, "trick_fail", e0) and L.style.rank == 4 and L.style.chances == D.CHANCES - 1 and is_equal_approx(L.style.accel_mul(), 1.10), "трюк у самой земли: потрачен шанс, S и бафы сохранены")
	L.set_meta("auto", RaceInput.new())

func _losses() -> void:
	L.style.reset()
	_set_pts(800.0)
	L.style_lose("light_hit", D.LIGHT_HIT_K * 0.5)
	var after_light := L.style.pts
	ok(after_light < 800.0 and after_light > 500.0 and L.style.chances == D.CHANCES, "лёгкое касание снимает только очки")
	_set_pts(1720.0)
	L.style_lose("hard_hit")
	L.style_lose("bad_landing")
	L.ev("fall")
	L.ev("respawn")
	ok(L.style.pts == 1720.0 and L.style.chances == 2, "удар, посадка, падение и восстановление расходуют только один шанс")
	L.style.recover(D.RECOVERY_TIME, true)
	L.ev("respawn")
	ok(L.style.pts == 1720.0 and L.style.chances == 1, "после второго происшествия сохранён SSS")
	L.style.recover(D.RECOVERY_TIME, true)
	L.style_lose("trick_fail")
	ok(L.style.rank == 5 and L.style.chances == 3 and is_equal_approx(D.progress(L.style.pts), D.DOWNGRADE_PROGRESS), "третье происшествие понижает SSS до SS")
	chk.put(L, race.track.start_s + 60.0, 0.0, 15.0)
	await chk.phys(3)
	_set_pts(800.0)
	L.set_meta("auto", _inp(1.0, true, true))
	await chk.phys(1)
	for f in 70:
		L.style.hold_t = 0.0
		L.set_meta("auto", _inp(1.0))
		await get_tree().physics_frame
	ok(L.style.pts >= 790.0, "простой прыжок без трюка — не ошибка (стиль %.0f)" % L.style.pts)
	L.set_meta("auto", RaceInput.new())

## V-Class: крупнее, скос, запрыгнуть с дороги, импульс посадки и прыжка — один раз на машину
func _vclass() -> void:
	var C: Dictionary = RaceData.EVENTS["vclass"]
	var sz: Vector3 = C["size"]
	var zs := _zone_for("vclass", float(C["path_min"]))
	chk.put(L, zs - 200.0, 0.0, 0.0)
	await chk.phys(3)
	var e = ev.start("vclass", zs, 31337, {"x": 0}, race.t)
	ok(absf(e.look.scale.x - 1.2) < 0.001 and e.shape.shape is ConvexPolygonShape3D and absf(sz.x - 5.14 * 1.2) < 0.05, "V-Class крупнее на 20 %% (%.2f × %.2f × %.2f м), кузов со скосом сзади" % [sz.x, sz.y, sz.z])
	await chk.until(func(): return e.stage == "active", 120)
	await chk.phys(30)
	L.style.reset()
	var landed := false
	var tries := 0
	var how := ""
	var v_before := 0.0
	var v_peak := 0.0
	for mode in ["одним прыжком с удержанием", "прыжком и двойным"]:
		for gap in [3.0, 5.0, 7.0]:
			for rel in [5.0, 8.0]:
				if landed or e.stage != "active":
					break
				tries += 1
				chk.put_at(L, e.car_xf * Vector3(0, 0.1, -sz.x * 0.5 - gap))
				L.heading = atan2(e.car_xf.basis.z.x, e.car_xf.basis.z.z)
				L.vdir = e.car_xf.basis.z
				L.speed = float(C["speed"]) + rel
				L.double_hop_cd = 0.0
				L.double_hop_used = false
				await get_tree().physics_frame
				for f in 90:
					var dbl: bool = mode != "одним прыжком с удержанием" and f == 16
					L.set_meta("auto", _inp(0.3, f == 0 or dbl, f < 16))
					await get_tree().physics_frame
					if e.roof.has(L.slot):
						landed = true
						how = "%s, зазор %.0f м, быстрее машины на %.0f м/с" % [mode, gap, rel]
						break
					var hv := L.get_real_velocity()
					hv.y = 0.0
					v_before = hv.length()
				if not landed:
					L.set_meta("auto", RaceInput.new())
					await chk.phys(30)
	line("V-Class: на крышу — %s (попытка %d)" % [how, tries])
	ok(landed, "запрыгнуть с дороги на крышу: %s, попытка %d" % [how, tries])
	if not landed:
		return
	ok(e.kick_n == 1 and L.item_boost_t > 0.3 and L.style.history.any(func(h): return h[0] == "roof_land"), "посадка на крышу: импульс (ускорение %.2f с) и стиль «НА КРЫШУ»" % L.item_boost_t)
	for f in 80:
		L.set_meta("auto", _inp(1.0))
		await get_tree().physics_frame
		var hv := L.get_real_velocity()
		hv.y = 0.0
		v_peak = maxf(v_peak, hv.length())
	line("V-Class: перед посадкой %.1f м/с, после импульса до %.1f м/с (машина %.0f, vmax %.0f)" % [v_before, v_peak, float(C["speed"]), float(RaceData.PHYS["vmax"])])
	ok(v_peak > float(RaceData.PHYS["vmax"]) + 2.0, "импульс крыши — сильное ускорение: до %.1f м/с" % v_peak)
	await chk.until(func(): return L.is_on_floor() and not e.roof.has(L.slot), 120)
	# снова на крышу той же машины — без импульса
	if e.stage == "active":
		chk.put_at(L, e.car_xf * Vector3(0, sz.z + 0.05, 0.3))
		L.heading = atan2(e.car_xf.basis.z.x, e.car_xf.basis.z.z)
		L.vdir = e.car_xf.basis.z
		L.speed = float(C["speed"])
		L.item_boost_t = 0.0
		for f in 20:
			L.set_meta("auto", _inp(0.0))
			await get_tree().physics_frame
		ok(e.kick_n == 1 and L.item_boost_t <= 0.0, "повторная посадка на ту же машину — импульса нет (выдано %d)" % e.kick_n)
		# прыжок с крыши: выше и дальше, один раз
		L.double_hop_cd = 0.0
		L.set_meta("auto", _inp(0.0, true, true))
		await get_tree().physics_frame
		await get_tree().physics_frame
		var vy := L.velocity.y
		ok(e.jump_n == 1 and vy > float(RaceData.PHYS["hop"]) + 1.0 and L.item_boost_t > 0.3, "прыжок с крыши: вверх %.1f м/с (обычный %.1f), ускорение вперёд" % [vy, float(RaceData.PHYS["hop"])])
		await chk.until(func(): return L.is_on_floor(), 150)
		if e.stage == "active":
			chk.put_at(L, e.car_xf * Vector3(0, sz.z + 0.05, 0.3))
			L.heading = atan2(e.car_xf.basis.z.x, e.car_xf.basis.z.z)
			L.vdir = e.car_xf.basis.z
			L.speed = float(C["speed"])
			for f in 10:
				L.set_meta("auto", _inp(0.0))
				await get_tree().physics_frame
			L.double_hop_cd = 0.0
			L.set_meta("auto", _inp(0.0, true, true))
			await chk.phys(3)
			ok(e.jump_n == 1, "второй прыжок с той же машины — без импульса (выдано %d)" % e.jump_n)
	L.set_meta("auto", RaceInput.new())
	ev.clear_all()
	await chk.phys(5)

## баллоны события — своя яркая раскраска; предмет ТУРБО-БАЛЛОН прежний
func _cylinders() -> void:
	var zs := _zone_for("falling_cylinders")
	chk.put(L, zs - 30.0, 0.0, 0.0)
	await chk.phys(3)
	var e = ev.start("falling_cylinders", zs, 4242, {"x": 0, "n": 3}, race.t)
	await chk.until(func(): return e.stage == "active", 200)
	await chk.phys(70)
	var painted := false
	for c in e.cyls:
		for mi in (c["node"] as Node).find_children("*", "MeshInstance3D", true, false):
			var m = (mi as MeshInstance3D).get_surface_override_material(0)
			if m is ShaderMaterial and (m as ShaderMaterial).shader.resource_path.ends_with("race_cyl_paint.gdshader"):
				painted = true
	var item := RaceItems.model("turbo_balloon", 1.0)
	var clean := true
	for mi in item.find_children("*", "MeshInstance3D", true, false):
		if (mi as MeshInstance3D).get_surface_override_material(0) is ShaderMaterial:
			clean = false
	item.free()
	ok(painted and clean, "баллоны события — сигнальная красно-оранжевая раскраска, предмет ТУРБО-БАЛЛОН прежний")
	race.cam_snap = true
	await chk.phys(4)
	await chk.shot("st_cylinders")
	ev.clear_all()
	await chk.phys(5)

## сеть: подтверждённый стиль от хоста; мусор не принимается; финиш сбрасывает
func _net() -> void:
	var b: RaceRider = race.riders[1] if race.riders[0] == L else race.riders[0]
	b.style.reset()
	race.remote_event(b.slot, "style", [905.25, "ring", "", 3])
	ok(b.style.rank == 4 and b.style.last_action == "ring", "событие «style» от хоста: клиент показывает ранг %s" % _rid(b.style.rank))
	race.remote_event(b.slot, "style", [INF, "ring", "", 2])
	race.remote_event(b.slot, "style", [905, "", "hard_hit", 0])
	race.remote_event(b.slot, "style", [100])
	ok(b.style.rank == 4 and is_equal_approx(b.style.pts, 905.25), "мусор в событии «style» не принимается")
	race.remote_event(b.slot, "style", [905.25, "", "trick_fail", 2])
	ok(b.style.chances == 2 and b.style.rank == 4 and b.style.lost_kind == "trick_fail", "потеря шанса приходит от хоста")
	race.remote_event(b.slot, "style", [1700, "air_4", "", 2])
	race._show_event(b, "finish", 0)
	ok(b.style.pts == 0.0 and b.style.rank < 0, "финиш: стиль и бафы сброшены")
	var e0 := L.events.size()
	L.style.reset()
	L.course_action("ring", 150, false, 1.0)
	var got := false
	for i in range(e0, L.events.size()):
		if L.events[i][0] == "style" and typeof(L.events[i][1]) == TYPE_ARRAY and (L.events[i][1] as Array).size() == 4:
			got = true
	ok(got, "хост рассылает начисление событием «style» [очки, действие, потеря, шансы] (снимок сети не менялся)")
	ok(race.style_music != null and not race.style_music.active() and RaceStyleMusic.tier_of(6) == 4 and RaceStyleMusic.tier_of(3) == 1, "музыка по рангу: интерфейс есть, тем у гонщиков нет — музыка гонки прежняя")

## снимки HUD на D, A, S, SSS в настоящей езде; вспышка повышения и разрез потери
func _hud_shots() -> void:
	chk.put(L, race.track.start_s + 30.0, 0.0, 18.0)
	race.cam_snap = true
	await chk.phys(10)
	var plan := [[0, "drift", "st_D"], [3, "ring", "st_A"], [4, "air_4", "st_S"], [6, "roof_land", "st_SSS"]]
	for p in plan:
		L.style.reset()
		L.clear_combo(false)
		L.course_action("geyser", 50, false, 1.0)
		L.course_action(String(p[1]), 50, false, 1.0)
		var lo := float(D.RANKS[int(p[0])]["at"])
		var span := (float(D.RANKS[int(p[0]) + 1]["at"]) - lo) if int(p[0]) < 6 else 360.0
		_set_pts(lo + 0.55 * span)
		for f in 50:
			L.style.hold_t = 0.0
			L.set_meta("auto", _inp(0.7))
			await get_tree().physics_frame
		await chk.shot(String(p[2]))
		_zoom(String(p[2]))
	# вспышка повышения: S → SS
	_set_pts(float(D.RANKS[4]["at"]) + 10.0)
	for f in 40:
		L.style.hold_t = 0.0
		await get_tree().physics_frame
	_set_pts(float(D.RANKS[5]["at"]) + 10.0)
	await chk.phys(6)
	await chk.shot("st_rankup")
	_zoom("st_rankup")
	# Третья ошибка: разрушение старого знака и появление предыдущего ранга.
	await chk.phys(40)
	for i in D.CHANCES:
		L.style.recover(D.RECOVERY_TIME, true)
		L.style_lose("trick_fail")
	await chk.phys(9)
	await chk.shot("st_break")
	_zoom("st_break")
	L.set_meta("auto", RaceInput.new())
	ok(FileAccess.file_exists(chk.out.path_join("st_SSS.png")), "снимки HUD: st_D, st_A, st_S, st_SSS, вспышка и разрез")

func _zoom(nm: String) -> void:
	var img := Image.load_from_file(chk.out.path_join(nm + ".png"))
	if img == null:
		return
	var k := float(img.get_width()) / 1600.0
	var reg := Rect2i(Vector2i(int(1040 * k), int(0 * k)), Vector2i(int(400 * k), int(280 * k)))
	reg = reg.intersection(Rect2i(Vector2i.ZERO, img.get_size()))
	var z := img.get_region(reg)
	z.resize(z.get_width() * 2, z.get_height() * 2, Image.INTERPOLATE_LANCZOS)
	z.save_png(chk.out.path_join(nm + "_zoom.png"))

func _rid(r: int) -> String:
	return "—" if r < 0 else String(D.rank_info(r)["id"])
