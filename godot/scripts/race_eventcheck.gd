## Короткая проверка динамических событий трассы (race_events.gd) на «Иркутском тракте»:
## `--fixed-fps 60 --resolution 1280x720 -- --raceeventcheck=<папка>`.
## Зоны → ПРОРЫВ ТРУБЫ (стадии, предупреждение, нет толчка до струи, подброс, один раз за струю, очистка) →
## ПАДАЮЩИЕ БАЛЛОНЫ (зона, падение, удар, прыжок над баллоном, очистка) → сами по себе (не чаще и не больше
## положенного, после финиша — нет) → повтор заезда и выход (ничего не осталось). Снимки ev_*.png. Настройки
## игрока не пишутся. Итог — «RACEEVENTCHECK ok» / «RACEEVENTCHECK ОШИБКА».
extends Node

var main
var out := ""
var fails := 0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	AudioServer.set_bus_mute(0, true)
	RaceSave.persist = false
	_run()

func ok(cond: bool, text: String) -> void:
	if not cond:
		fails += 1
	print(("RACEEVENTCHECK ok: " if cond else "RACEEVENTCHECK ОШИБКА: ") + text)

func phys(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func until(cond: Callable, frames: int) -> bool:
	for i in frames:
		if cond.call():
			return true
		await get_tree().physics_frame
	return bool(cond.call())

func shot(nm: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out.path_join(nm + ".png"))

func put(r: RaceRider, s: float, lat := 0.0, spd := 0.0) -> void:
	var xf: RaceTrack = main.race.track
	var i := xf.at_s(s)
	r.place(Transform3D(Basis(Vector3.UP, atan2(xf.T[i].x, xf.T[i].z)), xf.P[i] + xf.T[i].cross(Vector3.UP).normalized() * lat + Vector3(0, 0.1, 0)))
	r.speed = spd
	r.velocity = Vector3.ZERO
	r.proj = xf.project(r.global_position, {})
	r.s = float(r.proj["s"])
	r.prev_s = r.s

func put_at(r: RaceRider, p: Vector3) -> void:
	r.place(Transform3D(Basis.IDENTITY, p))
	r.speed = 0.0
	r.velocity = Vector3.ZERO

func new_race() -> Race:
	var cfg := RaceMenu.config("single")
	cfg["track"] = "irkutsky_trakt"
	cfg["laps"] = int(RaceData.track("irkutsky_trakt")["laps"])
	cfg["weather"] = "clear"
	cfg["happenings"] = true
	main.start_race(cfg)
	await until(func(): return main.race != null and is_instance_valid(main.race) and main.race.go, 1800)
	var race: Race = main.race
	race.weather.happen_on = false               # старые «ситуации» не мешают (их проверяет --weathercheck)
	for r in race.riders:
		r.set_meta("auto", RaceInput.new())
		if r != race.local:
			put(r, race.track.start_s - 60.0 - r.slot * 4.0, 0.0, 0.0)
	return race

func events_in_tree(n: Node) -> int:
	var c := 1 if n is RaceEvent and not bool((n as RaceEvent).cfg.get("fixture", false)) else 0
	for ch in n.get_children():
		c += events_in_tree(ch)
	return c

func _run() -> void:
	DirAccess.make_dir_recursive_absolute(out)
	await phys(60)
	var race: Race = await new_race()
	if "--ev-only=feel" in OS.get_cmdline_user_args():
		var fc = preload("res://scripts/race_feelcheck.gd").new()
		add_child(fc)
		await fc.run(race)
		get_tree().quit(0)
		return
	if "--ev-only=bots" in OS.get_cmdline_user_args():
		# характеры ботов (race_botcheck.gd): решения по характеру, события, гонка, честность
		var cb = preload("res://scripts/race_botcheck.gd").new()
		add_child(cb)
		await cb.run(race, self)
		print("RACEEVENTCHECK итог: ошибок %d" % fails)
		print("RACEEVENTCHECK ok" if fails == 0 else "RACEEVENTCHECK ОШИБКА")
		get_tree().quit(1 if fails > 0 else 0)
		return
	if "--ev-only=style" in OS.get_cmdline_user_args():
		# STYLE RANK и ощущение игры (race_stylecheck.gd): V-Class, баллоны, трюки, ранги, HUD
		var cs = preload("res://scripts/race_stylecheck.gd").new()
		add_child(cs)
		await cs.run(race, self)
		print("RACEEVENTCHECK итог: ошибок %d" % fails)
		print("RACEEVENTCHECK ok" if fails == 0 else "RACEEVENTCHECK ОШИБКА")
		get_tree().quit(1 if fails > 0 else 0)
		return
	if "--ev-only=v3" in OS.get_cmdline_user_args():
		var c3 = preload("res://scripts/race_eventcheck3.gd").new()
		add_child(c3)
		await c3.run(race, self)
		race.quit(true)
		await phys(10)
		ok(all_events(get_tree().root) == 0, "выход в меню: событий трассы в сцене нет")
		print("RACEEVENTCHECK итог: ошибок %d" % fails)
		print("RACEEVENTCHECK ok" if fails == 0 else "RACEEVENTCHECK ОШИБКА")
		get_tree().quit(1 if fails > 0 else 0)
		return
	var ev: RaceEvents = race.track_events
	ok(ev != null and ev.on, "менеджер событий включён на «Иркутском тракте» (виды: %s)" % [ev.kinds])
	ok(ev.zones.size() >= 3, "найдено зон: %d (%s)" % [ev.zones.size(), ", ".join(ev.zones.map(func(z): return "%.0f" % float(z["s"])))])
	ev.on = false                                # сначала — вручную
	var obst0: int = race.obstacles.size()
	var L := race.local
	var zs: float = float(ev.zones[0]["s"])
	# ================= ПРОРЫВ ТРУБЫ =================
	put(L, zs - 60.0, 0.0, 0.0)
	await phys(3)
	var pipe = ev.start("pipe_burst", zs, 12345, {"x": 0}, race.t)
	await phys(2)
	ok(pipe.stage == "prep", "труба: сначала подготовка (стадия %s)" % pipe.stage)
	ok(ev.ev_log.any(func(x): return x[1] == "pipe_burst" and x[3] == "hud_warn"), "труба: игрок в 60 м — предупреждение в HUD")
	var far = ev.start("pipe_burst", zs + race.track.L * 0.5, 777, {"x": 0}, race.t)
	await phys(2)
	ok(not far.warned, "труба на другом конце круга — предупреждения нет")
	far.cleanup()
	ev.active.erase(far)
	# в стадии предупреждения стоящего на люке не подбрасывает
	await until(func(): return pipe.stage == "warn", 300)
	put_at(L, pipe.jet_pos + Vector3(0, 0.3, 0))
	await phys(20)
	ok(pipe.launched == 0 and race.obstacles.size() > obst0, "труба: в предупреждении толчка нет, боты уже объезжают (опасных мест +%d)" % (race.obstacles.size() - obst0))
	put(L, zs - 16.0, 0.0, 0.0)
	await until(func(): return pipe.stage == "active", 300)
	await phys(25)
	await shot("ev_pipe_active")
	put_at(L, pipe.jet_pos + Vector3(0, 0.3, 0))
	var y0: float = L.global_position.y
	var top: float = y0
	for i in 90:
		await get_tree().physics_frame
		top = maxf(top, L.global_position.y)
	ok(pipe.launched == 1 and top - y0 > 2.0, "струя подбросила на %.1f м (подбросов %d)" % [top - y0, pipe.launched])
	await phys(60)
	ok(pipe.launched == 1, "в той же струе повторно не подбрасывает (подбросов %d)" % pipe.launched)
	put(L, zs - 30.0, 0.0, 0.0)
	await until(func(): return not is_instance_valid(pipe) or pipe.done, 600)
	await phys(3)
	ok(not is_instance_valid(pipe) and ev._random_active() == 0 and race.obstacles.size() == obst0, "труба: по окончании узлы и опасные места убраны")
	# ================= ПАДАЮЩИЕ БАЛЛОНЫ =================
	var zc: float = float(ev.zones[1]["s"])
	put(L, zc - 40.0, 0.0, 0.0)
	await phys(3)
	var cy = ev.start("falling_cylinders", zc, 4242, {"n": 4}, race.t)
	await phys(30)
	ok(cy.stage == "warn" and cy.warned, "баллоны: предупреждение (зона и круги на дороге, HUD)")
	await shot("ev_cyl_warn")
	var m: int = maxi(2, int(floor(2.0 * (cy.half - 0.3) / float(cy.cfg["lane"]))))
	ok(cy.cyls.size() <= m - 1 and cy.cyls.size() >= 2, "баллонов %d при %d полосах — одна полоса свободна" % [cy.cyls.size(), m])
	await until(func(): return cy.stage == "active", 300)
	await phys(110)
	await shot("ev_cyl_active")
	var grounded := 0
	for c in cy.cyls:
		if (c["node"] as Node3D).visible and (c["node"] as Node3D).global_position.y < cy.center.y + 1.0:
			grounded += 1
	ok(grounded >= 2, "баллоны упали и лежат/катятся на дороге (%d)" % grounded)
	# удар: стоим вплотную к баллону 0
	var c0: Node3D = cy.cyls[0]["node"]
	var sp0 := 20.0
	put_at(L, c0.global_position - Vector3(0, float(cy.cfg["radius"]), 0) + cy.right * 0.3)
	L.speed = sp0
	await phys(2)
	ok(cy.hit_n == 1 and L.speed < sp0 * 0.7, "удар о баллон: скорость %.1f → %.1f, ударов %d" % [sp0, L.speed, cy.hit_n])
	ok(L.spin_t <= 0.0, "после удара без оглушения (разворота нет)")
	await phys(30)
	ok(cy.hit_n == 1, "тот же баллон второй раз не бьёт")
	# прыжок: над баллоном 1 в воздухе
	var c1: Node3D = cy.cyls[1]["node"]
	var hn: int = cy.hit_n
	put_at(L, c1.global_position + Vector3(0, float(cy.cfg["radius"]) + 0.35, 0))
	L.velocity = Vector3(0, 3.0, 0)
	await phys(2)
	ok(cy.hit_n == hn and cy.clear_n >= 1, "прыжок над баллоном — удара нет (перепрыгнул %d)" % cy.clear_n)
	put(L, zc - 60.0, 0.0, 0.0)
	await until(func(): return not is_instance_valid(cy), 900)
	await phys(3)
	ok(not is_instance_valid(cy) and ev._random_active() == 0 and race.obstacles.size() == obst0 and events_in_tree(race) == 0, "баллоны: по окончании всё убрано")
	# ================= разнообразие мест =================
	for kind in ["falling_cylinders", "pipe_burst", "minibus"]:
		var save_uses: Dictionary = ev.uses.duplicate()
		var save_last: Dictionary = ev.last_zone.duplicate()
		var save_at: Dictionary = ev.zone_at.duplicate()
		ev.zone_at = {}
		var cnt := {}
		var tries := 0
		var rr := RandomNumberGenerator.new()
		rr.seed = 99
		for k in 400:
			L.s = rr.randf() * race.track.L
			L.speed = rr.randf_range(18.0, 30.0)
			var zi := ev._pick_zone(kind, ev.zone_options(kind, L))
			if zi < 0:
				continue
			tries += 1
			cnt[zi] = int(cnt.get(zi, 0)) + 1
			ev.uses["%s:%d" % [kind, zi]] = int(ev.uses.get("%s:%d" % [kind, zi], 0)) + 1
			ev.last_zone[kind] = zi
		var topc := 0
		for zi in cnt:
			topc = maxi(topc, int(cnt[zi]))
		ok(cnt.size() >= mini(6, ev.zones.size() - 2) and float(topc) / maxf(1.0, tries) < 0.25, "%s: за %d выборов — %d разных мест из %d, самое частое — %.0f%%" % [kind, tries, cnt.size(), ev.zones.size(), 100.0 * topc / maxf(1.0, tries)])
		ev.uses = save_uses
		ev.last_zone = save_last
		ev.zone_at = save_at
	# ================= МАРШРУТКА =================
	var zb: float = float(ev.zones[2]["s"])
	put(L, zb - 45.0, 0.0, 0.0)
	await phys(3)
	var bus = ev.start("minibus", zb, 3131, {"x": 0}, race.t)
	ok(float(bus.cfg["size"].x) < bus.half * 2.0 - 2.0, "маршрутка (%.1f м) короче ширины дороги (%.1f м) — объехать можно всегда" % [float(bus.cfg["size"].x), bus.half * 2.0])
	await phys(40)
	ok(bus.stage == "warn" and bus.warned and race.obstacles.size() > obst0, "маршрутка: предупреждение (пунктир пути, аварийка, HUD), боты знают")
	await shot("ev_bus_warn")
	await until(func(): return bus.stage == "active", 400)
	await phys(int(bus.crossing_t() * 60.0 * 0.45))
	await shot("ev_bus_active")
	# удар: стоим на пути кузова чуть впереди него
	var a_now: float = bus.age - float(bus.cfg["warn"])
	var pb: Vector3 = bus.bus_pos(a_now + 0.25)
	put_at(L, pb + bus.tan * 0.2)
	L.speed = 0.0
	var vb0: float = L.wall_push.length()
	var push_max := 0.0
	for k in 30:
		await get_tree().physics_frame
		push_max = maxf(push_max, L.wall_push.length())
	ok(bus.hit_n == 1 and push_max > vb0 + 5.0, "удар маршруткой: толчок %.1f м/с, ударов %d" % [push_max, bus.hit_n])
	await phys(30)
	ok(bus.hit_n == 1, "одного гонщика маршрутка бьёт один раз")
	# прыжок: гонщик над крышей
	var J: RaceRider = race.riders[2]
	a_now = bus.age - float(bus.cfg["warn"])
	put_at(J, bus.bus_pos(a_now + 0.05) + Vector3(0, float(bus.cfg["size"].z) + 0.4, 0))
	J.velocity = Vector3(0, 4.0, 0)
	await phys(2)
	ok(bus.clear_n >= 1 and bus.hit_n == 1, "над крышей маршрутки — удара нет (перепрыгнул %d)" % bus.clear_n)
	put(L, zb - 60.0, 0.0, 0.0)
	put(J, race.track.start_s - 70.0, 0.0, 0.0)
	await until(func(): return not is_instance_valid(bus), 900)
	await phys(3)
	ok(not is_instance_valid(bus) and ev._random_active() == 0 and race.obstacles.size() == obst0, "маршрутка: по окончании всё убрано")
	# ================= ШЛАГБАУМ =================
	var tr: RaceTrack = race.track
	if ev.barrier == null or not is_instance_valid(ev.barrier):
		ev.start("barrier", tr.short_from, 555, {"x": 0}, race.t)
	var bar = ev.barrier
	var main_gap := 1.0e9
	for i in range(0, tr.P.size(), 2):
		for e2 in [-1.0, 1.0]:
			main_gap = minf(main_gap, (tr.P[i] - (bar.pos + bar.rgt * e2 * (bar.width * 0.5 + 0.4))).length() - tr.W[i] * 0.5)
	ok(main_gap > 0.5, "шлагбаум на срезке (%.0f м от развилки), концы стрелы и столб до края главной дороги %.1f м — главная не перекрыта" % [bar.ss, main_gap])
	bar.set_phase("open")
	bar.phase_len = 0.0
	put(L, zb, 0.0, 0.0)
	put_at(L, bar.pos + Vector3(0, 0.1, 0))     # стоим под стрелой
	await until(func(): return bar.phase == "warn", 60)
	bar.phase_len = 0.0
	await phys(40)
	ok(bar.phase == "warn" and bar.holds > 0 and not bar.is_blocking(), "пока гонщик под стрелой — не закрывается (ждал %d кадров)" % bar.holds)
	put(L, tr.short_from - 60.0, 0.0, 0.0)
	await until(func(): return bar.phase == "closed", 300)
	await phys(3)
	ok(bar.phase == "closed" and bar.is_blocking() and not bar.shape.disabled, "закрылся плавно (стрела %.0f°), стена включена" % bar.angle)
	ok(not ev.short_ok(race.riders[1]), "боты не сворачивают на закрытую срезку")
	# въезд в закрытый шлагбаум
	var i0 := tr.short_point(maxf(1.0, bar.ss - 7.0))
	L.place(Transform3D(Basis(Vector3.UP, atan2(tr.ST[i0].x, tr.ST[i0].z)), tr.SP[i0] + Vector3(0, 0.1, 0)))
	L.speed = 14.0
	L.vdir = L.fwd()
	L.set_meta("auto", inp_th(1.0))
	var max_ss := 0.0
	for k in 60:
		await get_tree().physics_frame
		max_ss = maxf(max_ss, float(L.proj.get("ss", 0.0)))
	ok(max_ss < bar.ss + 0.3, "в закрытый шлагбаум не проехать (дальше всего %.1f м при шлагбауме на %.1f м)" % [max_ss, bar.ss])
	await shot("ev_barrier_closed")
	# развернулся и поехал назад к развилке — «НЕ ТУДА» нет
	L.heading = wrapf(L.heading + PI, -PI, PI)
	L.vdir = L.fwd()
	L.speed = 6.0
	var wmax := 0.0
	for k in 120:
		await get_tree().physics_frame
		wmax = maxf(wmax, L.wrong_t)
	ok(wmax < float(RaceData.PHYS["wrong_way"]), "назад от закрытого шлагбаума — без «НЕ ТУДА» (%.2f с)" % wmax)
	L.set_meta("auto", RaceInput.new())
	put(L, tr.short_from - 60.0, 0.0, 0.0)
	bar.phase_len = 0.0
	await until(func(): return bar.phase == "open", 400)
	await phys(3)
	ok(bar.phase == "open" and not bar.is_blocking() and bar.shape.disabled, "открылся: стрела поднята, стены нет")
	print("RACEEVENTCHECK шлагбаум: фазы %s" % [bar.phases_seen])
	# ================= сами по себе =================
	ev.on = true
	ev.next_t = 0.0
	var max_act := 0
	var t_start: float = race.t
	var zl0: int = ev.zone_log.size()
	L.remove_meta("auto")
	var bot := RaceAI.new()
	bot.setup(L, race, "normal", 7)
	for i in 60 * 34:
		L.set_meta("auto", bot.think(1.0 / 60.0))
		await get_tree().physics_frame
		max_act = maxi(max_act, ev._random_active())
	var n_auto: int = ev.zone_log.size() - zl0
	var span: float = race.t - t_start
	ok(n_auto >= 2 and n_auto <= int(span / 10.0) + 1, "за %.0f с само началось %d событий (интервал 10–15 с)" % [span, n_auto])
	ok(max_act <= int(RaceData.EVENT_DIRECTOR["max_active"]), "одновременно не больше %d (было %d)" % [RaceData.EVENT_DIRECTOR["max_active"], max_act])
	var kinds_seen := {}
	for x in ev.zone_log.slice(zl0):
		if true:
			kinds_seen[x[0]] = true
	var allowed: Array = race.track.data.get("events", [])
	var bad: Array = kinds_seen.keys().filter(func(k): return not allowed.has(k))
	ok(bad.is_empty(), "сами начинались только виды этой трассы: %s" % [kinds_seen.keys()])
	print("RACEEVENTCHECK | виды за окно (выбор случайный, могут совпасть): %s" % [kinds_seen.keys()])
	# после финиша — новых нет
	race.finale = true
	var s0: int = ev.started
	for i in 60 * 16:
		await get_tree().physics_frame
	ok(ev.started == s0, "после финиша новые события не начинаются")
	race.finale = false
	# ================= повтор и выход =================
	var old_ev: RaceEvents = ev
	race.restart()
	await phys(5)
	var old_race: Race = race
	await until(func(): return main.race != null and is_instance_valid(main.race) and main.race != old_race and main.race.go, 1800)
	race = main.race
	ok(not is_instance_valid(old_ev) and race.track_events._random_active() == 0 and race.track_events.zone_log.is_empty(), "повтор заезда: старые события ушли, новые с нуля")
	race.quit(true)
	await phys(10)
	ok(all_events(get_tree().root) == 0, "выход в меню: событий трассы (и шлагбаума) в сцене нет")
	print("RACEEVENTCHECK итог: ошибок %d" % fails)
	print("RACEEVENTCHECK ok" if fails == 0 else "RACEEVENTCHECK ОШИБКА")
	get_tree().quit(1 if fails > 0 else 0)

func all_events(n: Node) -> int:
	var c := 1 if n is RaceEvent else 0
	for ch in n.get_children():
		c += all_events(ch)
	return c

func inp_th(th: float) -> RaceInput:
	var r := RaceInput.new()
	r.throttle = th
	return r
