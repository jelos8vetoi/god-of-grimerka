## Динамические события трассы VACUUM RACING: менеджер (DYNAMIC EVENTS V1–V3).
## Зоны — заранее найденные честные места главной дороги (широко, прямо, не у трамплина, развилки, ворот,
## препятствий и старта; или явный список "event_zones" трассы). Раз в interval секунд власть гонки (офлайн —
## игра, по сети — хост) выбирает вид и место. Место подходит, если гонщик-цель (офлайн — игрок, на любом
## месте в гонке; по сети — случайный человек) доедет до него, пока событие живое (окно cfg.eta по его
## скорости), рядом нет ни одного гонщика (spawn_clear), участок (span) не пересекается с идущими событиями.
## Норма на гонку (cfg.quota на quota_laps кругов): засчитываются ВСТРЕЧИ — человек проехал событие, пока оно
## было живым (RaceEvent._meet_tick), а не запуски; событие, которое никто не встретил, норму не тратит.
## Вид, отстающий от нормы по ходу гонки, выбирается чаще; встреченный на этом круге — реже (разнообразие по
## кругам); норма выполнена — вид больше не выбирается. Особые места: «fork» — у развилки (обрушение),
## V-Class — только там, где впереди чистый путь (clean_path). Постоянные ("fixture": шлагбаум) запускаются
## один раз в начале гонки. По сети хост шлёт «track_event» [вид, место, зерно, параметры, время] и
## «track_phase» [uid, фаза]; клиенты строят то же. После финиша игрока новые события не начинаются; всё
## построенное — дети этого узла и уходит вместе с гонкой. Числа — RaceData.EVENT_DIRECTOR / RaceData.EVENTS.
class_name RaceEvents
extends Node3D

const KINDS := {
	"pipe_burst": preload("res://scripts/race_event_pipe.gd"),
	"falling_cylinders": preload("res://scripts/race_event_cylinders.gd"),
	"minibus": preload("res://scripts/race_event_minibus.gd"),
	"vclass": preload("res://scripts/race_event_vclass.gd"),
	"janitor": preload("res://scripts/race_event_janitor.gd"),
	"collapse": preload("res://scripts/race_event_collapse.gd"),
	"barrier": preload("res://scripts/race_event_barrier.gd"),
}

var race
var on := false
var kinds: Array = []            # какие события у этой трассы (случайные)
var fixtures: Array = []         # постоянные (шлагбаум)
var fixtures_on := false
var zones: Array = []            # [{s, kinds, path}] — path: чистый путь вперёд (для V-Class)
var active: Array = []           # идущие RaceEvent
var rng := RandomNumberGenerator.new()
var next_t := 0.0
var local_warn_at := -INF
var last_kind := ""
var kind_at := {}                # вид → когда был запущен (race.t)
var zone_at := {}                # индекс зоны → когда в ней было событие
var uses := {}                   # "вид:зона" → сколько раз
var last_zone := {}              # вид → последняя зона
var quota := {}                  # вид → норма встреч на эту гонку
var met_n := {}                  # вид → сколько событий этого вида встретили люди
var met_lap := {}                # вид → на каком круге (цели) встречали в последний раз
var met_log: Array = []          # [race.t, вид, круг, слот] — для проверки и отчёта
var serial := 0
var ev_log: Array = []           # [race.t, вид, uid, стадия] — для проверки
var zone_log: Array = []         # [вид, зона] — для проверки
var started := 0
var barrier: RaceEvent           # шлагбаум (если есть)
var collapse: RaceEvent          # идущее обрушение (если есть)
var collapse_lap := -1           # с какого круга цели обрушение обязательно (выбирается при старте гонки)

func setup(r, enabled: bool, seed_v: int) -> void:
	race = r
	rng.seed = seed_v
	for k in r.track.data.get("events", []):
		var id := String(k)
		if not (KINDS.has(id) and RaceData.EVENTS.has(id)):
			continue
		if bool(RaceData.EVENTS[id].get("fixture", false)):
			if r.track.SP.size() > 1:
				fixtures.append(id)
		elif id == "collapse" and not KINDS["collapse"].possible(r.track):
			continue
		else:
			kinds.append(id)
	on = enabled and not (kinds.is_empty() and fixtures.is_empty())
	if not kinds.is_empty():
		_find_zones()
	var D := RaceData.EVENT_DIRECTOR
	next_t = rng.randf_range(float(D["first_delay"][0]), float(D["first_delay"][1]))
	var laps_k := float(r.laps) / float(D["quota_laps"])
	for k in kinds:
		var q: Array = RaceData.EVENTS[k].get("quota", [99, 99])
		var n := float(rng.randi_range(int(q[0]), int(q[1]))) * laps_k
		quota[k] = maxi(1 if int(q[0]) > 0 else 0, roundi(n))
		met_n[k] = 0
	if kinds.has("collapse"):
		collapse_lap = rng.randi_range(0, maxi(0, int(r.laps) - int(RaceData.EVENTS["collapse"].get("lap_spare", 1))))

# ---------------- зоны ----------------
func _find_zones() -> void:
	var D := RaceData.EVENT_DIRECTOR
	var tr: RaceTrack = race.track
	var need_path := kinds.has("vclass")
	var vc: Dictionary = RaceData.EVENTS.get("vclass", {})
	if tr.data.has("event_zones"):
		for z in tr.data["event_zones"]:
			var i := tr.nearest_main(Vector3(float(z[0]), 0.0, float(z[1])))
			zones.append({"s": tr.S[i], "kinds": z[2] if (z as Array).size() > 2 else kinds})
	else:
		var last := -1.0e9
		var s := 0.0
		while s < tr.L:
			if _zone_ok(s) and s - last >= float(D["zone_gap"]):
				zones.append({"s": s, "kinds": kinds})
				last = s
			s += float(D["zone_step"])
		if zones.size() > 1 and float(zones[0]["s"]) + tr.L - float(zones.back()["s"]) < float(D["zone_gap"]):
			zones.pop_back()
	for z in zones:
		z["path"] = clean_path(tr, float(z["s"]), float(vc.get("speed", 13.0)) * float(vc.get("active", 20.0)) + 20.0, float(vc.get("path_margin", 14.0))) if need_path else 0.0

func _ring_dist(a: float, b: float) -> float:
	var L: float = race.track.L
	var d := fposmod(a - b, L)
	return minf(d, L - d)

func _zone_ok(s: float) -> bool:
	var D := RaceData.EVENT_DIRECTOR
	var tr: RaceTrack = race.track
	var i := tr.at_s(s)
	var half_len := float(D["zone_len"]) * 0.5
	for ds in [-half_len, 0.0, half_len]:
		var j := tr.at_s(s + ds)
		if tr.W[j] < float(D["zone_min_w"]) or tr.in_gap(j):
			return false
	if tr.turn_ahead(s - 30.0, 30.0 + half_len) > float(D["max_turn"]):
		return false
	if _ring_dist(s, tr.start_s) < float(D["avoid_start"]):
		return false
	for rp in tr.ramps:
		var r0 := float(rp["s0"]) - float(D["avoid_ramp"])
		var r1 := float(rp["s1"]) + float(D["avoid_ramp"])
		if fposmod(s - r0, tr.L) < r1 - r0:
			return false
	if tr.SP.size() > 1:
		if _ring_dist(s, tr.short_from) < float(D["avoid_fork"]) or _ring_dist(s, tr.short_to) < float(D["avoid_fork"]):
			return false
	for gt in tr.gates:
		if _ring_dist(s, float(gt["s"])) < float(D["avoid_gate"]):
			return false
	var p := tr.P[i]
	for o in tr.obstacle_pts:
		if ((o[0] as Vector3) - p).length() < float(D["avoid_obstacle"]) + float(o[1]):
			return false
	for pd in tr.pads:
		if ((pd["pos"] as Vector3) - p).length() < 10.0:
			return false
	return true

## сколько метров главной дороги вперёд от s чисто для попутной машины: без трамплинов, провалов, развилки
## и слияния срезки, препятствий трассы (и ремонтных на дороге) — с запасом margin
static func clean_path(tr: RaceTrack, s0: float, max_len: float, margin: float) -> float:
	var blocks: Array = []                 # [s от, s до]
	for rp in tr.ramps:
		blocks.append([float(rp["s0"]) - margin, float(rp["s1"]) + margin])
	for g in tr.gaps:
		blocks.append([float(g[0]) - margin, float(g[1]) + margin])
	if tr.SP.size() > 1:
		blocks.append([tr.short_from - margin, tr.short_from + 70.0])
		blocks.append([tr.short_to - margin - 10.0, tr.short_to + margin + 10.0])
	for o in tr.obstacle_pts:
		var oi := tr.nearest_main(o[0])
		blocks.append([tr.S[oi] - margin, tr.S[oi] + margin])
	for o in tr.data.get("obstacles", []):
		var oi2 := tr.nearest_main(Vector3(float(o[0][0]), 0.0, float(o[0][1])))
		blocks.append([tr.S[oi2] - margin, tr.S[oi2] + margin])
	var best := max_len
	for b in blocks:
		var a := float(b[0])
		var e := float(b[1])
		if fposmod(s0 - a, tr.L) < e - a:
			return 0.0                         # стоит в запретном месте
		best = minf(best, fposmod(a - s0, tr.L))
	return best

# ---------------- ход ----------------
func tick(dt: float) -> void:
	for e in active.duplicate():
		if not is_instance_valid(e):
			active.erase(e)
			continue
		e.advance(dt)
		if e.done:
			active.erase(e)
			e.cleanup()
	if collapse != null and (not is_instance_valid(collapse) or collapse.done):
		collapse = null
	_warn_tick()
	if not on or not race.authority:
		return
	if not fixtures_on and race.go and race.state == "race":
		fixtures_on = true
		for k in fixtures:
			start(k, race.track.short_from, rng.randi(), {"x": 0}, race.t)
	if kinds.is_empty() or not _may_start():
		return
	_collapse_due()
	next_t -= dt
	if next_t > 0.0:
		return
	var D := RaceData.EVENT_DIRECTOR
	var tg = _target()
	var places := {}
	var kind := _pick_kind(tg, places)
	if kind == "":
		next_t = float(D["retry"])
		return
	if rng.randf() > float(RaceData.EVENTS[kind]["chance"]):
		last_kind = kind
		next_t = float(D["retry"])
		return
	var zi := _pick_zone(kind, places[kind])
	var s := float(zones[zi]["s"])
	var params := _params(kind)
	if kind == "falling_cylinders" and not params.is_empty():
		var pace := maxf(float(D["eta_speed_min"]), absf(float(tg.speed)))
		var approach := ahead_m(tg, s) / pace
		params["warn"] = clampf(approach - float(RaceData.EVENTS[kind].fall_lead), 0.72, 1.65)
	if params.is_empty():
		next_t = float(D["retry"])
		return
	zone_at[zi] = race.t
	var key := "%s:%d" % [kind, zi]
	uses[key] = int(uses.get(key, 0)) + 1
	last_zone[kind] = zi
	zone_log.append([kind, zi])
	start(kind, s, rng.randi(), params, race.t)
	next_t = rng.randf_range(float(D["interval"][0]), float(D["interval"][1]))

## обрушение не зависит от жребия интервала: с выбранного круга оно запускается, как только цель подъезжает
## к развилке в окне eta (участок свободен, общий предел событий соблюдён); не вышло — на следующем круге
func _collapse_due() -> void:
	if collapse_lap < 0 or collapse != null or have("collapse") >= int(quota.get("collapse", 0)):
		return
	if _random_active() >= int(RaceData.EVENT_DIRECTOR["max_active"]):
		return
	var tg = _target()
	if tg == null or int(tg.lap) < collapse_lap:
		return
	var place := _fork_place(tg)
	if place.is_empty():
		return
	zone_log.append(["collapse", -1])
	start("collapse", float(place["s"]), rng.randi(), {"x": 0}, race.t)

## новые события — только пока идёт гонка: после финиша игрока (state done) и на результатах — нет
func _may_start() -> bool:
	return race.go and race.state == "race" and not race.finale

## сколько у вида уже «засчитано»: встречи + идущие и ещё не встреченные (вдруг встретят)
func have(kind: String) -> int:
	var n := int(met_n.get(kind, 0))
	for e in active:
		if e.kind == kind and not e.met_any and not e.done:
			n += 1
	return n

## доля гонки, которую проехала цель (0..1) — по ней норма раскладывается по гонке
func _progress(tg) -> float:
	if tg == null:
		return 0.0
	return clampf(float(tg.dist) / maxf(1.0, float(race.laps) * race.track.L), 0.0, 1.0)

func _pick_kind(tg, places: Dictionary) -> String:
	var D := RaceData.EVENT_DIRECTOR
	if tg == null or _random_active() >= int(D["max_active"]):
		return ""
	var prog := _progress(tg)
	var lap: int = int(tg.lap) if tg != null else 0
	var opts: Array = []
	var sum := 0.0
	for k in kinds:
		if kind_at.has(k) and race.t - float(kind_at[k]) < float(D["kind_cd"]):
			continue
		var h := have(k)
		var q := int(quota.get(k, 99))
		if h >= q:
			continue                              # норма на гонку выполнена
		if k == "collapse":
			continue # The fork is reserved for its approach trigger.
		var choices := zone_options(k, tg)
		if choices.is_empty():
			continue
		places[k] = choices
		var w := float(RaceData.EVENTS[k]["w"])
		if int(met_n.get(k, 0)) == 0:
			w *= 1.0 + prog * 2.0
		if k == last_kind:
			w *= float(D["repeat_w"])
		if int(met_lap.get(k, -99)) == lap:
			w *= float(D["lap_repeat_w"])
		var behind := maxf(0.0, float(q) * prog - float(h))
		w *= pow(1.0 + behind, float(D["behind_k"]))
		opts.append([k, w])
		sum += w
	if opts.is_empty():
		return ""
	var x := rng.randf() * sum
	for o in opts:
		x -= float(o[1])
		if x <= 0.0:
			return String(o[0])
	return String(opts.back()[0])

func _random_active() -> int:
	var n := 0
	for e in active:
		if not bool(e.cfg.get("fixture", false)):
			n += 1
	return n

## кто «цель»: офлайн — игрок (на каком бы месте он ни ехал); по сети — случайный живой человек
func _target():
	if not race.online:
		return race.local if race.local != null and not race.local.finished else null
	var ppl: Array = race.riders.filter(func(r): return r.kind != "bot" and not r.disconnected and not r.finished)
	return ppl[rng.randi() % ppl.size()] if not ppl.is_empty() else null

## участок [a, b] свободен: не пересекается с участками идущих событий (с зазором active_gap)
func span_free(a: float, b: float) -> bool:
	var gap := float(RaceData.EVENT_DIRECTOR["active_gap"])
	var L: float = race.track.L
	for e in active:
		if bool(e.cfg.get("fixture", false)) or e.done:
			continue
		var sp: Vector2 = e.span()
		var c := sp.x - gap
		var len2 := sp.y - sp.x + 2.0 * gap
		if fposmod(c - a, L) < b - a or fposmod(a - c, L) < len2:
			return false
	return true

## никого из гонщиков рядом (не над головой, не перед носом)
func _clear_of_riders(s: float, r_clear: float) -> bool:
	for r in race.riders:
		if not r.disconnected and not r.on_short and _ring_dist(s, r.s) < r_clear:
			return false
	return true

## место на главной дороге между развилкой и слиянием (срезка его объезжает)
func _bypassed(s: float) -> bool:
	var tr: RaceTrack = race.track
	if tr.SP.size() < 2:
		return false
	return fposmod(s - tr.short_from, tr.L) < fposmod(tr.short_to - tr.short_from, tr.L)

## Distance along the route the target can actually drive, including a shorter leg to the merge.
func ahead_m(rider, target_s: float) -> float:
	var tr: RaceTrack = race.track
	var direct := fposmod(target_s - float(rider.s), tr.L)
	if not rider.on_short:
		return direct
	if _bypassed(target_s):
		return INF
	var main_between := fposmod(tr.short_to - tr.short_from, tr.L)
	var mapped := fposmod(float(rider.s) - tr.short_from, tr.L) / maxf(1.0, main_between)
	var branch_s := float(rider.proj.get("ss", clampf(mapped, 0.0, 1.0) * tr.SL))
	return maxf(0.0, tr.SL - branch_s) + fposmod(target_s - tr.short_to, tr.L)

func zone_options(kind: String, tg) -> Array:
	var D := RaceData.EVENT_DIRECTOR
	var C: Dictionary = RaceData.EVENTS[kind]
	var v := absf(float(tg.speed))
	var opts: Array = []
	if kind == "falling_cylinders":
		if float(tg.speed) < 6.0 or float(tg.wrong_t) > 0.45:
			return opts
		if tg.on_short:
			var tr: RaceTrack = race.track
			var until_merge := ahead_m(tg, tr.short_to)
			if until_merge > 13.0:
				return opts
	if v < 5.0:
		return opts
	v = maxf(float(D["eta_speed_min"]), v)
	for zi in zones.size():
		var z: Dictionary = zones[zi]
		if not (kind in z["kinds"]) or (zone_at.has(zi) and race.t - float(zone_at[zi]) < float(D["zone_cd"])):
			continue
		var zs := float(z["s"])
		# Players can commit to the shortcut after a spawn. Use common road for random events.
		if _bypassed(zs):
			continue
		var ahead := ahead_m(tg, zs)
		if ahead < float(C.get("min_ahead", D["min_ahead"])):
			continue
		var eta := ahead / v
		if kind == "vclass":
			var pace := float(C["speed"])
			var closing := v - pace
			if closing < 2.0 or float(z["path"]) < float(C["path_min"]) or ahead > float(C["max_ahead"]):
				continue
			var delay := float(C["prep"]) + float(C["accel_t"]) * 0.5
			eta = (ahead - pace * delay) / closing
			# Finish the encounter before the vehicle reaches its exit or lifetime limit.
			var last_meet := minf(float(C["active"]), (float(z["path"]) - 13.0) / pace) + delay
			if eta > last_meet - 1.4:
				continue
		elif kind == "minibus":
			var width: float = race.track.width(zs)
			var crossing_mid := float(C["warn"]) + (width * 0.5 + float(C["side_off"])) / float(C["speed"])
			if absf(eta - crossing_mid) > 1.55:
				continue
		if eta < float(C["eta"][0]) or eta > float(C["eta"][1]):
			continue
		var sp := _span_guess(kind, zs, float(z.get("path", 0.0)))
		if span_free(sp.x, sp.y) and _clear_of_riders(zs, float(D["spawn_clear"])):
			opts.append(zi)
	return opts

func _span_guess(kind: String, s: float, path: float) -> Vector2:
	match kind:
		"vclass":
			return Vector2(s - 12.0, s + path + 12.0)
		"collapse":
			var C: Dictionary = RaceData.EVENTS["collapse"]
			return Vector2(race.track.short_from - 25.0, race.track.short_from + float(C["at"]) + float(C["len"]) + 25.0)
	var C2: Dictionary = RaceData.EVENTS[kind]
	var hl := float(C2.get("spread", 16.0)) * 0.5 + 8.0
	return Vector2(s - hl, s + hl)



## обрушение: цель едет к развилке по главной и доедет через eta — успеет прочитать и выбрать путь
func _fork_place(tg) -> Dictionary:
	var tr: RaceTrack = race.track
	var C: Dictionary = RaceData.EVENTS["collapse"]
	if tr.SP.size() < 2 or tg.on_short or collapse != null:
		return {}
	var v := maxf(9.0, absf(float(tg.speed)))
	var ahead := ahead_m(tg, tr.short_from)
	var eta := ahead / v
	if ahead < 54.0 or ahead > 180.0 or eta > float(C["eta"][1]):
		return {}
	var sp := _span_guess("collapse", tr.short_from, 0.0)
	if not span_free(sp.x, sp.y):
		return {}
	return {"s": tr.short_from, "zi": -1}

func _pick_zone(kind: String, opts: Array) -> int:
	if opts.is_empty():
		return -1

	# реже там, где этот вид уже был; ещё реже — там же, где в прошлый раз
	var sum := 0.0
	var ws: Array = []
	for zi in opts:
		var w := 1.0 / (1.0 + float(uses.get("%s:%d" % [kind, zi], 0)))
		if int(last_zone.get(kind, -1)) == int(zi):
			w *= float(RaceData.EVENT_DIRECTOR["same_zone_w"])
		ws.append(w)
		sum += w
	var x := rng.randf() * sum
	for k in opts.size():
		x -= float(ws[k])
		if x <= 0.0:
			return int(opts[k])
	return int(opts.back())

## то, что решает власть сверх зерна
func _params(kind: String) -> Dictionary:
	if kind == "falling_cylinders":
		var C: Dictionary = RaceData.EVENTS[kind]
		var alive := 0
		for e in active:
			if e.kind == kind:
				alive += e.alive()
		var n := mini(rng.randi_range(int(C["count"][0]), int(C["count"][1])), int(C["max_alive"]) - alive)
		return {"n": n} if n >= 2 else {}
	return {"x": 0}

## запустить событие. t0 — время гонки у власти в момент старта (клиент догоняет разницу)
func start(kind: String, s: float, seed_v: int, params: Dictionary, t0: float, from_net := false) -> RaceEvent:
	if not KINDS.has(kind):
		return null
	serial += 1
	var e: RaceEvent = KINDS[kind].new()
	add_child(e)
	active.append(e)
	if not bool(RaceData.EVENTS[kind].get("fixture", false)):
		last_kind = kind
		kind_at[kind] = race.t
	else:
		barrier = e
	if kind == "collapse":
		collapse = e
	started += 1
	ev_log.append([race.t, kind, serial, "start"])
	var age0 := clampf(race.t - t0, 0.0, 1.0) if from_net else 0.0
	e.setup(race, kind, serial, s, seed_v, params, age0)
	if race.net != null and race.authority and not from_net:
		race.net.send_event(-1, "track_event", [kind, s, seed_v, params, t0])
	return e

func on_stage(e: RaceEvent, st: String) -> void:
	ev_log.append([race.t, e.kind, e.uid, st])

## человек проехал живое событие: засчитать встречу (одну на событие)
func on_met(e: RaceEvent, r) -> void:
	met_log.append([race.t, e.kind, int(r.lap), int(r.slot)])
	if e.met.size() == 1:
		met_n[e.kind] = int(met_n.get(e.kind, 0)) + 1
		met_lap[e.kind] = int(r.lap)

## фаза события с фазами (шлагбаум, обрушение) — клиентам
func send_phase(e: RaceEvent, p: String) -> void:
	if race.net != null and race.authority:
		race.net.send_event(-1, "track_phase", [e.uid, p])

func remote_phase(v: Array) -> void:
	for e in active:
		if e.uid == int(v[0]) and e.has_method("set_phase"):
			e.set_phase(String(v[1]), true)

# ---------------- маршрут: для ботов, мини-карты, стрелки и «НЕ ТУДА» ----------------
## главная дорога за развилкой закрыта или вот-вот закроется — путь только через срезку
func short_forced() -> bool:
	return collapse != null and is_instance_valid(collapse) and not collapse.done and collapse.forcing()

## бот обязан ехать через срезку
func must_short(_r) -> bool:
	return short_forced()

## срезка открыта для этого гонщика (боты): шлагбаум не закроется до подъезда; при обрушении — всегда
func short_ok(r) -> bool:
	if short_forced():
		return true
	return barrier == null or not is_instance_valid(barrier) or barrier.short_ok(r)

## не «не туда»: развернулся перед закрытым шлагбаумом или в тупике перед провалом
func excuse_wrong_way(r) -> bool:
	if barrier != null and is_instance_valid(barrier) and barrier.excuse_wrong_way(r):
		return true
	return short_forced() and collapse.in_dead_end(r)

## мини-карта: вести этого гонщика через срезку
func route_short(r) -> bool:
	return short_forced() and collapse.routes_short(r)

## гонщик в тупике перед провалом — стрелка назад, к развилке
func dead_end(r) -> bool:
	return short_forced() and collapse.blocking() and collapse.in_dead_end(r)

## стрелка на въезд в срезку: подъезжает к развилке по главной, пока путь закрыт — [точка, направление] или []
func fork_cue(r) -> Array:
	if not short_forced() or r.on_short:
		return []
	var tr: RaceTrack = race.track
	var ahead := fposmod(tr.short_from - float(r.s), tr.L)
	if ahead > float(collapse.cfg["cue_dist"]) or ahead < 1.0:
		return []
	var j := tr.short_point(9.0)
	return [tr.SP[j], tr.ST[j].normalized()]

## провал для мини-карты: [точка, касательная, уже провалилось] или []
func block_info() -> Array:
	if not short_forced():
		return []
	return [collapse.block_pos, collapse.block_tan, collapse.blocking()]

## Use the same route as the director and keep successive HUD warnings readable.
func _warn_tick() -> void:
	var me = race.local
	if me == null or me.finished or race.hud == null or race.t < local_warn_at:
		return
	var candidate: RaceEvent
	var nearest := float(RaceData.EVENT_DIRECTOR["warn_dist"])
	for e: RaceEvent in active:
		if e.warned or e.done or bool(e.cfg.get("fixture", false)) or not (e.stage in ["prep", "warn", "active"]):
			continue
		var ahead := ahead_m(me, e.warn_s())
		if ahead <= nearest:
			candidate = e
			nearest = ahead
	if candidate == null:
		return
	candidate.warned = true
	local_warn_at = race.t + 2.6
	ev_log.append([race.t, candidate.kind, candidate.uid, "hud_warn"])
	race.hud.happening(String(candidate.cfg["title"]), String(candidate.cfg["sub"]))
	if race.sound_on and race.main != null:
		race.main.sfx("sfx_charge", -9.0, 0.7)

## всё убрать (повтор, выход, проверка)
func clear_all() -> void:
	for e in active:
		if is_instance_valid(e):
			e.cleanup()
	active.clear()
	collapse = null

func _exit_tree() -> void:
	clear_all()

## принять событие от хоста (race.remote_event проверила типы)
func remote(v: Array) -> void:
	var kind := String(v[0])
	if not KINDS.has(kind):
		return
	var p: Dictionary = v[3]
	if kind == "falling_cylinders":
		p = {"n": clampi(int(p.get("n", 3)), 1, int(RaceData.EVENTS[kind]["max_alive"]))}
	start(kind, float(v[1]), int(v[2]), p, float(v[4]), true)
