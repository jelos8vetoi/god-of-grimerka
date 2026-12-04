## Проверка характеров ботов (ADVANCED BOT PERSONALITIES V1). Вызывает race_eventcheck.gd с ключом `--ev-only=bots`:
## `--fixed-fps 60 --disable-vsync --resolution 1280x720 -- --raceeventcheck=<папка> --ev-only=bots`.
## 1) раздача и честность: пять разных характеров по зерну гонки, то же зерно — та же раздача, не по персонажу;
##    предел скорости ботов = 1 (догоняющего механизма нет), двойной прыжок у бота по общим правилам;
## 2) одна ситуация — разные решения: медленный впереди, сосед сбоку, трамплин, поворот, лужа на линии, предметы,
##    турбо, срезка — по N проб на характер (свои зёрна), таблица долей;
## 3) события перед пятью ботами (их ИИ ведёт сам): труба, баллоны, дворник, маршрутка, V-Class;
## 4) гонка на 2 круга с событиями (ускоренно): все финишируют, обгоны без перекладок, занос, трюки и ранг,
##    срезка тактика, восстановление, без скрытых преимуществ. Итог по каждому боту — строки «BOTSUM».
## V2: 2б) обгон в управляемой сцене (медленный соперник на прямой, ИИ ведёт сам) — доля завершённых обгонов;
##     2в) кольца над трамплинами (ИИ ведёт сам) — попытки и пролёты по характерам; в гонке — повторные
##     застревания в одном месте и сводка V2 (кольца, трамплины, заносы у стены, пути).
extends Node

const N := 24                     # проб на характер в каждой ситуации
var chk                           # race_eventcheck.gd: ok(), put(), phys(), until()
var race: Race
var ev: RaceEvents
var IDS: Array = RaceBotProfiles.ORDER
var table := {}                   # ситуация → характер → доля

func ok(c: bool, t: String) -> void:
	chk.ok(c, "BOTS: " + t)

func line(t: String) -> void:
	print("BOTS | " + t)

func _uniq(a: Array) -> int:
	var d := {}
	for x in a:
		d[x] = true
	return d.size()

func _bots() -> Array:
	return race.riders.filter(func(r): return r.kind == "bot")

func _zone_for(kind: String, need_path := 0.0) -> float:
	for z in ev.zones:
		if kind in z["kinds"] and float(z.get("path", 0.0)) >= need_path:
			return float(z["s"])
	return float(ev.zones[0]["s"])

func run(r: Race, c) -> void:
	race = r
	chk = c
	ev = race.track_events
	ev.on = false
	var t0 := Time.get_ticks_msec()
	_assign()
	await _double_jump()
	await _situations()
	await _overtakes()
	await _rings()
	await _events()
	await _race()
	line("время проверки: %.1f с" % ((Time.get_ticks_msec() - t0) / 1000.0))

# ================= 1. раздача и честность =================
func _assign() -> void:
	var a := RaceBotProfiles.assign(5, 1234)
	var b := RaceBotProfiles.assign(5, 1234)
	var c := RaceBotProfiles.assign(5, 99)
	ok(a == b and a.size() == 5 and _uniq(a) == 5, "раздача по зерну: пять разных, то же зерно — та же раздача (%s; другое зерно — %s)" % [", ".join(a), ", ".join(c)])
	var a8 := RaceBotProfiles.assign(8, 7)
	var a2 := RaceBotProfiles.assign(2, 7)
	ok(a8.size() == 8 and _uniq(a8.slice(0, 5)) == 5 and a2.size() == 2, "8 ботов — по кругу (%s), 2 бота — два характера" % ", ".join(a8))
	var have: Array = []
	var who: Array = []
	for bt in _bots():
		have.append(String(bt.ai.prof["id"]))
		who.append("%s=%s" % [bt.rider_id, String(bt.ai.prof["tag"])])
	ok(_uniq(have) == 5, "в гонке у пяти ботов пять разных характеров: %s" % ", ".join(who))
	# не по персонажу: с другим зерном тот же персонаж получает другой характер
	var differ := false
	for s in [11, 12, 13, 14]:
		if RaceBotProfiles.assign(5, s) != RaceBotProfiles.assign(5, s + 100):
			differ = true
	ok(differ, "характер не привязан к персонажу: от зерна к зерну раздача меняется")
	var make_ok := true
	for id in IDS:
		var p := RaceBotProfiles.make(id)
		make_ok = make_ok and p.has("w") and p.has("item_w") and String(p["id"]) == id
	var extra := RaceBotProfiles.make("новый")
	ok(make_ok and String(extra["id"]) == "base" and extra.has("risk"), "профиль = BASE + свои поля; неизвестный — базовый (новый характер — запись в PROFILES)")

## двойной прыжок у бота — по тем же правилам, что у игрока (раньше ботам был запрещён)
func _double_jump() -> void:
	var bt: RaceRider = _bots()[0]
	var s0 := _straight()
	chk.put(bt, s0, 0.0, 15.0)
	var idle := RaceInput.new()
	idle.throttle = 1.0
	bt.set_meta("auto", idle)
	await chk.phys(10)
	var j := RaceInput.new()
	j.throttle = 1.0
	j.jump = true
	bt.set_meta("auto", j)
	await chk.phys(1)
	bt.set_meta("auto", idle)
	await chk.phys(9)
	var n0: int = int(bt.ai.stats["double_jumps"])
	bt.set_meta("auto", j)
	await chk.phys(1)
	bt.set_meta("auto", idle)
	await chk.phys(2)
	ok(int(bt.ai.stats["double_jumps"]) == n0 + 1 and bt.double_hop_used, "бот делает двойной прыжок по общим правилам (тот же запас и пауза)")
	await chk.until(func(): return bt.is_on_floor(), 120)
	bt.set_meta("auto", RaceInput.new())

## прямой широкий участок без трамплинов и препятствий
func _straight() -> float:
	var tr := race.track
	var best := 0.0
	var s := 20.0
	while s < tr.L:
		var clear := tr.turn_ahead(s, 90.0) < 0.12 and tr.width(s) > 11.0 and tr.width(s + 60.0) > 11.0
		for rp in tr.ramps:
			if fposmod(float(rp["s0"]) - s + 20.0, tr.L) < 140.0:
				clear = false
		for o in race.obstacles:
			var d: float = ((o[0] as Vector3) - tr.point(s)).length()
			if d < 110.0:
				clear = false
		var near_fork := fposmod(tr.short_from - s + 30.0, tr.L) < 160.0
		if clear and not near_fork:
			return s
		s += 10.0
	return best

func _corner() -> float:
	var tr := race.track
	var s := 40.0
	while s < tr.L:
		if tr.turn_ahead(s, 30.0) > 0.9 and tr.turn_ahead(s - 45.0, 30.0) < 0.2:
			var nb := true
			# перед поворотом ничего не лежит (иначе все объезжают, а не готовятся к повороту)
			for o in race.obstacles:
				for b in [0.0, 15.0, 30.0, 45.0]:
					if ((o[0] as Vector3) - tr.point(s - b)).length() < 12.0:
						nb = false
			for h in race.hazards:
				for b in [0.0, 15.0, 30.0, 45.0]:
					if ((h["pos"] as Vector3) - tr.point(s - b)).length() < 12.0:
						nb = false
			for rp in tr.ramps:
				if absf(fposmod(float(rp["s0"]) - s + 100.0, tr.L) - 100.0) < 60.0:
					nb = false
			if nb:
				return s
		s += 5.0
	return 300.0

# ================= 2. одна ситуация — разные решения =================
func _fresh(bt: RaceRider, pid: String, seed_v: int) -> RaceAI:
	var ai := RaceAI.new()
	ai.setup(bt, race, "normal", seed_v, pid)
	ai.intent_t = 1.0
	return ai

func _park_all() -> void:
	var k := 0
	for rr in race.riders:
		chk.put(rr, race.track.start_s - 200.0 - k * 9.0, 0.0, 0.0)
		rr.set_meta("auto", RaceInput.new())
		k += 1

func _tally(name: String, pid: String, n_yes: int) -> void:
	if not table.has(name):
		table[name] = {}
	table[name][pid] = float(n_yes) / float(N)

func _situations() -> void:
	_park_all()
	await chk.phys(3)
	var bt: RaceRider = _bots()[0]
	var o: RaceRider = _bots()[1]
	var S := _straight()
	var C := _corner()
	line("прямая s=%.0f, поворот s=%.0f, срезка выгоднее на %.1f м" % [S, C, _fresh(bt, "tactician", 1).short_gain])
	var side_pick := {}
	for pid in IDS:
		var yes := {"overtake": 0, "ov_corner": 0, "attack": 0, "ramp": 0, "corner_out": 0, "corner_in": 0, "drift": 0,
			"jump_over": 0, "missile": 0, "filter": 0, "soap": 0, "turbo": 0, "short": 0}
		var sides: Array = []
		for k in N:
			var sd := 1000 + k * 37
			# медленный соперник впереди в той же полосе
			chk.put(bt, S, 0.0, 20.0)
			chk.put(o, S + 10.0, 0.4, 12.0)
			var ai := _fresh(bt, pid, sd)
			ai._sense()
			ai._decide()
			if ai.intent == "overtake":
				yes["overtake"] += 1
				sides.append(ai.ov_side)
			# тот же медленный, но перед крутым поворотом
			chk.put(bt, C - 18.0, 0.0, 20.0)
			chk.put(o, C - 8.0, 0.4, 12.0)
			ai = _fresh(bt, pid, sd + 11)
			ai._sense()
			ai._decide()
			if ai.intent == "overtake":
				yes["ov_corner"] += 1
			if k == 0:
				line("%s у поворота: до поворота %.0f м, %.0f°, намерение %s ← %s" % [pid, ai.corner_d, rad_to_deg(ai.corner_turn), ai.intent, ai.reason])
			chk.put(bt, S, 0.0, 20.0)
			# сосед вплотную сбоку
			chk.put(o, S + 0.6, 2.4, 20.0)
			ai = _fresh(bt, pid, sd + 1)
			ai._sense()
			ai._decide()
			if ai.intent == "attack":
				yes["attack"] += 1
			chk.put(o, S + 300.0, 0.0, 0.0)
			# трамплин впереди
			if race.track.ramps.size() > 0:
				var rp: Dictionary = race.track.ramps[0]
				chk.put(bt, float(rp["s0"]) - 40.0, 0.0, 20.0)
				await chk.phys(1)
				ai = _fresh(bt, pid, sd + 2)
				ai._sense()
				ai._decide()
				if String(ai.goal.get("kind", "")) == "ramp":
					yes["ramp"] += 1
			# поворот через 30 м: подготовка и линия входа
			chk.put(bt, C - 30.0, 0.0, 20.0)
			ai = _fresh(bt, pid, sd + 3)
			ai._sense()
			ai._decide()
			if ai.intent == "corner" or ai.intent == "drift":
				var off := 0.0
				for f in 8:
					off = ai._line_offset(0.1)
				if off * ai.corner_dir < -0.3:
					yes["corner_out"] += 1
				elif off * ai.corner_dir > 0.3:
					yes["corner_in"] += 1
			if k == 0:
				line("%s перед поворотом: %.0f м, %.0f°, сторона %+.0f, намерение %s ← %s, сдвиг %.1f м" % [pid, ai.corner_d, rad_to_deg(ai.corner_turn), ai.corner_dir, ai.intent, ai.reason, ai.lane_off])
			chk.put(bt, C - 10.0, 0.0, 21.0)
			ai = _fresh(bt, pid, sd + 4)
			for f in 3:
				ai._sense()
				ai._decide()
			if ai.intent == "drift":
				yes["drift"] += 1
			# лужа на линии через 22 м: объезд или прыжок
			chk.put(bt, S, 0.0, 20.0)
			await chk.phys(1)
			race._hazard("soap", race.track.point(S + 22.0), 1.69, 30.0, null)
			var h: Dictionary = race.hazards[race.hazards.size() - 1]
			ai = _fresh(bt, pid, sd + 5)
			ai._sense()
			ai._decide()
			if ai.intent == "avoid":
				ai._line_offset(0.05)
				if ai.dodge_jump:
					yes["jump_over"] += 1
			race._remove_hazard(h)
			# предметы: ЖЕЛЕЗЯКА с целью в 30 м; ФИЛЬТР без угроз (держит 4 с); МЫЛО — сзади вплотную
			chk.put(o, S + 30.0, 0.0, 18.0)
			ai = _fresh(bt, pid, sd + 6)
			bt.item = "missile"
			ai.hold_t = 1.0
			ai._sense()
			ai._item_decide()
			if ai.item_press:
				yes["missile"] += 1
			chk.put(o, S + 300.0, 0.0, 0.0)
			ai = _fresh(bt, pid, sd + 7)
			bt.item = "filter"
			ai.hold_t = 4.0
			ai._sense()
			ai._item_decide()
			if ai.item_press:
				yes["filter"] += 1
			chk.put(o, S - 8.0, 0.2, 21.0)
			ai = _fresh(bt, pid, sd + 8)
			bt.item = "soap"
			ai.hold_t = 1.0
			ai._sense()
			ai._item_decide()
			if ai.item_press:
				yes["soap"] += 1
			bt.item = ""
			chk.put(o, S + 300.0, 0.0, 0.0)
			# турбо 70 % на прямой без соперников
			bt.turbo = 70.0
			ai = _fresh(bt, pid, sd + 9)
			ai._sense()
			ai._turbo_decide()
			if ai.turbo_hold:
				yes["turbo"] += 1
			# срезка на этот круг
			ai = _fresh(bt, pid, sd + 10)
			if ai._short_choice():
				yes["short"] += 1
		for k2 in yes:
			_tally(k2, pid, int(yes[k2]))
		side_pick[pid] = sides
	# таблица
	var hdr := "ситуация        | " + " | ".join(IDS.map(func(x): return "%-9s" % String(RaceBotProfiles.PROFILES[x]["tag"])))
	line(hdr)
	var differ := 0
	for name in table:
		var row: Dictionary = table[name]
		var vals: Array = IDS.map(func(x): return float(row.get(x, 0.0)))
		line("%-15s | %s" % [name, " | ".join(vals.map(func(v): return "%-9s" % ("%3d %%" % roundi(v * 100.0))))])
		if vals.max() - vals.min() >= 0.4:
			differ += 1
	var T := table
	ok(differ >= 6, "одна ситуация — разные решения: в %d из %d ситуаций доли характеров расходятся на 40 %% и больше" % [differ, table.size()])
	ok(T["attack"]["aggressor"] >= 0.5 and T["attack"]["tactician"] <= 0.05 and T["attack"]["drifter"] <= 0.15, "сосед сбоку: агрессор толкается (%d %%), тактик и дрифтер — нет" % roundi(T["attack"]["aggressor"] * 100))
	ok(T["ramp"]["styler"] >= 0.8 and T["ramp"]["tactician"] <= 0.35 and T["ramp"]["drifter"] <= 0.35, "трамплин: стиляга заходит на его линию (%d %%), тактик и дрифтер — редко" % roundi(T["ramp"]["styler"] * 100))
	ok(T["corner_out"]["drifter"] >= 0.5 and T["corner_out"]["aggressor"] <= 0.2, "поворот: дрифтер заходит широко снаружи (%d %%), агрессор режет внутрь (%d %%)" % [roundi(T["corner_out"]["drifter"] * 100), roundi(T["corner_in"]["aggressor"] * 100)])
	ok(T["drift"]["drifter"] >= 0.7 and T["drift"]["drifter"] > T["drift"]["aggressor"], "занос в повороте: дрифтер %d %%, агрессор %d %%" % [roundi(T["drift"]["drifter"] * 100), roundi(T["drift"]["aggressor"] * 100)])
	ok(T["jump_over"]["styler"] + T["jump_over"]["maniac"] > T["jump_over"]["tactician"] + T["jump_over"]["drifter"] + 0.4, "лужа на линии: стиляга и маньяк прыгают (%d / %d %%), тактик и дрифтер объезжают" % [roundi(T["jump_over"]["styler"] * 100), roundi(T["jump_over"]["maniac"] * 100)])
	ok(T["filter"]["tactician"] <= 0.05 and T["filter"]["maniac"] >= 0.3, "фильтр без угрозы: тактик бережёт (%d %%), маньяк тратит (%d %%)" % [roundi(T["filter"]["tactician"] * 100), roundi(T["filter"]["maniac"] * 100)])
	ok(T["turbo"]["tactician"] <= 0.05 and T["turbo"]["maniac"] >= 0.1, "турбо 70 %% на прямой: тактик копит, маньяк жмёт (%d %%)" % roundi(T["turbo"]["maniac"] * 100))
	var tac_short: float = T["short"]["tactician"]
	ok(tac_short == 0.0 or tac_short == 1.0, "срезка: тактик решает по выгоде пути, а не случайно (%d %%)" % roundi(tac_short * 100))
	var ag_sides: Array = side_pick["aggressor"]
	ok(T["ov_corner"]["aggressor"] >= T["ov_corner"]["tactician"] + 0.4, "медленный перед крутым поворотом: агрессор обгоняет (%d %%), тактик ждёт прямой (%d %%)" % [roundi(T["ov_corner"]["aggressor"] * 100), roundi(T["ov_corner"]["tactician"] * 100)])
	ok(T["overtake"]["aggressor"] >= 0.8 and ag_sides.size() > 0, "медленный впереди: агрессор идёт на обгон (%d %%), стороны — %s" % [roundi(T["overtake"]["aggressor"] * 100), str(ag_sides.slice(0, 6))])
	_park_all()
	await chk.phys(2)

# ================= 2б. обгон в управляемой сцене =================
## Бот догоняет медленного соперника на прямой (соперник — обычный осторожный бот на 58 % предела, только в
## проверке), ИИ ведёт сам: план, сторона, турбо, возврат. Удался — бот впереди на 4 м за 6,5 с игры.
func _overtakes() -> void:
	_park_all()
	await chk.phys(2)
	var bt: RaceRider = _bots()[0]
	var o: RaceRider = _bots()[1]
	var keep_a = bt.ai
	var keep_o = o.ai
	var S := _straight()
	var L: float = race.track.L
	var lats := [-0.6, 0.0, 0.7]
	var pos_n := 0
	var all_n := 0
	var ai_done := 0
	var ai_try := 0
	var walls := 0
	Engine.time_scale = 4.0
	for pid in IDS:
		var won := 0
		var why := {}
		var tr := 0
		var dn := 0
		for k in lats.size():
			chk.put(bt, S, 0.0, 19.0)
			chk.put(o, S + 9.0, float(lats[k]), 13.0)
			bt.turbo = 40.0
			o.turbo = 0.0
			var slow := RaceAI.new()
			slow.setup(o, race, "normal", 500 + k, "tactician")
			slow.cfg["pace"] = 0.58
			o.ai = slow
			o.remove_meta("auto")
			var ai := _fresh(bt, pid, 3000 + k * 13)
			ai.intent_t = 0.0
			bt.ai = ai
			bt.remove_meta("auto")
			var passed := false
			for f in 26:
				await chk.phys(15)
				var lead: float = fposmod(bt.s - o.s + 50.0, L) - 50.0
				if lead > 4.0:
					passed = true
					break
			if passed:
				won += 1
			tr += int(ai.stats["ov_tries"])
			dn += int(ai.stats["overtakes"])
			walls += int(ai.stats["walls"])
			for w in ai.stats["ov_why"]:
				why[w] = int(why.get(w, 0)) + int(ai.stats["ov_why"][w])
			bt.set_meta("auto", RaceInput.new())
			o.set_meta("auto", RaceInput.new())
		pos_n += won
		all_n += lats.size()
		ai_try += tr
		ai_done += dn
		line("обгон в сцене %-9s: впереди %d из %d, ИИ: попыток %d, завершено %d, брошено %s" % [String(RaceBotProfiles.PROFILES[pid]["tag"]), won, lats.size(), tr, dn, str(why)])
	Engine.time_scale = 1.0
	bt.ai = keep_a
	o.ai = keep_o
	ok(pos_n * 2 >= all_n and ai_try > 0 and ai_done * 2 >= ai_try, "обгон медленного на прямой: обогнали %d из %d, ИИ завершил %d из %d начатых обгонов (цель ≥ 50 %%), стен %d" % [pos_n, all_n, ai_done, ai_try, walls])
	_park_all()
	await chk.phys(2)

# ================= 2в. кольца над трамплинами =================
## Бот за 55 м до трамплина с кольцом, ИИ ведёт сам: выбор (стоит ли), линия, отрыв, высота (двойной прыжок).
## Пролёт засчитывает только сама гонка (race._rings_tick).
func _rings() -> void:
	_park_all()
	await chk.phys(2)
	var bt: RaceRider = _bots()[0]
	var keep_a = bt.ai
	var probe := _fresh(bt, "styler", 1)
	var ramps_r: Array = probe.ring_of.keys()
	ramps_r.sort()
	ramps_r = ramps_r.slice(0, 2)
	var by := {}
	Engine.time_scale = 4.0
	for pid in IDS:
		var row := {"tries": 0, "hits": 0, "rings": 0, "abort": 0, "walls": 0, "ramps": 0}
		for j in ramps_r:
			var rp: Dictionary = race.track.ramps[int(j)]
			chk.put(bt, float(rp["s0"]) - 55.0, 0.0, 19.0)
			bt.turbo = 30.0
			var ai := _fresh(bt, pid, 7000 + int(j) * 31)
			ai.intent_t = 0.0
			bt.ai = ai
			bt.remove_meta("auto")
			for f in 20:
				await chk.phys(15)
				if fposmod(bt.s - float(rp["s1"]), race.track.L) < 200.0 and fposmod(bt.s - float(rp["s1"]), race.track.L) > 30.0 and bt.is_on_floor():
					break
			row["tries"] += int(ai.stats["ring_tries"])
			row["hits"] += int(ai.stats["ring_hits"])
			row["rings"] += int(ai.stats["rings"])
			row["abort"] += int(ai.stats["ring_abort"])
			row["walls"] += int(ai.stats["walls"])
			row["ramps"] += int(ai.stats["ramp_ok"])
			bt.set_meta("auto", RaceInput.new())
		by[pid] = row
		line("кольца %-9s: целился %d, пролетел %d (всего пролётов %d), отказ %d, с трамплина %d, стен %d" % [String(RaceBotProfiles.PROFILES[pid]["tag"]), row["tries"], row["hits"], row["rings"], row["abort"], row["ramps"], row["walls"]])
	Engine.time_scale = 1.0
	bt.ai = keep_a
	var st: Dictionary = by["styler"]
	ok(ramps_r.size() > 0 and int(st["tries"]) >= 1 and int(st["hits"]) >= 1, "кольца: стиляга целится и пролетает (%d из %d), пролёт засчитывает гонка" % [int(st["hits"]), int(st["tries"])])
	ok(int(st["tries"]) >= int(by["drifter"]["tries"]) and int(st["tries"]) >= int(by["aggressor"]["tries"]), "к кольцам стиляга стремится чаще дрифтера и агрессора (%d / %d / %d)" % [int(st["tries"]), int(by["drifter"]["tries"]), int(by["aggressor"]["tries"])])
	_park_all()
	await chk.phys(2)

# ================= 3. события перед ботами =================
func _events() -> void:
	var kinds := ["pipe_burst", "falling_cylinders", "janitor", "minibus", "vclass", "vclass"]
	var lats := [-2.6, 0.0, 2.6, -1.3, 1.3]
	var by := {}
	var ki := 0
	for kind in kinds:
		if kind == "vclass" and by.has("vclass") and (by["vclass"] as Array).any(func(x): return int(x["vclass_tries"]) > 0):
			continue
		_park_all()
		await chk.phys(2)
		var zs := _zone_for(kind, float(RaceData.EVENTS["vclass"]["path_min"]) if kind == "vclass" else 0.0)
		var lead := 36.0 if kind == "vclass" else 68.0
		var bots := _bots()
		var before := {}
		for k in bots.size():
			var bt: RaceRider = bots[k]
			chk.put(bt, zs - lead - k * 8.0, lats[k % lats.size()], 19.0)
			bt.remove_meta("auto")
			bt.ai.rec_t = 0.0
			bt.ai.goal = {}
			bt.ai.ev_seen.clear()
			bt.ai.vc_tries.clear()
			bt.ai.rolled.clear()
			before[bt] = (bt.ai.stats as Dictionary).duplicate(true)
		await chk.phys(2)
		ki += 1
		var e: RaceEvent = ev.start(kind, zs, 4242 + ki * 17, ev._params(kind), race.t)
		var frames := 720 if kind == "vclass" else 440
		if kind == "vclass":
			for q in 6:
				await chk.phys(frames / 6)
				for bt in bots:
					if String(bt.ai.prof["id"]) in ["styler", "maniac"]:
						var a: RaceAI = bt.ai
						var rear: Vector3 = e.car_xf.origin - e.car_xf.basis.z * 3.08
						line("  V-Class %.1f с: %s стадия %s, цель %s, намерение %s ← %s, до кормы %.1f м, поперёк %.1f м, на крыше %s" % [q * frames / 360.0, a.prof["tag"], e.stage, String(a.goal.get("kind", "—")), a.intent, a.reason, (rear - bt.global_position).dot(bt.fwd()), a._lat_at(e.car_xf.origin) - a.my_lat, e.on_roof(bt)])
		else:
			await chk.phys(frames)
		var rows: Array = []
		for bt in bots:
			var a: Dictionary = bt.ai.stats
			var b: Dictionary = before[bt]
			var dd := {}
			for key in ["hits", "dodges", "jump_over", "clears", "jet_tries", "jet_launch", "vclass_tries", "vclass_roof", "vclass_fail", "vclass_pass", "tricks", "tricks_landed", "brake_for"]:
				dd[key] = int(a[key]) - int(b[key])
			dd["pid"] = String(bt.ai.prof["id"])
			rows.append(dd)
			line("%-17s %-9s | удар %d, объезд %d, прыжок через %d, перепрыгнул %d, тормоз %d | струя %d/%d | V-Class: крыша %d из %d попыток, неудач %d, обогнал %d | трюков %d, докрутил %d" % [kind, String(bt.ai.prof["tag"]),
				dd["hits"], dd["dodges"], dd["jump_over"], dd["clears"], dd["brake_for"], dd["jet_launch"], dd["jet_tries"], dd["vclass_roof"], dd["vclass_tries"], dd["vclass_fail"], dd["vclass_pass"], dd["tricks"], dd["tricks_landed"]])
		if by.has(kind):
			# вторая машина — только если на первую никто не пробовал (решение «иногда» — случайное)
			for i in rows.size():
				for key in rows[i]:
					if key != "pid":
						by[kind][i][key] = int(by[kind][i][key]) + int(rows[i][key])
		else:
			by[kind] = rows
		if is_instance_valid(e):
			e.cleanup()
		ev.active.erase(e)
		for bt in bots:
			bt.set_meta("auto", RaceInput.new())
	var R := func(kind: String, pid: String) -> Dictionary:
		for row in by[kind]:
			if row["pid"] == pid:
				return row
		return {}
	var reacted := 0
	var hit_n := 0
	for kind in ["falling_cylinders", "janitor", "minibus"]:
		for row in by[kind]:
			reacted += int(row["dodges"]) + int(row["jump_over"]) + int(row["brake_for"])
			hit_n += int(row["hits"])
	ok(reacted >= 6, "баллоны, дворник, маршрутка: боты реагируют (объездов, прыжков и торможений %d, ударов %d)" % [reacted, hit_n])
	var st: Dictionary = R.call("pipe_burst", "styler")
	var dr: Dictionary = R.call("pipe_burst", "drifter")
	ok(int(st["jet_tries"]) >= 1 and int(dr["jet_launch"]) == 0, "труба: стиляга едет в струю (попыток %d, подбросило %d), дрифтер объезжает" % [int(st["jet_tries"]), int(st["jet_launch"])])
	var vc_try := 0
	var vc_bad := false
	for row in by["vclass"]:
		vc_try += int(row["vclass_tries"])
		if int(row["vclass_tries"]) > RaceAI.VC_TRIES:
			vc_bad = true
		if row["pid"] in ["aggressor", "drifter", "tactician"] and int(row["vclass_tries"]) > 0:
			vc_bad = true
	var vs: Dictionary = R.call("vclass", "styler")
	var vm: Dictionary = R.call("vclass", "maniac")
	ok(vc_try >= 1 and not vc_bad, "V-Class: запрыгивают только стиляга и маньяк (попыток %d / %d, на крыше %d / %d), не больше %d раз на машину, остальные обгоняют" % [int(vs["vclass_tries"]), int(vm["vclass_tries"]), int(vs["vclass_roof"]), int(vm["vclass_roof"]), RaceAI.VC_TRIES])

# ================= 4. гонка =================
func _race() -> void:
	var cfg := RaceMenu.config("single")
	cfg["track"] = "irkutsky_trakt"
	cfg["laps"] = 2
	cfg["weather"] = "clear"
	cfg["happenings"] = true
	cfg["level"] = "normal"
	cfg["seed"] = 8128
	chk.main.start_race(cfg)
	await chk.until(func(): return chk.main.race != null and is_instance_valid(chk.main.race) and chk.main.race.go, 1800)
	race = chk.main.race
	ev = race.track_events
	race.weather.happen_on = false
	var L := race.local
	L.ai = RaceAI.new()
	L.ai.setup(L, race, "normal", 77)                # игрок — обычный бот без характера (только чтобы гонка шла)
	var who: Array = []
	for bt in _bots():
		who.append("%s=%s" % [bt.title, String(bt.ai.prof["tag"])])
	line("гонка 2 круга, зерно 8128: " + ", ".join(who))
	Engine.time_scale = 4.0
	var pace_ok := true
	var turbo_ok := true
	var top := 0.0
	var game_t := 0.0
	while game_t < 260.0:
		await chk.phys(30)
		game_t += 0.5
		for bt in _bots():
			if not is_equal_approx(bt.pace, 1.0):
				pace_ok = false
			if bt.turbo > 100.01:
				turbo_ok = false
			top = maxf(top, bt.speed)
		if _bots().all(func(b): return b.finished):
			break
	Engine.time_scale = 1.0
	var bots := _bots()
	var fin := bots.filter(func(b): return b.finished)
	ok(fin.size() == bots.size(), "все %d ботов финишировали (за %.0f с игры)" % [bots.size(), race.t])
	var S := {}
	var items_ok := true
	var flips := 0
	for bt in bots:
		print((bt.ai as RaceAI).summary_line())
		var s: Dictionary = bt.ai.stats
		S[String(bt.ai.prof["id"])] = s
		var used := 0
		for k in s["items"]:
			used += int(s["items"][k])
		if used > int(s.get("item_get", 0)):
			items_ok = false
		flips += int(s["ov_flip"])
		line("%s %s: решений %d, смен намерения %d, время по намерениям %s" % [bt.title, String(s["tag"]), int(s["decisions"]), int(s["switches"]),
			str((s["intent_t"] as Dictionary).keys().map(func(k): return "%s %.0f с" % [k, float(s["intent_t"][k])]))])
		line("   предметы: %s; брошенные обгоны: %s" % [str(s["item_why"]), str(s["ov_why"])])
		line("   стены по намерениям: %s; застревал: %s" % [str(s["wall_by"]), str(s["stuck_at"])])
	var tries := 0
	var done := 0
	for id in S:
		tries += int(S[id]["ov_tries"])
		done += int(S[id]["overtakes"])
	ok(flips <= 2, "обгоны без перекладок: попыток %d, удалось %d, повторов с другой стороны %d" % [tries, done, flips])
	ok(int(S["drifter"]["drift_boosts"]) >= 3 and int(S["drifter"]["drift_boosts"]) >= int(S["aggressor"]["drift_boosts"]), "дрифтер заносит: заносов %d, выходов с ускорением %d (макс. ур. %d), перекладок %d; у агрессора выходов %d" % [
		int(S["drifter"]["drifts"]), int(S["drifter"]["drift_boosts"]), int(S["drifter"]["drift_max"]), int(S["drifter"]["drift_links"]), int(S["aggressor"]["drift_boosts"])])
	var sty: Dictionary = S["styler"]
	ok(int(sty["tricks"]) >= 2 and int(sty["tricks_landed"]) >= 1 and int(sty["max_rank"]) >= 0, "стиляга крутит настоящие трюки: начато %d, докручено %d, сорвано %d, двойных %d; лучший ранг %s" % [
		int(sty["tricks"]), int(sty["tricks_landed"]), int(sty["trick_fails"]), int(sty["double_jumps"]), String(RaceStyleData.RANKS[int(sty["max_rank"])]["id"]) if int(sty["max_rank"]) >= 0 else "—"])
	ok(int(sty["tricks"]) >= int(S["tactician"]["tricks"]), "трюков у стиляги (%d) не меньше, чем у тактика (%d)" % [int(sty["tricks"]), int(S["tactician"]["tricks"])])
	var tac: Dictionary = S["tactician"]
	var gain: float = bots[0].ai.short_gain
	if gain > 6.0:
		# срезка короче — тактик выбирает её каждый круг; закрытый шлагбаум (виден его этап) — едет по трассе, а не
		# ломится: такой круг тоже верное решение
		ok(int(tac["shortcuts"]) >= 1 or int(tac["short_skip"]) >= race.laps, "тактик едет срезкой — она короче на %.0f м: %d раз (шлагбаум был закрыт перед ним %d раз — ехал по трассе)" % [gain, int(tac["shortcuts"]), int(tac["short_skip"])])
	else:
		ok(int(tac["shortcuts"]) == 0 or bool(race.track_events.short_forced()), "срезка не короче (%.0f м) — тактик едет по трассе (срезок %d)" % [gain, int(tac["shortcuts"])])
	var rec := 0
	var bad := 0
	for id in S:
		rec += int(S[id]["stuck"]) + int(S[id]["recoveries"])
		bad += int(S[id]["hits"]) + int(S[id]["walls"]) + int(S[id]["spins"])
	ok(fin.size() == bots.size(), "ошибки и восстановление: ударов, стен и разворотов %d, выбирался и приходил в себя %d раз — все доехали" % [bad, rec])
	# одна ошибка в одном месте не повторяется раз за разом: застреваний в одной корзине 12 м — не больше двух
	var rep_worst := 0
	var rep_who := ""
	for id in S:
		var bins := {}
		for st in S[id]["stuck_at"]:
			var sv := float(String(st).split(" ")[0].substr(1))
			var b := "%d" % int(sv / 12.0)
			bins[b] = int(bins.get(b, 0)) + 1
		for b in bins:
			if int(bins[b]) > rep_worst:
				rep_worst = int(bins[b])
				rep_who = String(S[id]["tag"])
	ok(rep_worst <= 2, "застревания не повторяются в одном месте: худший случай %d раз%s" % [rep_worst, (" (" + rep_who + ")") if rep_worst > 0 else ""])
	var ovt := 0
	var ovd := 0
	var walls_all := 0
	var stuck_all := 0
	for id in S:
		ovt += int(S[id]["ov_tries"])
		ovd += int(S[id]["overtakes"])
		walls_all += int(S[id]["walls"])
		stuck_all += int(S[id]["stuck"])
	line("гонка V2: обгонов %d из %d (%d %%), стен %d, застреваний %d" % [ovd, ovt, roundi(100.0 * ovd / maxf(1.0, ovt)), walls_all, stuck_all])
	for id in IDS:
		var q: Dictionary = S[id]
		line("V2 %-9s | место %d | обгоны %d/%d | стены %d (в заносе %d) | застревал %d | заносы %d, с ускорением %d, брошено у стены %d | трюки %d, докручено %d, сорвано %d | кольца %d/%d, всего %d | ранг %s | V-Class %d/%d, струя %d/%d | пути %s" % [
			String(q["tag"]), int(bots.filter(func(b): return String(b.ai.prof["id"]) == id)[0].rank), int(q["overtakes"]), int(q["ov_tries"]), int(q["walls"]), int(q["drift_walls"]), int(q["stuck"]),
			int(q["drifts"]), int(q["drift_boosts"]), int(q["drift_abort"]), int(q["tricks"]), int(q["tricks_landed"]), int(q["trick_fails"]),
			int(q["ring_hits"]), int(q["ring_tries"]), int(q["rings"]), String(RaceStyleData.RANKS[int(q["max_rank"])]["id"]) if int(q["max_rank"]) >= 0 else "—",
			int(q["vclass_roof"]), int(q["vclass_tries"]), int(q["jet_launch"]), int(q["jet_tries"]), str(q["route"])])
	ok(pace_ok and turbo_ok and items_ok, "без скрытых преимуществ: предел скорости ботов всё время ×1, турбо ≤ 100, предметов не больше, чем коробок (макс. скорость бота %.1f м/с)" % top)
	var rk: Array = []
	for bt in bots:
		rk.append("%d. %s (%s)" % [bt.rank, bt.title, String(bt.ai.prof["tag"])])
	rk.sort()
	line("места: " + ", ".join(rk))
