## VACUUM RACING — менеджер гонки (самостоятельное игровое состояние: main.race; сюжет, опыт и сохранение кампании
## здесь не участвуют). Строит трассу (race_track.gd), ставит участников (race_rider.gd) на старт, ведёт
## последовательность «облёт → 3-2-1-ЖМИ → гонка → финиш → результаты», считает контрольные точки и круги
## (неправильный порядок не засчитывается), места, предметы, ловушки, толкотню гонщиков, возврат упавших,
## догоняющий механизм ботов, рекорды (race_save.gd). Камера — своя, HUD — race_hud.gd.
##
## Кто управляет участником, гонке всё равно: ввод приходит как RaceInput (игрок, бот или сеть). Всё, что
## решает исход (движение, круги, предметы, случайность), считает только «власть» — authority: офлайн это сама
## игра, в сетевой гонке — хост (race_net.gd); клиент тогда показывает присланные снимки.
class_name Race
extends Node3D

signal state_changed(s: String)

var main
var cfg := {}                  # {track, laps, mode: single/time/online, level, rider, name, seed}
var track: RaceTrack
var riders: Array = []         # RaceRider
var local: RaceRider           # кем играет этот компьютер
const ChaseCamera := preload("res://scripts/race_camera.gd")
var cam: ChaseCamera
var hud                        # RaceHud
var fx
var state := "intro"           # intro / countdown / race / done / results
var st := 0.0                  # время в состоянии
var t := 0.0                   # часы гонки (с «ЖМИ»)
var go := false
var laps := 3
var rng := RandomNumberGenerator.new()
var boxes: Array = []          # [{pos, node, t}]
var hazards: Array = []        # [{kind, pos, r, life, owner, hits, hit, node}]
var tethers: Array = []        # [{from, to, t}]
var obstacles: Array = []
var order: Array = []          # финишировавшие по порядку
var results: Array = []        # [{rider, title, time, best, est}]
var sound_on := true
var authority := true
var net                        # race_net.gd в сетевой гонке
var paused := false
var autopilot: RaceAI          # после финиша игрока ведёт бот
var touching_riders := {}
var trauma := 0.0
var look_back := false
var jump_presses := 0
var trick_press := 0
var jump_down := false
var dust_vis := 0.0            # игрок в облаке пыли (HUD)
var new_record := ""
var stats := {"frames": 0, "slow": 0}
var online := false              # сетевая гонка (race_net.gd)
var hazard_id := 0
var snap_host_t := -1.0          # клиент: время хоста в последнем снимке
var snap_local_t := 0.0          # и когда он пришёл (наши часы)
var net_menu := false            # сетевая гонка: открыт экран выхода (гонка не стоит)
var net_fix := {"hard": 0, "soft": 0.0}   # клиент: сколько раз хост поправил своего гонщика (для проверки)
var local_hist: Array = []       # клиент: где был свой гонщик [наше время, положение] — для сверки со снимками хоста
const PHYSICAL := ["drift_start", "drift_lvl", "drift_boost", "drift_cut", "jump", "jump_lift", "double_jump", "ramp", "land", "wall", "trick", "draft"]
var crowd: RaceCrowd             # зрители у трассы (только вид)
var missiles: Array = []         # [{s, lat, y, owner, target, life, node}] — ЖЕЛЕЗЯКИ в полёте
var weather: RaceWeather       # погода и случайные ситуации (race_weather.gd)
var track_events: RaceEvents     # динамические события трассы (race_events.gd, DYNAMIC EVENTS V1)
var cam_snap := false
var style_music: RaceStyleMusic  # адаптивная музыка по рангу стиля своего гонщика (интерфейс; race_style_music.gd)
var finale := false             # игрок финишировал: финиш под «Династию», управление закрыто (race_results.gd)
var records_done := false
var top_kmh := 0.0              # статистика игрока для экрана результатов — только настоящие замеры
var overtakes := 0              # сколько раз место игрока стало лучше по ходу гонки
var rings_got := 0
var _rank_seen := 0

func setup(m, c: Dictionary) -> void:
	main = m
	cfg = c
	laps = int(cfg.get("laps", 3))
	rng.seed = int(cfg.get("seed", Time.get_ticks_usec()))
	online = String(cfg.get("mode", "single")) == "online"
	authority = not online or bool(cfg.get("host", true))
	sound_on = main == null or main.testing() == "" or main.audiolog
	track = RaceTrack.new()
	add_child(track)
	track.build(String(cfg.get("track", "tomsk_dust")))
	obstacles = track.obstacle_pts
	fx = preload("res://scripts/fx.gd").new()
	add_child(fx)
	_spawn_riders()
	_spawn_boxes()
	if DisplayServer.get_name() != "headless":
		crowd = RaceCrowd.new()
		add_child(crowd)
		crowd.setup(self)
	weather = RaceWeather.new()
	add_child(weather)
	# в заезде на время случайных ситуаций нет никогда — рекорд должен быть честным, что бы ни пришло в cfg
	weather.setup(self, String(cfg.get("weather", "clear")), bool(cfg.get("happenings", true)) and String(cfg.get("mode", "single")) != "time", rng.randi())
	track_events = RaceEvents.new()
	add_child(track_events)
	track_events.setup(self, bool(cfg.get("happenings", true)) and String(cfg.get("mode", "single")) != "time", hash("events:%d" % rng.seed))   # своё зерно: общий rng гонки не сдвигается
	if track.data.has("slicks"):
		_place_course_slicks.call_deferred()
	cam = ChaseCamera.new()
	cam.far = 600.0
	add_child(cam)
	cam.current = true
	if track.id == "irkutsky_trakt" and DisplayServer.get_name() != "headless":
		var guide := preload("res://scripts/race_recovery_guide.gd").new()
		add_child(guide)
		guide.setup(self)
	# ворота контрольных точек — только вид (race_gates.gd), логика проезда остаётся в _pass_gate
	var gates_vis = preload("res://scripts/race_gates.gd").new()
	add_child(gates_vis)
	gates_vis.setup(self)
	hud = RaceHud.new()
	hud.race = self
	add_child(hud)
	if online and main != null and main.race_net != null:
		net = main.race_net
		_set_state("wait")                       # сетевая гонка: ждём, пока трасса загрузится у всех
		hud.flash_text("ЖДЁМ ОСТАЛЬНЫХ…")
		net.race_ready(self)
	else:
		_set_state("intro")
	lock_mouse()

## участники: игрок (или игроки по сети) и боты; в заезде на время — один игрок
func _spawn_riders() -> void:
	var list: Array = cfg.get("riders", [])
	if list.is_empty():
		list.append({"id": String(cfg.get("rider", "pahan")), "kind": "local", "name": String(cfg.get("name", "ПАХАН")), "peer": 1})
		if String(cfg.get("mode", "single")) == "single":
			for k in RaceData.RIVALS.size():
				list.append({"id": RaceData.RIVALS[k], "kind": "bot", "peer": 1})
	# характеры ботов (RaceBotProfiles): по зерну гонки, своё зерно — общий rng гонки не сдвигается;
	# участник может принести свой характер ("bot_profile") — для будущей системы персонажей
	var n_bots := 0
	for d0 in list:
		if String((d0 as Dictionary).get("kind", "")) == "bot":
			n_bots += 1
	var profiles := RaceBotProfiles.assign(n_bots, hash("bots:%d" % rng.seed))
	var bot_k := 0
	for k in list.size():
		var d: Dictionary = list[k]
		var r := RaceRider.new()
		add_child(r)
		r.setup(self, String(d["id"]), k, String(d["kind"]), k < 3 or String(d["kind"]) == "local")
		if d.has("name"):
			r.title = String(d["name"])
		r.peer = int(d.get("peer", 1))
		r.place(track.grid(k))
		r.proj = track.project(r.global_position, {})
		r.s = float(r.proj["s"])
		r.prev_s = r.s
		r.next_gate = 0
		if r.kind == "bot":
			var ai := RaceAI.new()
			ai.setup(r, self, String(cfg.get("level", "normal")), rng.randi(), String(d.get("bot_profile", profiles[bot_k])))
			bot_k += 1
			r.ai = ai
		if r.kind == "local":
			local = r
			style_music = RaceStyleMusic.new().setup(r.rider_id, r.style)
		if online and not authority and r.kind == "remote":
			r.puppet = true                      # клиент: чужие гонщики — по снимкам хоста
		riders.append(r)

func _spawn_boxes() -> void:
	if String(cfg.get("mode", "single")) == "time":
		return                                   # заезд на время — чистая езда, без предметов
	for p in track.boxes:
		var n := Node3D.new()
		n.position = p
		add_child(n)
		if RaceProps.spawn("item_box", n, Vector3(0, -0.5, 0), 0.0, 0.95, false) != null:
			boxes.append({"pos": p, "node": n, "t": 0.0})
			continue
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.9, 0.9, 0.9)
		mi.mesh = bm
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.95, 0.95, 0.97, 0.85)
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.emission_enabled = true
		mat.emission = Color(0.9, 0.15, 0.15)
		mat.emission_energy_multiplier = 0.6
		mi.material_override = mat
		n.add_child(mi)
		var q := Label3D.new()
		q.text = "?"
		q.font_size = 96
		q.pixel_size = 0.008
		q.modulate = Color(0.85, 0.08, 0.1)
		q.outline_size = 10
		q.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		q.no_depth_test = false
		n.add_child(q)
		boxes.append({"pos": p, "node": n, "t": 0.0})

func _set_state(s: String) -> void:
	state = s
	st = 0.0
	state_changed.emit(s)

# ---------------- шаг ----------------
func _physics_process(dt: float) -> void:
	if paused:
		return
	st += dt
	if not authority:
		_client_tick(dt)
		return
	match state:
		"wait":
			pass
		"intro":
			if st >= 2.4:
				_set_state("countdown")
				hud.countdown(3)
				if hud.tips != null:
					hud.tips.hold_fn = func(): return not (state in ["countdown", "race"]) or get_tree().paused
					hud.tips.tip("start")
				_beep(0.9)
		"countdown":
			var left := 3 - int(st)
			if left != hud.count_shown and left >= 1:
				hud.countdown(left)
				_beep(0.9)
			if st >= 3.0:
				go = true
				t = 0.0
				for r in riders:
					r.lap_t0 = 0.0
				_set_state("race")
				hud.countdown(0)
				_beep(1.5)
				if main != null:
					main.sfx("sfx_rage", -6.0, 1.3)
		"race", "done":
			t += dt
	for r in riders:
		if r.disconnected:
			continue                             # вышедший по сети стоит, где был (невидим и без столкновений)
		var inp: RaceInput = _input_of(r, dt)
		r.simulate(inp, dt, go and not (r.finished and r != local and r.kind != "bot"))
		if go and inp.item:
			use_item(r)
	_bumps()
	_drafts(dt)
	for r in riders:
		_progress(r, dt)
	_boxes_tick(dt)
	_hazards_tick(dt)
	_missiles_tick(dt)
	_rings_tick()
	_tethers_tick(dt)
	_pads_tick()
	weather.tick(dt)
	track_events.tick(dt)
	for r: RaceRider in riders:
		r.settle_air_landing()
	_rank()
	_catchup(dt)
	if state == "done":
		var all_done := riders.all(func(r): return r.finished or r.disconnected)
		if all_done or st > 25.0:
			_results()
	if net != null:
		net.host_tick(dt)

func _input_of(r: RaceRider, dt: float) -> RaceInput:
	if r.has_meta("auto"):
		return r.get_meta("auto")                # проверка задаёт ввод сама
	if r.kind == "local":
		if r.finished:
			return RaceInput.new()             # финишировал — управление и предметы закрыты, пылесос катится сам и встаёт
		if r.ai != null:
			return r.ai.think(dt)                # бот за игрока (проверки)
		look_back = Input.is_action_pressed("race_look_back")
		var jump := jump_presses > 0
		if jump:
			jump_presses -= 1
		var trick := trick_press
		trick_press = 0
		return RaceInput.from_actions(float(RaceSave.v("steer")), jump, Input.is_action_just_pressed("race_item"), trick)
	if r.kind == "bot" and r.ai != null:
		return r.ai.think(dt)
	if r.kind == "remote":
		var inp: RaceInput = r.net_input
		inp.jump = r.net_jump_pending > 0
		if inp.jump:
			r.net_jump_pending -= 1
		inp.trick = r.net_trick_pending
		r.net_trick_pending = 0
		r.net_input = _sticky(inp)
		return inp
	return RaceInput.new()

## одноразовые нажатия (прыжок, предмет) из сетевого ввода срабатывают один раз
func _sticky(inp: RaceInput) -> RaceInput:
	var c := RaceInput.new()
	c.throttle = inp.throttle
	c.brake = inp.brake
	c.steer = inp.steer
	c.drift = inp.drift
	c.boost = inp.boost
	c.look_back = inp.look_back
	c.jump_held = inp.jump_held
	return c

## Контакт пары равных масс: общая скорость сохраняется, относительная гасится.
func _bumps() -> void:
	var R: float = float(RaceData.PHYS["bump"])
	for a in riders.size():
		for b in range(a + 1, riders.size()):
			var ra: RaceRider = riders[a]
			var rb: RaceRider = riders[b]
			if ra.disconnected or rb.disconnected:
				continue
			var d := rb.global_position - ra.global_position
			d.y *= 2.0
			var ln := d.length()
			var pair := Vector2i(a, b)
			if ln >= R:
				if ln > R + 0.04:
					touching_riders.erase(pair)
				continue
			var n := Vector3(d.x, 0, d.z).normalized()
			var va := Vector3(ra.velocity.x, 0, ra.velocity.z)
			var vb := Vector3(rb.velocity.x, 0, rb.velocity.z)
			var relative := (va - vb) * 0.5
			if n.is_zero_approx():
				n = ra.fwd().cross(Vector3.UP) if relative.is_zero_approx() else relative.normalized()
			var closing := relative.dot(n)
			var separation := 0.5 * minf(float(RaceData.PHYS.bump_separation_max), (R - ln) * float(RaceData.PHYS.bump_separation_rate))
			if closing <= -separation:
				continue
			var impact := maxf(0.0, closing)
			var alignment := impact / maxf(0.001, relative.length())
			var rebound := maxf(separation, RaceRider.rebound_speed(impact, alignment, true))
			# массы: тяжёлый получает меньшую долю импульса (при равных массах — пополам, как было)
			var wa := 2.0 * rb.mass_k / (ra.mass_k + rb.mass_k)
			var wb := 2.0 * ra.mass_k / (ra.mass_k + rb.mass_k)
			var friction := float(RaceData.PHYS.wall_friction) * alignment * clampf(closing / float(RaceData.PHYS.wall_full_impact_speed), 0.0, 1.0)
			var impulse := n * (closing + rebound) + relative.slide(n) * friction
			var point := (ra.global_position + rb.global_position) * 0.5
			ra.rider_contact(-n, va, va - impulse * wa, rebound * wa, impact * wa, point)
			rb.rider_contact(n, vb, vb + impulse * wb, rebound * wb, impact * wb, point)
			if not touching_riders.has(pair):
				touching_riders[pair] = true
				ra.ev("bump", rb.slot)
				rb.ev("bump", ra.slot)

## кольца для трюков: пролетел сквозь в воздухе — заряд турбо, комбо и короткое ускорение (раз за прыжок на кольцо)
var ring_cd := {}
func _rings_tick() -> void:
	if track.rings.is_empty() or not go:
		return
	var P := RaceData.PHYS
	for k in track.rings.size():
		var rg: Dictionary = track.rings[k]
		for r in riders:
			if r.disconnected or r.air_t < 0.05:
				continue
			var d: Vector3 = r.global_position + Vector3(0, 0.6, 0) - (rg["pos"] as Vector3)
			var along := d.dot(rg["tan"] as Vector3)
			var key := "%d_%d" % [k, r.slot]
			if absf(along) < 0.9 and (d - (rg["tan"] as Vector3) * along).length() < float(P["ring_r"]) * float(P["ring_vis"]) - 0.15 and t - float(ring_cd.get(key, -9.0)) > 2.0 and not r.air_rings.has(k):
				ring_cd[key] = t
				r.air_rings[k] = true
				r.gain_turbo(float(P["ring_turbo"]))
				r.boost_t = maxf(r.boost_t, float(P["ring_boost"]))
				r.ev("ring", k)

## воздушный мешок: держишься точно за соперником — через draft_time секунд тянет вперёд и копит турбо
func _drafts(dt: float) -> void:
	var P := RaceData.PHYS
	var rng_m: float = float(P["draft_range"])
	for r in riders:
		if r.disconnected or r.finished or not go:
			r.draft = 0.0
			r.draft_t = 0.0
			continue
		var found := false
		if r.speed > 12.0 and r.air_t < 0.1:
			var f: Vector3 = r.fwd()
			for o in riders:
				if o == r or o.disconnected or o.speed < 8.0:
					continue
				var d: Vector3 = o.global_position - r.global_position
				d.y = 0.0
				var ln := d.length()
				if ln > 2.5 and ln < rng_m and f.dot(d / ln) > float(P["draft_cone"]) and f.dot(o.fwd()) > 0.7:
					found = true
					break
		if found:
			r.draft_t += dt
			if r.draft_t >= float(P["draft_time"]):
				if r.draft <= 0.0:
					r.ev("draft", 1)
				r.draft = move_toward(r.draft, 1.0, dt * 2.5)
		else:
			r.draft_t = maxf(0.0, r.draft_t - dt * 2.0)
			r.draft = move_toward(r.draft, 0.0, dt * 1.6)

# ---------------- круги и контрольные точки ----------------
func _wrap(x: float) -> float:
	return fposmod(x + track.L * 0.5, track.L) - track.L * 0.5

func _progress(r: RaceRider, dt: float) -> void:
	if r.disconnected:
		return
	r.proj = track.project(r.global_position, r.proj)
	r.prev_s = r.s
	r.s = float(r.proj["s"])
	r.lat = float(r.proj["lat"])
	r.half = float(r.proj["half"])
	r.on_short = bool(r.proj["short"])
	# контрольная точка: пересёк её линию вперёд, по дороге, и именно ту, что ждали
	var g: Dictionary = track.gates[r.next_gate]
	var d0 := _wrap(r.prev_s - float(g["s"]))
	var d1 := _wrap(r.s - float(g["s"]))
	if d0 < 0.0 and d1 >= 0.0 and d1 - d0 < 30.0 and absf(r.lat) < r.half + RaceTrack.SHOULDER + 2.0 and not r.finished:
		_pass_gate(r)
	# сколько пройдено — для мест (дальше пропущенной контрольной точки путь не засчитывается)
	var rel := track.from_start(r.s)
	if not r.get_meta("armed", false):
		rel = rel - track.L if rel > track.L * 0.5 else rel        # ещё до стартовой черты
	elif r.next_gate == 0:
		if rel < track.L * 0.5:
			rel = track.L                                           # все точки пройдены, финиш вот-вот
	else:
		rel = minf(rel, track.from_start(float(track.gates[r.next_gate]["s"])) + 1.0)
	r.dist = r.lap * track.L + rel
	_update_wrong_way(r,dt)
	# упал в канаву, с крыши или застрял: высота считается от дороги под гонщиком (на крышах дорога высоко)
	var ry: float = track.road_y(r.proj)
	if r.has_meta("fell") and r.is_on_floor() and r.global_position.y >= ry:
		r.remove_meta("fell")
	if r.global_position.y < ry - 0.6 and not r.has_meta("fell") and (ry < 0.5 or track.in_gap(int(r.proj["i"])) or r.global_position.y < ry - 2.0):
		r.set_meta("fell", true)
		r.ev("fall", 0)
	if r.global_position.y < ry + RaceTrack.KILL_Y:
		r.remove_meta("fell")
		respawn(r)
	elif go and r.pushing_drive and r.is_on_floor() and r.get_real_velocity().length_squared() < 1.0 and r.spin_t <= 0.0 and not r.finished and not r.has_meta("on_roof"):
		r.stuck_t += dt
		if r.stuck_t > float(RaceData.PHYS["stuck"]):
			respawn(r)
	else:
		r.stuck_t = 0.0

func _update_wrong_way(r: RaceRider, dt: float) -> void:
	var against := false
	if track.id == "irkutsky_trakt":
		var motion := r.get_real_velocity()
		motion.y = 0.0
		var path: Vector3 = r.proj["tan"]
		path.y = 0.0
		against = motion.length_squared()>9.0 and motion.normalized().dot(path.normalized()) < -0.47
	else:
		against = absf(r.speed)>3.0 and r.vdir.dot(r.proj["tan"])*signf(r.speed) < -0.45
	if against and track_events != null and track_events.excuse_wrong_way(r):
		against = false                          # развернулся перед закрытым шлагбаумом на срезке — это не «не туда»
	var recover := 3.0 if track.id == "irkutsky_trakt" else 2.0
	r.wrong_t = r.wrong_t+dt if against else maxf(0.0,r.wrong_t-dt*recover)

func _pass_gate(r: RaceRider) -> void:
	var k := r.next_gate
	if k == 0:
		if not r.get_meta("armed", false):
			r.set_meta("armed", true)           # старт: первое пересечение финишной черты — круг 1 начался
			r.lap_t0 = t
		else:
			r.lap += 1
			var lt := t - r.lap_t0
			r.lap_times.append(lt)
			r.lap_t0 = t
			if r.best_lap <= 0.0 or lt < r.best_lap:
				r.best_lap = lt
			r.ev("lap", r.lap)
			if r.lap >= laps:
				_finish(r)
	r.last_gate = k
	r.next_gate = (k + 1) % track.gates.size()
	r.ev("gate", k)

func _finish(r: RaceRider) -> void:
	r.finished = true
	r.finish_t = t
	order.append(r)
	r.ev("finish", order.size())
	if r == local or (local == null and order.size() == 1):
		if state == "race":
			_set_state("done")

## упавшего или застрявшего — на последнюю пройденную контрольную точку
func respawn(r: RaceRider) -> void:
	var k := r.last_gate if r.get_meta("armed", false) else 0
	var xf := track.respawn(k)
	if not r.get_meta("armed", false):
		xf = track.grid(r.slot)
	r.place(xf)
	r.proj = track.project(r.global_position, {})
	r.s = float(r.proj["s"])
	r.prev_s = r.s
	r.stuck_t = 0.0
	r.wrong_t = 0.0
	if r == local:
		cam_snap = true                          # камера сразу за спину, а не выплывает из-под земли
	r.ev("respawn", k)

# ---------------- места, догоняющий механизм ----------------
func _rank() -> void:
	var list := riders.duplicate()
	list.sort_custom(func(a, b):
		if a.disconnected != b.disconnected:
			return b.disconnected
		if a.finished != b.finished:
			return a.finished
		if a.finished and b.finished:
			return a.finish_t < b.finish_t
		return a.dist > b.dist)
	for k in list.size():
		(list[k] as RaceRider).rank = k + 1

## Догоняющего механизма у ботов больше нет (ADVANCED BOT PERSONALITIES V1): прежде он тайно менял их предел
## скорости (±4 %, +3,5 % на последнем круге у «СРЕЗАЛЫ») по отрыву от игрока — скрытое преимущество и
## принудительное выравнивание мест. Теперь предел у всех один (pace = 1); темп бота задают уровень и характер
## (race_ai.gd) — только через его же газ и тормоз.
func _catchup(_dt: float) -> void:
	for r in riders:
		if r.kind == "bot":
			r.pace = 1.0

# ---------------- предметы ----------------
func _boxes_tick(dt: float) -> void:
	for b in boxes:
		var n: Node3D = b["node"]
		if float(b["t"]) > 0.0:
			b["t"] = float(b["t"]) - dt
			if float(b["t"]) <= 0.0:
				n.visible = true
				if net != null:
					net.send_box(boxes.find(b), true)
				n.scale = Vector3.ONE * 0.2
				n.create_tween().tween_property(n, "scale", Vector3.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			continue
		n.rotation.y += dt * 1.6
		n.position.y = (b["pos"] as Vector3).y + sin(t * 3.0 + n.position.x) * 0.12
		for r in riders:
			if r.disconnected:
				continue
			if r.global_position.distance_to(b["pos"] as Vector3) < 1.7:
				b["t"] = RaceData.BOX_RESPAWN
				n.visible = false
				if net != null:
					net.send_box(boxes.find(b), false)
				if r.item == "" and not r.finished:
					r.item = weather.box_item(roll_item(r))
					r.ev("item_get", r.item)
				else:
					r.ev("box_break", 0)
				break

## предмет из коробки: решает только власть (хост), по месту гонщика
func roll_item(r: RaceRider) -> String:
	var n := riders.size()
	var bucket := 1
	if r.rank <= 2 or n <= 2:
		bucket = 0
	elif r.rank >= n - 1:
		bucket = 2
	if n == 1:
		bucket = 1
	var odds: Dictionary = RaceData.ITEM_ODDS[bucket]
	var sum := 0
	for k in odds:
		sum += int(odds[k])
	var x := rng.randi_range(1, sum)
	for k in RaceData.ITEM_IDS:
		x -= int(odds[k])
		if x <= 0:
			return k
	return "turbo_balloon"

## ближайший соперник впереди в конусе
func find_target(r: RaceRider, rng_m: float, cone: float) -> RaceRider:
	var best: RaceRider = null
	var bd := rng_m
	for o in riders:
		if o == r or o.finished or o.disconnected:
			continue
		var d: Vector3 = o.global_position - r.global_position
		var ln := d.length()
		if ln < bd and ln > 0.5 and r.fwd().dot(d / ln) > cone:
			bd = ln
			best = o
	return best

func rider_behind(r: RaceRider, rng_m: float) -> RaceRider:
	for o in riders:
		if o == r or o.finished or o.disconnected:
			continue
		var d: Vector3 = o.global_position - r.global_position
		if d.length() < rng_m and r.fwd().dot(d.normalized()) < -0.4:
			return o
	return null

func use_item(r: RaceRider) -> void:
	if r.item == "" or r.item_cd > 0.0 or not go or r.finished or r.spin_t > 0.0:
		return
	var id := r.item
	var I: Dictionary = RaceData.ITEMS[id]
	r.item = ""
	r.item_cd = RaceData.ITEM_CD
	r.ev("item_use", id)
	match id:
		"turbo_balloon":
			r.item_boost_t = float(I["t"])
		"filter":
			r.shield_t = float(I["t"])
		"overclock":
			r.overclock_t = float(I["t"])
		"missile":
			_missile(r)
		"dust_bomb", "soap":
			var p: Vector3 = r.global_position - r.fwd() * float(I["back"])
			p.y = r.global_position.y
			_hazard(id, p, float(I["r"]), float(I["life"]), r)
		"super_suck":
			var tg := find_target(r, float(I["range"]), float(I["cone"]))
			if tg != null:
				tethers.append({"from": r, "to": tg, "t": float(I["t"])})
				if tg.hit_by(id):
					tg.add_slow("suck", float(I["slow"]), float(I["t"]))
					tg.ev("hit", id)
			else:
				r.ev("miss", id)
		"air_blast":
			var tg2 := find_target(r, float(I["range"]), float(I["cone"]))
			if tg2 != null and tg2.hit_by(id):
				var side: Vector3 = (tg2.global_position - r.global_position)
				var right := r.fwd().cross(Vector3.UP)
				var sgn := signf(side.dot(right)) if absf(side.dot(right)) > 0.2 else (1.0 if rng.randf() < 0.5 else -1.0)
				tg2.side_v += right * sgn * float(I["push"])
				tg2.add_slow("blast", float(I["slow"]), float(I["t"]))
				tg2.ev("hit", id)
			elif tg2 == null:
				r.ev("miss", id)

## ЖЕЛЕЗЯКА: летит по трассе вперёд от хозяина; видит соперника впереди — наводится на его полосу
func _missile(own: RaceRider) -> void:
	var I: Dictionary = RaceData.ITEMS["missile"]
	var n := RaceItems.model("missile", 1.3)
	add_child(n)
	n.global_position = own.global_position + Vector3(0, 0.9, 0) + own.fwd() * 1.4
	var m := {"s": own.s + 1.5, "lat": own.lat, "y": own.global_position.y + 0.9, "owner": own, "life": float(I["life"]), "node": n, "target": null, "gone": 0.0}
	m["target"] = _missile_target(m)
	missiles.append(m)

func _missile_target(m: Dictionary) -> RaceRider:
	var best: RaceRider = null
	var bd: float = float(RaceData.ITEMS["missile"]["seek"])
	for o in riders:
		if o == m["owner"] or o.finished or o.disconnected:
			continue
		var ahead := fposmod(o.s - float(m["s"]), track.L)
		if ahead < bd:
			bd = ahead
			best = o
	return best

func _missiles_tick(dt: float) -> void:
	var I: Dictionary = RaceData.ITEMS["missile"]
	for m in missiles.duplicate():
		m["life"] = float(m["life"]) - dt
		m["gone"] = float(m["gone"]) + dt
		var tg: RaceRider = m["target"]
		if tg == null or not is_instance_valid(tg) or tg.finished:
			m["target"] = _missile_target(m)
			tg = m["target"]
		m["s"] = float(m["s"]) + float(I["speed"]) * dt
		if tg != null:
			m["lat"] = move_toward(float(m["lat"]), tg.lat, dt * 14.0)
		var i := track.at_s(float(m["s"]))
		var right: Vector3 = track.T[i].cross(Vector3.UP)
		var p: Vector3 = track.P[i] + right * float(m["lat"])
		p.y = track.P[i].y + 0.9                      # над дорогой — и на подъёме, и на крыше
		var n: Node3D = m["node"]
		if is_instance_valid(n):
			n.global_position = p
			n.rotation = Vector3(0, atan2(track.T[i].x, track.T[i].z), float(m["gone"]) * 9.0)
			if fmod(float(m["gone"]), 0.06) < dt:
				fx.dust(p - track.T[i] * 0.6, 2, Color(0.35, 0.33, 0.32, 0.8), 0.7, 0.2)
		var hit: RaceRider = null
		for o in riders:
			if o == m["owner"] or o.disconnected or o.finished:
				continue
			var d: Vector3 = o.global_position - p
			d.y *= 0.5
			if d.length() < float(I["r"]):
				hit = o
				break
		if hit != null:
			if hit.spin_out(float(I["spin"]), "missile"):
				hit.speed *= 0.55
				hit.ev("hit", "missile")
			fx.sparks(p, Vector3.UP, 16, Color(1.0, 0.6, 0.25), 1.0, 70.0)
			fx.flash(p, 1.6, Color(1.0, 0.7, 0.3), "star_08", 0.15)
			_sfx("sfx_boom", -4.0, 1.2, hit)
		if hit != null or float(m["life"]) <= 0.0:
			missiles.erase(m)
			if is_instance_valid(n):
				if hit == null:
					fx.poof(p, 0.8, Color(0.5, 0.45, 0.4))
				n.queue_free()

func _place_course_slicks() -> void:
	for row in track.data["slicks"]:
		var i := track.nearest_main(Vector3(row[0],0,row[1]))
		var p := track.P[i]+track.T[i].cross(Vector3.UP)*float(row[2])
		_hazard("soap",p,float(row[3]),INF,null,true)

func _hazard(kind: String, p: Vector3, rad: float, life: float, own: RaceRider, course_slick := false) -> void:
	var surface_normal := Vector3.UP
	if kind == "soap":
		var cast := PhysicsRayQueryParameters3D.create(p+Vector3.UP*0.52,p-Vector3.UP*18.0,1)
		var floor_hit := get_world_3d().direct_space_state.intersect_ray(cast)
		if not floor_hit.is_empty() and (floor_hit["normal"] as Vector3).y>0.60:
			p = floor_hit["position"]
			surface_normal = floor_hit["normal"]
	var n := Node3D.new()
	n.position = p
	add_child(n)
	if kind == "soap":
		n.basis = Basis(Quaternion(Vector3.UP,surface_normal))
		var pd := RaceItems.puddle(rad)
		n.add_child(pd)
		if not course_slick:
			pd.scale = Vector3(0.1,1,0.1)
			pd.create_tween().set_process_mode(Tween.TWEEN_PROCESS_PHYSICS).tween_property(
				pd,"scale",Vector3.ONE,0.30).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	elif kind == "dust_bomb":
		# мешок падает на дорогу и лопается: дальше — облако (частицы в _hazards_tick)
		var bag := RaceItems.model("dust_bomb", 1.5)
		bag.position = Vector3(0, 0.9, 0)
		n.add_child(bag)
		var tw := bag.create_tween()
		tw.tween_property(bag, "position:y", 0.45, 0.16).set_ease(Tween.EASE_IN)
		tw.tween_property(bag, "scale", Vector3(2.4, 0.5, 2.4), 0.07)
		tw.tween_callback(bag.queue_free)
	hazard_id += 1
	hazards.append({"kind":kind,"pos":p,"r":rad,"life":life,"owner":own,"hits":0,
		"hit":{},"node":n,"age":0.0,"id":hazard_id,"course":course_slick,"normal":surface_normal})
	if net != null and authority and not course_slick:
		net.send_hazard(hazard_id, kind, p, rad)

func _hazards_tick(dt: float) -> void:
	for h in hazards.duplicate():
		h["life"] = float(h["life"]) - dt
		h["age"] = float(h["age"]) + dt
		if h["kind"] == "dust" or h["kind"] == "dust_bomb":
			if fmod(float(h["age"]), 0.25) < dt:
				fx.dust(h["pos"] as Vector3 + Vector3(randf_range(-1.5, 1.5), 0.5, randf_range(-1.5, 1.5)), 4, Color(0.62, 0.57, 0.5, 0.8), 1.4, 0.3)
		if h["kind"] == "soap":
			_soap_tick(h)
			if not h["course"] and (float(h["life"])<=0.0 or int(h["hits"])>=int(RaceData.ITEMS["soap"]["hits"])):
				_remove_hazard(h)
			continue
		for r in riders:
			if r.disconnected or (h["hit"] as Dictionary).has(r.slot):
				continue
			if r == h["owner"] and float(h["age"]) < 1.2:
				continue
			var d: Vector3 = r.global_position - (h["pos"] as Vector3)
			d.y = 0.0
			if d.length() < float(h["r"]) + 0.4:
				(h["hit"] as Dictionary)[r.slot] = true
				var id: String = h["kind"]
				if r.hit_by(id):
					r.add_slow("dust", float(RaceData.ITEMS["dust_bomb"]["slow"]), float(RaceData.ITEMS["dust_bomb"]["t"]))
					r.ev("hit", id)
		if float(h["life"]) <= 0.0:
			_remove_hazard(h)

func _soap_tick(h: Dictionary) -> void:
	var node: Node3D = h["node"]
	var visual := node.get_child(0) as Node3D
	var radius := float(h["r"])*visual.scale.x
	var normal: Vector3 = h["normal"]
	var center: Vector3 = h["pos"]
	var hit: Dictionary = h["hit"]
	var body_radius := float(RaceData.PHYS["radius"])
	for r: RaceRider in riders:
		if r.disconnected or r.finished or (r==h["owner"] and float(h["age"])<1.2):
			continue
		# Contact point of the rider's spherical collider against the road plane.
		var foot := r.global_position + (Vector3.UP-normal)*body_radius
		var distance := foot-center
		var clearance := distance.dot(normal)
		var planar := (distance-normal*clearance).length_squared()
		if hit.has(r.slot):
			if h["course"] and planar>pow(radius+0.28,2.0):
				hit.erase(r.slot)
			continue
		if clearance>=-0.09 and clearance<=0.10 and planar<=radius*radius and r.is_on_floor():
			hit[r.slot] = true
			if r.spin_out(float(RaceData.ITEMS["soap"]["spin"]),"soap"):
				h["hits"] = int(h["hits"])+1

func _remove_hazard(h: Dictionary) -> void:
	hazards.erase(h)
	if is_instance_valid(h["node"]):
		(h["node"] as Node).queue_free()
	if net!=null and authority:
		net.send_hazard_end(int(h["id"]))

func _tethers_tick(dt: float) -> void:
	for r in riders:
		r.pull_v = Vector3.ZERO
	for th in tethers.duplicate():
		th["t"] = float(th["t"]) - dt
		var a: RaceRider = th["from"]
		var b: RaceRider = th["to"]
		if float(th["t"]) <= 0.0 or not is_instance_valid(a) or not is_instance_valid(b):
			tethers.erase(th)
			continue
		var d := b.global_position - a.global_position
		d.y = 0.0
		a.pull_v = d.normalized() * float(RaceData.ITEMS["super_suck"]["pull"])

func _pads_tick() -> void:
	for r in riders:
		_check_pad(r)

func _check_pad(r: RaceRider) -> void:
	if r.boost_t >= 0.5:
		return
	for p in track.pads:
		if r.global_position.distance_to(p["pos"] as Vector3) < 2.4:
			r.boost_t = 0.8
			r.pad_boost_t = r.boost_t
			r.pad_boost_dir = p["tan"]
			r.ev("pad", 0)
			return

# ---------------- финиш игрока ----------------
## Игрок пересёк финиш последнего круга: место и время уже записаны в _finish (finish_t, order), здесь — только
## конец гонки для него: управление закрыто (_input_of), пауза закрыта, моторы и музыка гонки стихают, HUD уходит,
## звучит «Династия» и на дропе врывается экран результатов. Остальные едут дальше (в сети — тоже), один раз.
func finale_start() -> void:
	if finale:
		return
	finale = true
	look_back = false
	_save_records()
	for r in riders:
		if r.engine != null:
			r.engine.stream_paused = true
	hud.finale_start()

## рекорды трассы — сразу на финише игрока (одиночная гонка и заезд на время; проверки рекордов не пишут)
func _save_records() -> void:
	if records_done or local == null or not local.finished:
		return
	records_done = true
	new_record = ""
	if main != null and main.racecheck != "":
		return
	var mode := String(cfg.get("mode", "single"))
	var tid := String(cfg.get("track", "tomsk_dust"))
	if mode == "online":
		return
	if RaceSave.record(tid, mode, local.finish_t):
		new_record = "time"
	if local.best_lap > 0.0 and RaceSave.record(tid, "lap", local.best_lap):
		new_record = "lap" if new_record == "" else new_record + "+lap"

## статистика игрока: наибольшая скорость и обгоны. Обгон — место стало лучше и держится 0,6 с (два гонщика
## бок о бок меняются местами каждый кадр — это не обгоны)
var _rank_try := 0
var _rank_try_t := 0.0
func _stats_tick() -> void:
	if local == null or not go or local.finished or state != "race" and state != "done":
		return
	top_kmh = maxf(top_kmh, local.get_real_velocity().length() * 3.6)
	var rk: int = local.rank
	if _rank_seen == 0:
		_rank_seen = rk
		return
	if rk == _rank_seen:
		_rank_try = 0
		return
	if rk != _rank_try:
		_rank_try = rk
		_rank_try_t = t
	elif t - _rank_try_t >= 0.6:
		if rk < _rank_seen:
			overtakes += _rank_seen - rk
		_rank_seen = rk
		_rank_try = 0

# ---------------- результаты ----------------
func _results() -> void:
	if state == "results":
		return
	results = []
	var fin := order.duplicate()
	var rest := riders.filter(func(r): return not r.finished)
	rest.sort_custom(func(a, b): return a.dist > b.dist)
	for r in fin:
		results.append({"rider": r, "title": r.title, "time": r.finish_t, "best": r.best_lap, "est": false, "dc": r.disconnected})
	for r in rest:
		# не доехал: время по средней скорости до конца — помечено «~»
		var left: float = laps * track.L - r.dist
		var avg: float = maxf(4.0, r.dist / maxf(1.0, t))
		results.append({"rider": r, "title": r.title, "time": t + left / avg, "best": r.best_lap, "est": true, "dc": r.disconnected})
	_save_records()
	_set_state("results")
	hud.show_results()
	if net != null and authority:
		var rows: Array = []
		for row in results:
			rows.append([(row["rider"] as RaceRider).slot, float(row["time"]), float(row["best"]), bool(row["est"]), bool(row["dc"])])
		net.send_results(rows)

func standings() -> Array:
	var list := riders.duplicate()
	list.sort_custom(func(a, b): return a.rank < b.rank)
	return list

# ---------------- события участников: эффекты, звук, HUD ----------------
func on_rider_event(r: RaceRider, k: String, v) -> void:
	if authority and r.air_t > 0.0:
		if k == "roof_leave":
			r.register_air_source("roof")
		elif k in ["ring", "bus_clear", "cyl_clear", "trash_clear"]:
			r.course_action(k, 150 if k == "ring" else 45, true)
	if net != null and authority:
		net.send_event(r.slot, k, v)
	elif net != null and not authority and not (k in PHYSICAL):
		return                                   # клиент: решающие события приходят только от хоста (remote_event)
	_show_event(r, k, v)

func _show_event(r: RaceRider, k: String, v) -> void:
	if track.id == "irkutsky_trakt" and k in ["jump","jump_lift","double_jump","ramp","land"]:
		r.play_jump_pose(k)
	var p: Vector3 = r.global_position
	var me: bool = r == local
	if me and hud != null and hud.tips != null:
		var tid: String = {"drift_start": "drift", "drift_boost": "turbo", "item_get": "item", "ramp": "ramp", "ring": "ring", "draft": "draft", "combo": "combo", "fall": "fall", "respawn": "fall"}.get(k, "")
		if k == "wall" and float(v) > 0.6:
			tid = "wall"
		if tid != "":
			hud.tips.tip(tid)
	match k:
		"drift_lvl":
			fx.sparks(p - r.fwd() * 0.5 + Vector3(0, 0.15, 0), Vector3.UP, 6 + 4 * int(v), _drift_col(int(v)), 0.6, 60.0)
			if me:
				_sfx("sfx_charge", -10.0, 0.9 + 0.2 * int(v))
		"drift_boost":
			fx.dust(p - r.fwd() * 0.6 + Vector3(0, 0.1, 0), 6 + 3 * int(v), fx.DUST, 0.9)
			fx.flash(p - r.fwd() * 0.8 + Vector3(0, 0.4, 0), 0.6 + 0.2 * int(v), _drift_col(int(v)), "star_08", 0.12)
			if me:
				_sfx("sfx_swing_heavy", -6.0, 1.3)
				shake(0.12)
		"jump":
			if me:
				_sfx("sfx_roll", -8.0, 1.4)
		"jump_lift":
			if me:
				_sfx("sfx_race_jump_lift", -9.0)
		"ramp":
			if me:
				_sfx("sfx_swing", -5.0, 0.8)
		"land":
			fx.dust(p + Vector3(0, 0.1, 0), 8, fx.DUST, 1.0)
			if me:
				_sfx("sfx_thud", -6.0, 1.1)
				shake(clampf(float(v) * 0.5, 0.15, 0.45))
		"wall":
			fx.sparks(p + r.fwd() * 0.7 + Vector3(0, 0.5, 0), -r.fwd(), 10, Color(1.0, 0.8, 0.45), 0.8, 50.0)
			if me or r.global_position.distance_to(cam.global_position) < 12.0:
				_sfx("sfx_clang", -6.0 if me else -14.0, 0.9)
			if me:
				shake(clampf(float(v), 0.2, 0.6))
		"bump":
			if me:
				_sfx("sfx_thud", -8.0, 1.3)
				shake(0.2)
		"item_get":
			fx.ring(p + Vector3(0, 1.0, 0), 1.2, (RaceData.ITEMS[String(v)]["col"] as Color), 0.25)
			if me:
				_sfx("sfx_spawn", -6.0, 1.4)
				hud.item_got(String(v))
		"box_break":
			fx.ring(p + Vector3(0, 1.0, 0), 0.8, Color(1, 1, 1), 0.2)
		"item_use":
			_item_fx(r, String(v))
			hud.feed("%s: %s" % [r.title, String(RaceData.ITEMS[String(v)]["name"])], r == local)
		"hit":
			fx.hit(p + Vector3(0, 0.8, 0), -r.fwd(), 1, (RaceData.ITEMS[String(v)]["col"] as Color))
			if me:
				shake(0.35)
				_sfx("sfx_hit", -4.0, 1.0)
				if String(v) == "dust_bomb":
					dust_vis = 1.0
			hud.feed("%s попал под %s" % [r.title, String(RaceData.ITEMS[String(v)]["name"])], me)
		"spin":
			fx.poof(p + Vector3(0, 0.3, 0), 1.6, Color(0.85, 0.95, 1.0))
			if me:
				_sfx("sfx_scrape", -4.0, 1.2)
				shake(0.3)
			hud.feed("%s поскользнулся на мыле" % r.title, me)
		"blocked":
			fx.shield(p + Vector3(0, 0.9, 0), r.fwd(), Color(0.6, 1.0, 0.7), 1.5)
			hud.feed("%s: ФИЛЬТР спас" % r.title, me)
			if me:
				_sfx("sfx_parry", -6.0, 1.0)
		"fall":
			fx.dust(p + Vector3(0, 0.2, 0), 14, Color(0.6, 0.75, 0.85, 0.8), 1.4, 0.2)      # всплеск
			if me:
				_sfx("sfx_wave", -4.0, 0.7)
		"respawn":
			fx.poof(p + Vector3(0, 0.5, 0), 1.2, Color(1, 1, 1))
			if me:
				hud.flash_text("ВОЗВРАТ НА ТРАССУ")
		"lap":
			if me:
				var final := int(v) == laps - 1
				hud.flash_text("FINAL LAP" if final else "LAP %d / %d" % [int(v) + 1, laps])
				_sfx("sfx_wave", -6.0, 1.2)
				if final and laps > 1:
					hud.final_lap()
					_sfx("sfx_rage", -8.0, 1.6)                 # музыку на последнем круге ускоряет audio._race
		"ring":
			if me:
				rings_got += 1
			fx.ring(track.rings[int(v)]["pos"] as Vector3, 2.2, Color(1.0, 0.85, 0.3), 0.3)
			fx.sparks(p + Vector3(0, 0.6, 0), r.fwd(), 14, Color(1.0, 0.9, 0.5), 0.9, 70.0)
			if me:
				hud.trick_text("В КОЛЬЦО!")
				_sfx("sfx_parry", -6.0, 1.5)
				_sfx("sfx_charge", -8.0, 1.8)
		"trick":
			var mode := clampi(int(v), 1, 5)
			r.play_air_trick(mode)
			var accent := Color("#ffe575") if mode != 2 and mode != 3 else Color("#ff8164")
			fx.streaks(p + Vector3.UP * 0.85, -r.fwd(), 6, accent)
			if me:
				hud.trick_text(RaceData.AIR.titles[mode])
				_sfx("sfx_roll", -9.0, 1.15)
		"trick_land":
			r.trick_landed_visual(int(v))
			fx.sparks(p + Vector3.UP * 0.42, Vector3.UP, 5 + 2 * int(v), Color("#ffe575"), 1.15, 80.0)
			if me:
				hud.trick_text("PERFECT LANDING!")
				_sfx("sfx_charge", -9.0, 1.45)
		"trick_fail":
			r.trick_failed_visual()
			r.land_kick = 1.0
			if me:
				hud.trick_text("НЕ ДОКРУТИЛ", true)
				shake(0.18)
		"combo_finish":
			# длинное комбо закончилось чисто — турбо-импульс (у клиента ускорение показываем сразу, заряд — снимком)
			if not authority and me:
				var ci := clampi(int(v), 0, RaceStyleData.COMBO_BOOST.size() - 1)
				r.boost_t = maxf(r.boost_t, float(RaceStyleData.COMBO_BOOST[ci]))
			fx.flash(p + Vector3.UP * 0.6, 1.3, Color("#ffc23a"), "star_08", 0.22)
			fx.streaks(p + Vector3.UP * 0.55, -r.fwd(), 14, Color("#ff8a24"))
			if me:
				hud.trick_text("COMBO ×%d — TURBO!" % int(v))
				_sfx("sfx_parry", -7.0, 1.1)
				_sfx("sfx_charge", -8.0, 1.25)
		"air_reward":
			if not authority and me:
				r.boost_t = maxf(r.boost_t, clampf(float(v), 0.0, float(RaceData.AIR.boost_cap)))
			fx.flash(p + Vector3.UP * 0.51, 0.9, Color("#ffe575"), "star_08", 0.19)
			fx.streaks(p + Vector3.UP * 0.53, -r.fwd(), 10, Color("#ffb241"))
			if me:
				hud.show_air_bonus()
				_sfx("sfx_parry", -10.0, 1.30)
		"combo":
			if me:
				hud.combo(int(v))
		"draft":
			if me:
				hud.trick_text("ВОЗДУШНЫЙ МЕШОК")
				_sfx("sfx_wave", -10.0, 1.7)
		"finish":
			fx.flash(p + Vector3(0, 1.2, 0), 2.0, Color(1, 1, 1), "star_08", 0.3)
			r.style.reset()                          # конец гонки: стиль и бафы не переходят дальше
			if me:
				if crowd != null:
					crowd.cheer_all()
				finale_start()
		"pad":
			if me:
				_sfx("sfx_charge", -8.0, 1.6)
		"steam":
			fx.dust(p + Vector3(0, 0.3, 0), 12, Color(0.92, 0.95, 1.0, 0.85), 1.6, 0.1)
			if me:
				_sfx("sfx_boom", -8.0, 1.6)
				shake(0.25)
				hud.flash_text("ПАРОМ ВВЕРХ!")
		"hit_van":
			fx.sparks(p + Vector3(0, 0.8, 0), Vector3.UP, 12, Color(1.0, 0.8, 0.45), 0.9, 60.0)
			if me:
				_sfx("sfx_clang", -2.0, 0.7)
				shake(0.5)
			hud.feed("%s поцеловался с буханкой" % r.title, me)
		"geyser":                                # струя прорванной трубы (race_event_pipe.gd)
			fx.dust(p + Vector3(0, 0.3, 0), 14, Color(0.8, 0.92, 1.0, 0.85), 1.8, 0.1)
			if me:
				_sfx("sfx_boom", -9.0, 1.8)
				shake(0.2)
				hud.flash_text("ВОДОЙ ВВЕРХ!")
		"hit_cyl":                               # удар о газовый баллон (race_event_cylinders.gd)
			fx.sparks(p + Vector3(0, 0.6, 0), Vector3.UP, 10, Color(1.0, 0.8, 0.45), 0.8, 60.0)
			if me:
				_sfx("sfx_clang", -4.0, 0.9)
				shake(0.35)
			hud.feed("%s влетел в газовый баллон" % r.title, me)
		"hit_bus":                               # удар о маршрутку (race_event_minibus.gd)
			fx.sparks(p + Vector3(0, 0.8, 0), Vector3.UP, 14, Color(1.0, 0.8, 0.45), 1.0, 60.0)
			if me:
				_sfx("sfx_clang", -2.0, 0.6)
				shake(0.5)
			hud.feed("%s не пропустил маршрутку" % r.title, me)
		"bus_clear":
			if me:
				hud.trick_text("НАД МАРШРУТКОЙ!")
		"cyl_clear":
			if me:
				hud.trick_text("НАД БАЛЛОНОМ!")
		"hit_trash":                             # мусор дворника (race_event_janitor.gd)
			fx.dust(p + Vector3(0, 0.4, 0), 8, fx.DUST, 0.9)
			if me:
				_sfx("sfx_thud", -6.0, 1.2)
				shake(0.2)
			hud.feed("%s влетел в мусор дворника" % r.title, me)
		"trash_clear":
			if me:
				hud.trick_text("НАД МУСОРОМ!")
		"roof_on":                               # запрыгнул на крышу V-Class (race_event_vclass.gd); 1 — с импульсом
			if int(v) == 1:
				fx.flash(p + Vector3.UP * 0.5, 1.1, Color("#ffe575"), "star_08", 0.18)
				fx.streaks(p + Vector3.UP * 0.5, -r.fwd(), 12, Color("#ffb241"))
				r.land_kick = 0.8
			if me:
				_sfx("sfx_thud", -8.0, 0.8)
				if int(v) == 1:
					_sfx("sfx_swing_heavy", -6.0, 1.15)
					shake(0.14)
				hud.trick_text("ROOF BOOST!" if int(v) == 1 else "НА КРЫШЕ!")
		"roof_leave":
			if int(v) == 1:
				fx.streaks(p + Vector3.UP * 0.4, -r.fwd(), 12, Color("#ffe575"))
				fx.dust(p, 6, fx.DUST, 0.8)
				if me:
					_sfx("sfx_race_jump_lift", -7.0, 1.1)
					hud.trick_text("ПРЫЖОК С КРЫШИ!")
		"miss":
			if me:
				hud.feed("%s — мимо, впереди никого" % String(RaceData.ITEMS[String(v)]["name"]), true)

func _drift_col(lv: int) -> Color:
	return [Color(1, 1, 1), Color(1.0, 0.85, 0.3), Color(1.0, 0.35, 0.2), Color(0.95, 0.15, 0.3)][clampi(lv, 0, 3)]

func _item_fx(r: RaceRider, id: String) -> void:
	var p: Vector3 = r.global_position + Vector3(0, 0.7, 0)
	var col: Color = RaceData.ITEMS[id]["col"]
	match id:
		"turbo_balloon":
			fx.flash(p - r.fwd() * 0.9, 1.4, col, "star_08", 0.2)
			fx.streaks(p, -r.fwd(), 10, col)
			_sfx("sfx_rage", -6.0, 1.5, r)
		"dust_bomb":
			fx.dust(p - r.fwd() * 2.5, 22, Color(0.62, 0.57, 0.5, 0.9), 1.8, 0.4)
			_sfx("sfx_boom", -8.0, 1.4, r)
		"super_suck":
			fx.twirl(p + r.fwd() * 1.2, 1.4, col, 0.5)
			_sfx("sfx_charge", -6.0, 0.7, r)
		"soap":
			fx.poof(p - r.fwd() * 2.0, 1.2, col)
			_sfx("sfx_glass", -10.0, 1.6, r)
		"filter":
			fx.shield(p, r.fwd(), col, 1.6)
			_sfx("sfx_block", -6.0, 1.2, r)
		"overclock":
			fx.ring(p, 1.5, col, 0.3)
			fx.sparks(p, Vector3.UP, 14, col, 0.8, 60.0)
			_sfx("sfx_charge", -4.0, 1.9, r)
		"missile":
			fx.flash(p + r.fwd() * 1.2, 1.2, col, "star_08", 0.15)
			fx.dust(p - r.fwd() * 0.4, 8, Color(0.4, 0.38, 0.36, 0.8), 1.0, 0.3)
			_sfx("sfx_swing_heavy", -4.0, 1.5, r)
		"air_blast":
			fx.streaks(p + r.fwd() * 1.0, r.fwd(), 14, col)
			fx.ring(p + r.fwd() * 1.5, 1.6, col, 0.25)
			_sfx("sfx_wave", -6.0, 1.4, r)

func _sfx(nm: String, vol := 0.0, pitch := 1.0, who: RaceRider = null) -> void:
	if not sound_on or main == null:
		return
	if who != null and who != local and local != null:
		var d: float = who.global_position.distance_to(local.global_position)
		if d > 40.0:
			return
		vol -= d * 0.4
	main.sfx(nm, vol, pitch)

func _beep(pitch: float) -> void:
	_sfx("sfx_ui", -2.0, pitch)

func shake(a: float) -> void:
	trauma = minf(1.0, trauma + a * float(Opts.v("shake")))

# ---------------- камера ----------------
func _process(dt: float) -> void:
	if cam == null:
		return
	if online and not authority:
		_puppets()
		for h in hazards:
			if (h["kind"] == "dust_bomb") and randf() < dt * 4.0:
				fx.dust(h["pos"] as Vector3 + Vector3(randf_range(-1.5, 1.5), 0.5, randf_range(-1.5, 1.5)), 4, Color(0.62, 0.57, 0.5, 0.8), 1.4, 0.3)
	if go and Engine.time_scale == 1.0 and not paused:
		stats["frames"] += 1                      # кадры экрана (для проверки: доля медленных, дольше 1/30 с)
		if dt > 1.0 / 30.0:
			stats["slow"] += 1
	_stats_tick()
	var who: RaceRider = local if local != null else (riders[0] if not riders.is_empty() else null)
	if who == null:
		return
	var vt: Transform3D = who.smooth.global_transform
	var pos := vt.origin
	var h: float = vt.basis.get_euler().y
	var f := Vector3(sin(h), 0, cos(h))
	if state == "intro":
		# облёт: камера идёт сбоку-спереди за спину гонщика
		var k := clampf(st / 2.4, 0.0, 1.0)
		var e := k * k * (3.0 - 2.0 * k)
		var side := f.cross(Vector3.UP)
		var from := pos + f * 7.0 + side * 4.0 + Vector3(0, 1.6, 0)
		var to := pos - f * 5.6 + Vector3(0, 2.3, 0)
		cam.global_position = cam.clear_position(pos + Vector3.UP * 1.25, from.lerp(to, e))
		cam.look_at(pos + Vector3(0, 0.9, 0) + f * (2.5 * e), Vector3.UP)
		cam.fov = 60.0 + 10.0 * e
		return
	var rear := look_back and who == local and state in ["race", "done"]
	trauma = maxf(0.0, trauma - dt * 1.8)
	cam.chase(who, pos, f, rear, cam_snap, trauma, dt)
	cam_snap = false
	dust_vis = maxf(0.0, dust_vis - dt * 0.5)

# ---------------- пауза и выход ----------------
func _input(e: InputEvent) -> void:
	if e.is_action_pressed("race_trick") and go and not paused and not net_menu and state == "race":
		if local != null and not local.finished and not local.is_on_floor():
			trick_press = RaceInput.trick_direction()
		get_viewport().set_input_as_handled()
	if e.is_action_released("race_jump"):
		jump_down = Input.is_action_pressed("race_jump")
	elif e.is_action_pressed("race_jump") and not jump_down:
		jump_down = true
		if go and not paused and not net_menu:
			jump_presses = mini(2, jump_presses + 1)

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		jump_down = false
		jump_presses = 0
		trick_press = 0

func _unhandled_input(e: InputEvent) -> void:
	if e.is_action_pressed("pause") and state != "results" and not finale:
		set_paused(not paused)
		get_viewport().set_input_as_handled()

func set_paused(on: bool) -> void:
	jump_presses = 0
	trick_press = 0
	if net != null:
		net_menu = on                            # сетевая гонка не останавливается: только экран выхода
		hud.show_pause(on)
		if not on:
			lock_mouse()
		return
	paused = on
	hud.show_pause(on)
	if not on:
		lock_mouse()
	for r in riders:
		if r.engine != null:
			r.engine.stream_paused = on

## Курсор в гонке спрятан и заперт в окне. Раньше он был только спрятан (а после паузы — виден и так и
## оставался): уйдя за край окна, клик левой кнопкой (она же «предмет») уводил фокус из игры, Godot отпускал
## все клавиши, и пылесос переставал слушаться до клика обратно в окно. Пауза и итоги курсор показывают.
func lock_mouse() -> void:
	MouseMode.set_to(Input.MOUSE_MODE_CONFINED_HIDDEN)

func restart() -> void:
	if main != null:
		main.start_race(cfg)

func quit(to_race_menu: bool) -> void:
	if net != null:
		net.race = null
		net.leave_peer()                         # выход из сетевой гонки — выход из лобби, игра снова офлайн
		if main != null:
			main.end_race_online("")
		return
	if main != null:
		main.end_race(to_race_menu)

## выход в главное меню (и из сетевой гонки тоже — сначала закрывается связь), а не в меню онлайна
func quit_main() -> void:
	if net != null:
		net.race = null
		net.leave_peer()
		net = null
	paused = false
	if main != null:
		main.end_race(false)

# ---------------- сетевая гонка ----------------
func rider_of_peer(id: int) -> RaceRider:
	for r in riders:
		if r.peer == id and r.kind != "bot":
			return r
	return null

## хост: все загрузили трассу — облёт и отсчёт
func net_go() -> void:
	if state == "wait":
		_set_state("intro")

## хост: игрок отключился посреди гонки — его пылесос убирается, остальные едут
func peer_left(id: int) -> void:
	var r := rider_of_peer(id)
	if r == null or r.disconnected:
		return
	r.disconnected = true
	r.visible = false
	r.collision_layer = 0
	r.collision_mask = 0
	r.net_input = RaceInput.new()
	r.ev("disconnect", 0)
	hud.feed("%s отключился" % r.title, false)

## клиент: снимок хоста
func apply_snapshot(b: PackedByteArray) -> void:
	if b.size() < 14:
		return
	var n := b.decode_u8(13)
	if b.size() != 14 + n * RaceNet.RIDER_BYTES or n != riders.size():
		return
	var ht := b.decode_float(4)
	var s_code := b.decode_u8(8)
	var nst: String = RaceNet.STATES[clampi(s_code, 0, RaceNet.STATES.size() - 1)]
	if nst != state:
		var was := state
		_set_state(nst)
		if nst == "countdown":
			hud.countdown(3)
			_beep(0.9)
		elif nst == "race" and was != "race":
			go = true
			hud.countdown(0)
			_beep(1.5)
			if main != null:
				main.sfx("sfx_rage", -6.0, 1.3)
	st = b.decode_float(9)
	t = ht
	go = state in ["race", "done"]
	snap_host_t = ht
	snap_local_t = Time.get_ticks_msec() / 1000.0
	var o := 14
	for k in n:
		var r: RaceRider = riders[k]
		var pos := Vector3(b.decode_float(o), b.decode_float(o + 4), b.decode_float(o + 8))
		var h := b.decode_half(o + 12)
		var spd := b.decode_half(o + 14)
		var f := b.decode_u8(o + 16)
		var dl := b.decode_u8(o + 17)
		r.turbo = float(b.decode_u8(o + 18)) / 2.55
		var it := b.decode_u8(o + 19)
		r.item = RaceData.ITEM_IDS[it - 1] if it >= 1 and it <= RaceData.ITEM_IDS.size() else ""
		r.lap = b.decode_u8(o + 20)
		r.next_gate = b.decode_u8(o + 21)
		r.rank = b.decode_u8(o + 22)
		var vh := b.decode_half(o + 23)
		var air := b.decode_half(o + 25)
		r.finished = (f & 64) != 0
		r.shield_t = 1.0 if (f & 16) != 0 else 0.0
		if (f & 128) != 0 and not r.disconnected:
			r.disconnected = true
			r.visible = false
		if r == local:
			# предсказание своего гонщика. Снимок хоста — это где мы были, когда хост учёл наш ввод № seq: сверяем
			# его с нашей же позицией при том вводе (история), а не с текущей — иначе тянуло бы назад на скорость × пинг.
			var hp := _hist_seq(b.decode_u16(o + 27))
			var past: Vector3 = hp[0]
			var err := pos - past
			if OS.get_cmdline_user_args().has("--net-debug") and Engine.get_physics_frames() % 6 == 0:
				print("NETDBG seq=%d host=%s past=%s now=%s err=%.2f host_v=%.1f my_v=%.1f hist=%d" % [b.decode_u16(o + 27), str(pos.snapped(Vector3.ONE * 0.1)), str(past.snapped(Vector3.ONE * 0.1)), str(r.global_position.snapped(Vector3.ONE * 0.1)), err.length(), spd, r.speed, local_hist.size()])
			# Ввод № seq хост мог применить на шаг-другой меньше или больше, чем мы (30 Гц ввода на 60 Гц физики,
			# потерянный пакет) — это доли метра, и тянуть за них назад каждый снимок нельзя: копится отставание.
			# Поправляем только настоящее расхождение (столкновение, предмет, другой путь) — сразу всё, видимый
			# гонщик доезжает плавно (vis_off).
			var tol := 0.6 + absf(r.speed) * 0.05
			var hard := err.length() > 12.0
			var host_recover := b.decode_half(o + 35)
			if hard:
				net_fix["hard"] = int(net_fix["hard"]) + 1
				r.global_position = pos
				r.heading = h
				local_hist.clear()
			elif err.length() > tol:
				net_fix["soft"] = float(net_fix["soft"]) + err.length()
				var old := r.global_position
				r.move_and_collide(err)
				err = r.global_position - old
				for hh in local_hist:
					hh[1] = (hh[1] as Vector3) + err
				r.vis_off = (r.vis_off - err).limit_length(3.0)
			var dv := spd - float(hp[1])
			# Сверяем с тем же вводом: предыдущий снимок до удара не возвращает тягу в стену.
			var missed_hit := host_recover > float(hp[2]) + 0.16 and host_recover > r.wall_drive_t + 0.12
			if hard or missed_hit:
				r.wall_push = Vector3(b.decode_half(o + 29), 0.0, b.decode_half(o + 31))
				r.wall_yaw = b.decode_half(o + 33)
				r.wall_drive_t = host_recover
				r.speed = spd
				r.vdir = Vector3(sin(vh), 0, cos(vh))
				r.drive_accel = 0.0
			elif absf(dv) > 2.0 and maxf(r.wall_drive_t, maxf(host_recover, float(hp[2]))) < 0.03:
				r.speed += dv * 0.5
			if hard:
				r.velocity.y = b.decode_half(o + 37)
				r.double_hop_cd = b.decode_half(o + 39)
				r.double_hop_used = (dl & 8) != 0
				r.hop_hold_elapsed = -1.0
				cam_snap = true
			if (f & 8) != 0 and r.spin_t <= 0.0:
				r.spin_t = 0.6
		else:
			r.speed = spd
			r.drifting = (f & 1) != 0
			r.drift_lvl = dl & 3
			r.drift_dir = 1.0 if (dl & 4) != 0 else -1.0
			r.turbo_on = (f & 32) != 0
			r.boost_t = 0.5 if (f & 2) != 0 and not r.turbo_on else 0.0
			r.spin_t = 0.5 if (f & 8) != 0 else 0.0
			r.air_t = air
			r.vdir = Vector3(sin(vh), 0, cos(vh))
			r.snaps.append([ht, pos, h])
			if r.snaps.size() > 30:
				r.snaps.pop_front()
		o += RaceNet.RIDER_BYTES

## клиент, шаг физики: свой гонщик — по своему вводу (сразу отзывается), ввод — хосту
func _client_tick(dt: float) -> void:
	if state in ["race", "done"]:
		t += dt
	if track_events != null:
		track_events.tick(dt)                     # события трассы клиент строит по командам хоста; свой прыжок со струи — сразу
	if state == "countdown":
		var left := 3 - int(st)
		if left != hud.count_shown and left >= 1:
			hud.countdown(left)
			_beep(0.9)
	if local == null or local.finished or local.disconnected:
		return
	var inp: RaceInput = RaceInput.new() if net_menu else _input_of(local, dt)
	if local.has_meta("auto"):
		inp = local.get_meta("auto")
	net.client_input(inp, dt)
	local.simulate(inp, dt, go)
	_check_pad(local)
	local_hist.append([net.seq, local.global_position, local.speed, local.wall_drive_t])
	if local_hist.size() > 180:
		local_hist.pop_front()
	local.proj = track.project(local.global_position, local.proj)
	local.prev_s = local.s
	local.s = float(local.proj["s"])               # путь по трассе — для своего HUD и бота за игрока (проверки)
	local.lat = float(local.proj["lat"])
	local.half = float(local.proj["half"])
	local.on_short = bool(local.proj["short"])
	if track.id == "irkutsky_trakt":
		_update_wrong_way(local,dt)

## где был свой гонщик, когда отправил ввод № sq (последний шаг с этим номером) — по истории
func _hist_seq(sq: int) -> Array:
	for k in range(local_hist.size() - 1, -1, -1):
		if int(local_hist[k][0]) == sq:
			return [local_hist[k][1], local_hist[k][2], local_hist[k][3]]
	if not local_hist.is_empty():
		return [local_hist[0][1], local_hist[0][2], local_hist[0][3]]
	return [local.global_position, local.speed, local.wall_drive_t]

## клиент: куклы между снимками — с задержкой 100 мс, по двум ближайшим снимкам; пропал снимок — по скорости
func _puppets() -> void:
	if snap_host_t < 0.0:
		return
	var now := snap_host_t + (Time.get_ticks_msec() / 1000.0 - snap_local_t) - 0.1
	for r in riders:
		if not r.puppet or r.snaps.is_empty():
			continue
		var a = null
		var c = null
		for sn in r.snaps:
			if float(sn[0]) <= now:
				a = sn
			elif c == null:
				c = sn
		var pos: Vector3
		var h: float
		if a != null and c != null:
			var u := clampf((now - float(a[0])) / maxf(0.001, float(c[0]) - float(a[0])), 0.0, 1.0)
			pos = (a[1] as Vector3).lerp(c[1], u)
			h = lerp_angle(float(a[2]), float(c[2]), u)
		elif a != null:
			var ex := minf(now - float(a[0]), 0.25)          # снимок потерялся: чуть вперёд по скорости
			pos = (a[1] as Vector3) + r.vdir * r.speed * ex
			h = float(a[2])
		else:
			pos = r.snaps[0][1]
			h = float(r.snaps[0][2])
		r.set_snapshot_xf(pos, h)

func remote_event(slot: int, k: String, v) -> void:
	if slot == -1:
		# событие трассы, а не гонщика: случайная ситуация — хост решил, где и какая; строим ту же
		if k == "happening" and weather != null and typeof(v) == TYPE_ARRAY and (v as Array).size() == 2 and typeof(v[0]) == TYPE_STRING and typeof(v[1]) in [TYPE_FLOAT, TYPE_INT] and is_finite(float(v[1])):
			weather.start(String(v[0]), float(v[1]), true)
		elif k == "track_event" and track_events != null and typeof(v) == TYPE_ARRAY and (v as Array).size() == 5 and typeof(v[0]) == TYPE_STRING and typeof(v[1]) in [TYPE_FLOAT, TYPE_INT] and is_finite(float(v[1])) and typeof(v[2]) == TYPE_INT and typeof(v[3]) == TYPE_DICTIONARY and typeof(v[4]) in [TYPE_FLOAT, TYPE_INT] and is_finite(float(v[4])):
			track_events.remote(v)
		elif k == "track_phase" and track_events != null and typeof(v) == TYPE_ARRAY and (v as Array).size() == 2 and typeof(v[0]) == TYPE_INT and typeof(v[1]) == TYPE_STRING and String(v[1]) in ["open", "warn", "closing", "closed", "opening", "crack", "down", "restore", "gone"]:
			track_events.remote_phase(v)
		return
	if slot < 0 or slot >= riders.size():
		return
	var r: RaceRider = riders[slot]
	if k == "style":
		if typeof(v) == TYPE_ARRAY and (v as Array).size() == 4 \
				and typeof(v[0]) in [TYPE_INT, TYPE_FLOAT] and is_finite(float(v[0])) \
				and typeof(v[1]) == TYPE_STRING and typeof(v[2]) == TYPE_STRING \
				and typeof(v[3]) == TYPE_INT and v[3] >= 1 and v[3] <= RaceStyleData.CHANCES:
			r.style.apply_confirmed(float(v[0]), String(v[1]), String(v[2]), int(v[3]))
		return
	if k == "combo" and r == local:
		r.combo = clampi(int(v), 0, int(RaceData.AIR.combo_limit))
		r.combo_t = float(RaceData.AIR.combo_window) if r.combo > 0 else 0.0
	if r == local and k in PHYSICAL:
		return                                   # свои занос, прыжок и стены клиент уже показал сам
	r.events.append([k, v])
	if k == "item_get" and typeof(v) == TYPE_STRING and RaceData.ITEMS.has(String(v)):
		r.item = String(v)
	if k == "respawn" and r == local:
		r.clear_combo(false)
		r.trick_visual_t = 0.0
		r.trick_settle_t = -1.0
		r.trick_snap_t = -1.0
		cam_snap = true
	if k == "disconnect":
		r.disconnected = true
		r.visible = false
		hud.feed("%s отключился" % r.title, false)
		return
	if (k == "item_use" or k == "item_get" or k == "hit") and not (typeof(v) == TYPE_STRING and RaceData.ITEMS.has(String(v))):
		return
	_show_event(r, k, v)

func remote_hazard(hid: int, kind: String, pos: Vector3, rad: float) -> void:
	_hazard(kind, pos, clampf(rad, 0.5, 6.0), 999.0, null)
	hazards.back()["id"] = hid

func remote_hazard_end(hid: int) -> void:
	for h in hazards.duplicate():
		if int(h.get("id", -1)) == hid:
			hazards.erase(h)
			if is_instance_valid(h["node"]):
				(h["node"] as Node).queue_free()

func remote_box(i: int, on: bool) -> void:
	if i >= 0 and i < boxes.size():
		(boxes[i]["node"] as Node3D).visible = on

func remote_results(rows: Array) -> void:
	results = []
	for row in rows:
		if typeof(row) != TYPE_ARRAY or (row as Array).size() != 5 or typeof(row[0]) != TYPE_INT or int(row[0]) < 0 or int(row[0]) >= riders.size():
			continue
		var r: RaceRider = riders[int(row[0])]
		results.append({"rider": r, "title": r.title, "time": float(row[1]), "best": float(row[2]), "est": bool(row[3]), "dc": bool(row[4])})
	new_record = ""
	_set_state("results")
	hud.show_results()

## все в лобби (хост нажал «В ЛОББИ»)
func quit_to_lobby() -> void:
	if net != null:
		net.race = null
	if main != null:
		main.end_race_online("")
