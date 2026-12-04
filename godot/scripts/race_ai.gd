## Бот-гонщик (ADVANCED BOT PERSONALITIES V1): выдаёт RaceInput на шаг — тот же ввод, что у игрока. Никаких
## телепортов, подталкиваний, лишних предметов и поправок к пределу скорости: физика, турбо, предметы и стиль —
## общие (RaceRider.simulate, race.use_item, RaceStyle).
##
## Устройство — два слоя:
##  1) ведущее намерение (одно): cruise — своя линия, corner — подготовка к повороту, drift — занос, overtake —
##     обгон, avoid — объезд или прыжок через опасность, attack — толчок соседа, jump — заход на трамплин, струю,
##     крышу V-Class или прыжок ради трюка, recover — прийти в себя после удара или выбраться. Выбор — по
##     полезности (utility): у каждого намерения оценка из обстановки × вес характера (RaceBotProfiles.w) + шум
##     характера. Пересматривается раз в react секунд (время реакции), держится не меньше HOLD и меняется, только
##     если новое лучше на SWITCH, — без дёрганья каждый кадр;
##  2) решения поверх: турбо (стратегия характера), предмет (по виду предмета и обстановке), трюк в воздухе (по
##     оставшемуся полёту), путь (срезка), — на тех же пересмотрах.
## Ошибки — естественные: позднее замечание события (реакция), дрожь руля (точность), неверная оценка полёта
## и момента прыжка, поздний тормоз, ранний турбо, неточный выход из заноса — по вероятности характера, без
## искусственных остановок. Видит только то, что видно: события — с их видимой стадии и не дальше SEE м.
## Диагностика — stats / summary(), печать решений — RaceAI.DEBUG (ключ --bot-debug), в HUD не выводится.
##
## V2: начатый обгон держится (перебивают только опасность и восстановление), план обгона — по догону (свой предел,
## мешок, турбо), ширине дороги на всём пути и прогнозу линии соперника; после обгона не подрезает. Трамплины —
## заход по их линии с запасом времени, отказ вместо удара в боковину, кольцо над полётом — цель (высоту правит
## двойной прыжок; в воздухе руль только поворачивает корпус, как у игрока). Занос следит за краями дороги.
## Память ошибок по месту (fail_mem): там, где уже бился или застревал, едет медленнее и ближе к середине.
## Навигационная разметка трассы для ИИ — RaceData.TRACKS[...]["ai_zones"] (дрифт-зона).
class_name RaceAI
extends RefCounted

const INTENTS := ["cruise", "corner", "drift", "overtake", "avoid", "attack", "jump", "recover"]
## минимум, сколько держится намерение, с
const HOLD := {"cruise": 0.35, "corner": 0.5, "drift": 0.4, "overtake": 1.2, "avoid": 0.45, "attack": 0.6,
	"jump": 0.6, "recover": 0.4}
const SWITCH := 0.12             # новое намерение лучше текущего на столько — тогда смена
const SEE := 85.0                # дальше (м по пути) событий не видно
const LOOK_T := 2.4              # на сколько секунд вперёд оценивает опасность
const ATTACK_CD := 4.5           # пауза между толчками, с
const ATTACK_CD_LOCAL := 11.0    # игрока толкает не чаще
const ATTACK_T := 0.85           # сколько длится толчок, с
const VC_TRIES := 2              # попыток запрыгнуть на одну машину; не вышло — обгоняет
const OV_MAX_T := 10.0           # обгон дольше — бросает (обычно раньше: свой срок по оценке догона)
const FAIL_BIN := 12.0           # память ошибок: корзина по пути, м
static var DEBUG := false        # --bot-debug: решения и итоги в вывод (только разработка)

var r                            # RaceRider
var race                         # race.gd
var track: RaceTrack
var cfg: Dictionary              # уровень сложности (RaceData.BOTS): мастерство
var prof: Dictionary             # характер (RaceBotProfiles): приоритеты и риск
var style := {}                  # = prof (совместимость со старым полем)
var rng := RandomNumberGenerator.new()

# решение
var intent := "cruise"
var reason := "старт"
var intent_t := 0.0
var think_t := 0.0
var util := {}

# восприятие (кэш на пересмотр)
var right := Vector3.RIGHT
var half_w := 5.0
var my_lat := 0.0
var ahead_r = null
var ahead_d := 0.0
var ahead_lat := 0.0
var ahead_v := 0.0
var side_r = null
var side_lat := 0.0
var behind_r = null
var behind_d := 0.0
var behind_lat := 0.0
var corner_d := 999.0            # до ближайшего поворота, м
var corner_turn := 0.0           # сколько он поворачивает, рад
var corner_dir := 0.0            # +1 — вправо (по right), −1 — влево
var next_d := 999.0              # следующий поворот после него
var next_dir := 0.0
var straight := 0.0              # прямой дороги впереди, м
var threat := {}                 # ближайшая опасность на линии
var ev_seen := {}                # uid события → когда заметил (race.t)
var goal := {}                   # прыжок: {kind: ramp | jet | vclass | hop, lat, e, uid}

# линия
var lane_off := 0.0              # желаемый сдвиг поперёк, м
var wander := 0.0
var wander_t := 0.0
var noise := 0.0
var noise_v := 0.0
var steer_amt := 0.1             # дрожь руля (уровень × точность)
var err_p := 0.05                # вероятность ошибки на решение
var corner_k := 0.92
var drift_k := 0.5

# обгон
var ov_r = null
var ov_side := 0.0
var ov_t := 0.0
var ov_cool := 0.0
var ov_block := 0.0
var ov_last = null
var ov_last_side := 0.0
var ov_last_t := -9.0
# атака
var atk_r = null
var atk_t := 0.0
var atk_cool := 0.0
var atk_local_cool := 0.0
# уклонение
var dodge_key := ""
var dodge_side := 0.0
var dodge_jump := false
var dodge_jumped := false
# занос
var drift_want := false
var drift_lvl_goal := 1
var relink := false
var exit_t := 0.0
# срезка
var shortcut_lap := -99
var go_short := false
var short_gain := 0.0
var was_short := false
var skip_lap := -99
# ошибки и тормоз
var late_t := 0.0
var corner_seen := 0.0
var early_turbo := false
# турбо
var turbo_hold := false
# прыжки и трюки
var jump_hold_t := 0.0
var jump_cd := 0.0
var air_on := false
var air_err := 0.0
var air_tricks := true
var dj_used := false
var last_modes: Array = []
var vc_tries := {}
var vc_jump_t := -1.0
var vc_uid := -1
var hop_t := 5.0
var roof_t := 0.0
# восстановление
var back_t := 0.0
var rec_t := 0.0
var hold_t := 0.0                # сколько держит предмет
var item_press := false
var item_why := ""

var rolled := {}                 # решение «один раз на объект»: ключ → да/нет (иначе бросок на каждом пересмотре)
var vc_prev := {}                # uid V-Class → где была машина относительно меня (для «обогнал»)

# V2
var zones: Array = []            # навигационная разметка трассы для ИИ: [{kind, s0, s1}]
var in_drift_zone := false
var ramp_rows: Array = []        # трамплины: [{lat, hw, full}] — где поперёк и есть ли боковые стенки (full — во всю ширину)
var ring_of := {}                # номер трамплина → номер кольца над его полётом
var ring_lat := {}               # номер кольца → сдвиг поперёк, м
var ring_goal := -1              # кольцо, в которое летит (с отрыва до приземления)
var fail_mem := {}               # корзина места → сколько раз ошибся там (стена, застревание)
var careful_lap := {}
var careful := false             # впереди место прошлых ошибок: медленнее, ближе к середине, без турбо
var ov_plan := {}                # оценка обгона: сторона, догон, время
var ov_need_t := 3.0
var ov_pause := false            # обгон приостановлен объездом опасности
var ov_swapped := false
var ov_stall := 0
var ov_prog_t := 0.0
var ov_prog_along := 0.0
var ov_rival_fail := {}          # соперник → брошенных обгонов подряд (не долбиться в одно и то же)
var merge_r = null               # кого только что обогнал: не подрезать, пока не отстал на корпус
var atk_mode := "press"          # press — прижимает без касания, bump — толчок (сосед у края)
var fork_lap := -99
var grind_t := 0.0
var drift_saved := false
var ramp_squeeze := false        # стоит на краю трамплина с боковинами (ни на нём, ни сбоку) — сбавить
var vc_fall := false             # V-Class рядом: отстать, чтобы зайти на крышу с кормы

var stats := {}

func setup(rider, rc, level: String, seed_v: int, profile_id := "") -> void:
	r = rider
	race = rc
	track = rc.track
	cfg = (RaceData.BOTS.get(level, RaceData.BOTS["normal"]) as Dictionary).duplicate()
	prof = RaceBotProfiles.make(profile_id)
	style = prof
	rng.seed = seed_v
	var precision := float(prof["precision"])
	steer_amt = float(cfg["noise"]) * (0.4 + (1.0 - precision) * 2.0)
	err_p = clampf(float(prof["err"]) + float(cfg["late"]) * 0.5, 0.0, 0.5)
	corner_k = float(cfg["corner"]) + float(prof["corner"])
	drift_k = clampf(float(prof["drift"]) * (0.45 + float(cfg["drift"]) * 0.6), 0.0, 1.0)
	wander = rng.randf_range(-1.0, 1.0) * float(prof["wander"])
	wander_t = rng.randf_range(1.0, 3.0)
	hop_t = rng.randf_range(3.0, 6.0)
	think_t = rng.randf_range(0.0, float(prof["react"]))     # боты думают не в один кадр
	if track.SP.size() > 1:
		short_gain = fposmod(track.short_to - track.short_from, track.L) - track.SL
	_track_meta()
	if not DEBUG and OS.get_cmdline_user_args().has("--bot-debug"):
		DEBUG = true
	stats = {"profile": String(prof["id"]), "tag": String(prof["tag"]), "decisions": 0, "switches": 0,
		"intent_t": {}, "intent_n": {}, "why": {}, "overtakes": 0, "ov_tries": 0, "ov_abort": 0, "ov_flip": 0,
		"ov_side_change": 0, "ov_why": {}, "wall_by": {}, "stuck_at": [], "attacks": 0, "attacks_local": 0, "drifts": 0, "drift_boosts": 0, "drift_links": 0,
		"drift_max": 0, "items": {}, "item_why": {}, "tricks": 0, "tricks_landed": 0, "trick_fails": 0,
		"double_jumps": 0, "jumps": 0, "hops": 0, "rings": 0, "shortcuts": 0, "short_skip": 0, "vclass_tries": 0,
		"vclass_roof": 0, "vclass_fail": 0, "vclass_pass": 0, "jet_tries": 0, "jet_launch": 0, "dodges": 0,
		"jump_over": 0, "clears": 0, "brake_for": 0, "hits": 0, "walls": 0, "bumps": 0, "spins": 0,
		"respawns": 0, "recoveries": 0, "stuck": 0, "err_late": 0, "err_turbo": 0, "err_drift": 0,
		"err_jump": 0, "turbo_uses": 0, "max_rank": -1,
		"ring_tries": 0, "ring_hits": 0, "ring_abort": 0, "ring_dj": 0, "ramp_tries": 0, "ramp_ok": 0, "ramp_abort": 0,
		"drift_abort": 0, "drift_save": 0, "drift_walls": 0, "zone_drifts": 0, "zone_walls": 0, "rams": 0, "press": 0,
		"careful": 0, "route": {}, "ov_pause": 0, "ov_turbo": 0, "ov_resume": 0}

## разметка трассы для ИИ: дрифт-зоны, линии трамплинов и кольца над ними (геометрию не меняет)
func _track_meta() -> void:
	for z in track.data.get("ai_zones", []):
		var a := track.S[track.nearest_main(RaceTrack._v(z["from"]))]
		var b := track.S[track.nearest_main(RaceTrack._v(z["to"]))]
		zones.append({"kind": String(z["kind"]), "s0": a, "s1": b})
	var rows: Array = track.data.get("ramps", [])
	for k in track.ramps.size():
		var row: Dictionary = rows[k] if k < rows.size() else {}
		ramp_rows.append({"lat": float(row.get("lat", 0.0)), "hw": float(row.get("width", 0.0)) * 0.5, "full": not row.has("width")})
	for k in track.rings.size():
		var rg: Dictionary = track.rings[k]
		var i := track.at_s(float(rg["s"]))
		ring_lat[k] = ((rg["pos"] as Vector3) - track.P[i]).dot(track.T[i].cross(Vector3.UP).normalized())
		for j in track.ramps.size():
			if fposmod(float(rg["s"]) - float(track.ramps[j]["s1"]), track.L) < 15.0:
				ring_of[j] = k

func _in_zone(kind: String, s: float) -> bool:
	for z in zones:
		if String(z["kind"]) == kind and fposmod(s - float(z["s0"]), track.L) <= fposmod(float(z["s1"]) - float(z["s0"]), track.L):
			return true
	return false

# ---------------- главный шаг ----------------
func think(dt: float) -> RaceInput:
	var inp := RaceInput.new()
	var P := RaceData.PHYS
	var spd: float = r.speed
	var pos: Vector3 = r.global_position
	_timers(dt)
	ramp_squeeze = false
	think_t -= dt
	if think_t <= 0.0:
		think_t = float(prof["react"]) * rng.randf_range(0.8, 1.2)
		_sense()
		_decide()
		_turbo_decide()
		_item_decide()
	# срезка: решение раз на круг, перед развилкой (тактик считает выгоду, остальные — по характеру)
	if shortcut_lap != r.lap:
		shortcut_lap = r.lap
		go_short = _short_choice()
	var want_short: bool = go_short and (r.on_short or race.track_events == null or race.track_events.short_ok(r))
	if go_short and not want_short and not r.on_short and skip_lap != r.lap and fposmod(track.short_from - r.s, track.L) < 30.0:
		skip_lap = r.lap                          # шлагбаум закроется до подъезда — едет по трассе
		stats["short_skip"] = int(stats["short_skip"]) + 1
	# обрушение главной дороги за развилкой — только через срезку
	if race.track_events != null and race.track_events.must_short(r):
		want_short = true
	if r.on_short and not was_short:
		stats["shortcuts"] = int(stats["shortcuts"]) + 1
		fork_lap = r.lap
		_route("срезка" + (" (обрушение)" if race.track_events != null and race.track_events.must_short(r) else ""))
	was_short = r.on_short
	if track.SP.size() > 1 and not r.on_short and fork_lap != r.lap:
		var past := fposmod(r.s - track.short_from, track.L)
		if past > 6.0 and past < 40.0:
			fork_lap = r.lap
			_route("трасса" + (" (шлагбаум)" if skip_lap == r.lap else ""))
	var look := 5.5 + absf(spd) * 0.55
	var target: Vector3
	var near_split: float = fposmod(track.short_from - r.s, track.L)
	var irkutsky := track.id == "irkutsky_trakt"
	var branch_entry := near_split < 16.0
	if irkutsky:
		branch_entry = near_split < 30.0 or near_split > track.L - 17.0
	var guide_s: float = r.s
	var main_fork := false
	var fork_side := 0.0
	if irkutsky and track.SP.size() > 1 and not want_short:
		var projected := int(r.proj.get("main_i", track.at_s(guide_s)))
		var projected_s := track.S[projected]
		var fork := fposmod(projected_s - track.short_from + track.L * 0.5, track.L) - track.L * 0.5
		main_fork = fork > -36.0 and fork < 43.0 and float(r.proj.get("ss", 0.0)) < 18.0
		if main_fork:
			guide_s = projected_s
			var other := track.short_point(15.0)
			var line := track.at_s(track.short_from + 15.0)
			fork_side = signf((track.SP[other] - track.P[line]).dot(track.T[line].cross(Vector3.UP)))
	var taking_branch: bool = track.SP.size() > 1 and ((r.on_short and not main_fork) or (want_short and branch_entry))
	var line_off := _line_offset(dt)
	if taking_branch:
		if irkutsky:
			look = minf(look, 10.4)
		var ss: float = float(r.proj.get("ss", 0.0)) if r.on_short else 0.0
		var signed_split := near_split - track.L if irkutsky and near_split > track.L * 0.5 else near_split
		var want_ss := ss + look if r.on_short else maxf(4.0, look - signed_split)
		if want_ss >= track.SL:
			var i := track.at_s(track.short_to + (want_ss - track.SL))
			target = track.P[i]
		else:
			var k := track.short_point(want_ss)
			target = track.SP[k]
			# на узкой срезке — только объезд опасности, без своей линии
			if r.on_short and intent == "avoid":
				var rt := track.ST[k].cross(Vector3.UP).normalized()
				target += rt * clampf(line_off, -track.short_w * 0.5 + 1.0, track.short_w * 0.5 - 1.0)
	else:
		var i := track.at_s(guide_s + (minf(look, 11.0) if main_fork else look))
		var rgt: Vector3 = track.T[i].cross(Vector3.UP)
		var hw: float = track.W[i] * 0.5 - 1.2
		var off := line_off
		if main_fork:
			off = -fork_side * 1.65
		elif irkutsky and track.W[i] < 13.0 and intent in ["cruise", "corner", "drift"]:
			off *= 0.40
		if careful and intent in ["cruise", "corner", "drift"]:
			off *= 0.4                            # здесь уже ошибался — ближе к середине
		if not main_fork:
			off = _ramp_guard(off, guide_s)
		off = clampf(off, -hw, hw)
		target = track.P[i] + rgt * off
	# тупик перед провалом (обрушение): назад к развилке и на срезку, без петель в закрытом куске
	if race.track_events != null and race.track_events.dead_end(r) and track.SP.size() > 1:
		target = track.SP[track.short_point(10.0)]
		if intent != "recover":
			_set_intent("recover", "тупик: обрушение, назад к развилке")
	# руль: угол до точки
	var to := target - pos
	var desired := atan2(to.x, to.z)
	var travel_yaw := atan2(r.vdir.x, r.vdir.z)
	var aim_yaw: float = lerp_angle(r.heading, travel_yaw, 0.45) if spd > 4.0 else r.heading
	var steer := clampf(-angle_difference(aim_yaw, desired) * 2.4, -1.0, 1.0)
	if r.drifting:
		steer = r.steer_for_rate(-angle_difference(travel_yaw, desired) * 2.2)
	noise_v += rng.randf_range(-1.0, 1.0) * dt * 6.0
	noise_v = clampf(noise_v, -1.0, 1.0) * (1.0 - dt * 1.5)
	noise = lerpf(noise, noise_v, dt * 3.0)
	steer = clampf(steer + noise * steer_amt, -1.0, 1.0)
	# скорость: перед крутым поворотом — медленнее (поздний тормоз — ошибка)
	var look_d := 10.0 + absf(spd) * 0.9
	var turn := track.turn_ahead(guide_s, look_d)
	var vmax: float = float(P["vmax"]) * float(cfg["pace"]) * (race.weather.mod("bot") if race.weather != null else 1.0)
	var kappa := maxf(turn / look_d, 0.001)
	if irkutsky and taking_branch:
		var u := float(r.proj.get("ss", 0.0))
		var s0 := track.short_point(u)
		var s1 := track.short_point(u + 12.0)
		var s2 := track.short_point(u + 23.0)
		turn = track.ST[s0].angle_to(track.ST[s1])
		kappa = maxf(0.001, maxf(turn / 12.0, track.ST[s1].angle_to(track.ST[s2]) / 11.0))
	elif irkutsky:
		for ahead in [0.0, 7.0, 14.0]:
			kappa = maxf(kappa, track.turn_ahead(guide_s + ahead, 9.0) / 9.0)
	var grip: float = race.weather.mod("grip") if race.weather != null else 1.0
	var steering_limit := RaceRider.steer_rate_at(vmax) * 0.8 / kappa
	var traction_limit := sqrt(float(P["lateral_accel"]) * sqrt(grip) / kappa)
	var safe := minf(steering_limit, traction_limit) * corner_k
	if (drift_want or r.drifting) and not (irkutsky and taking_branch):
		# занос держит скорость, но на узкой дороге и в тугом повороте — меньше (иначе вынесет в стену)
		var wi: float = track.width(guide_s + 8.0)
		safe += clampf((wi - 8.5) * 0.75, 0.0, 3.0) * clampf(1.25 - kappa * 9.0, 0.35, 1.0)
	if main_fork:
		safe = minf(safe, 14.4)
	elif irkutsky and taking_branch:
		safe = minf(safe, 17.5)
	var tgt_speed := minf(vmax, safe)
	if turn > 0.7 and corner_seen <= 0.0:
		corner_seen = 2.5
		if rng.randf() < err_p:
			late_t = 0.45                          # ошибка: поздно начал тормозить
			stats["err_late"] = int(stats["err_late"]) + 1
	corner_seen = maxf(0.0, corner_seen - dt)
	late_t = maxf(0.0, late_t - dt)
	tgt_speed = _intent_speed(tgt_speed)
	if careful:
		tgt_speed *= 0.84
	if ramp_squeeze:
		tgt_speed = minf(tgt_speed, 12.0)
	# скорость режет поворот или обстановка, а не предел пылесоса: только тогда тормоз и отказ от турбо
	# (V1 тормозил и выше предела после ускорения — терял разгон турбо, заноса и колец на прямой)
	var limited := tgt_speed < vmax - 0.5
	if turbo_hold and not early_turbo and ((limited and spd > tgt_speed + 1.5) or careful):
		turbo_hold = false
	if limited and spd > tgt_speed + 2.0 and late_t <= 0.0 and (not r.boosting() or spd > tgt_speed + 6.0):
		inp.throttle = 0.0
		inp.brake = 0.7 if spd < tgt_speed + 6.0 else 1.0
	elif limited and spd > tgt_speed:
		inp.throttle = 0.35
	else:
		inp.throttle = 1.0
	steer = _drift_input(inp, steer, turn, spd)
	# турбо (решение — на пересмотре; здесь только выключение перед поворотом)
	if turbo_hold and (r.turbo < 8.0 or (irkutsky and (taking_branch or main_fork))):
		turbo_hold = false
	if turbo_hold and not early_turbo and corner_d < spd * 0.9 and corner_turn > 0.45:
		turbo_hold = false
	inp.boost = turbo_hold
	_jump_input(inp, dt)
	# в воздухе руль только поворачивает корпус (как у игрока): выровнять его по полёту — посадка без юза
	if not r.is_on_floor() and r.trick_t <= 0.0 and r.air_t > 0.08:
		var fly_yaw := atan2(r.vdir.x, r.vdir.z)
		steer = clampf(-angle_difference(r.heading, lerp_angle(fly_yaw, desired, 0.3)) * 2.0, -1.0, 1.0)
	if not r.is_on_wall():
		grind_t = 0.0
	# застрял: сдать назад и вывернуть
	if back_t > 0.0:
		back_t -= dt
		inp.throttle = 0.0
		inp.brake = 1.0
		inp.boost = false
		inp.drift = false
		steer = -steer
	elif race.go and absf(spd) < 0.8 and race.t > 2.0 and r.spin_t <= 0.0 and r.wall_push.length_squared() < 0.64:
		late_t = 0.0
		if r.is_on_wall():
			# Нужно отъехать дальше радиуса препятствия, чтобы снова увидеть путь объезда.
			back_t = 1.65
			_note_stuck()
		elif rng.randf() < dt * (0.6 + float(prof["recover"]) * 1.2):
			back_t = 0.9
			_note_stuck()
	elif race.go and race.t > 2.0 and r.is_on_wall() and absf(spd) < 5.0 and r.spin_t <= 0.0:
		# трётся о стену на малой скорости — тоже застрял: отъехать и сменить линию, а не давить в стену
		grind_t += dt
		if grind_t > 1.0:
			grind_t = 0.0
			back_t = 1.0
			_note_stuck()
	elif intent == "recover" and rec_t > 0.0:
		inp.throttle = minf(inp.throttle, lerpf(0.55, 1.0, float(prof["recover"])))
		inp.boost = false
	inp.steer = steer
	# предметы: нажатие — один шаг
	if r.item != "":
		hold_t += dt
		if item_press and r.item_cd <= 0.0 and r.spin_t <= 0.0:
			inp.item = true
			item_press = false
	else:
		hold_t = 0.0
		item_press = false
	return inp.sanitize()

func _timers(dt: float) -> void:
	intent_t += dt
	var it: Dictionary = stats["intent_t"]
	it[intent] = float(it.get(intent, 0.0)) + dt
	ov_cool = maxf(0.0, ov_cool - dt)
	atk_cool = maxf(0.0, atk_cool - dt)
	atk_local_cool = maxf(0.0, atk_local_cool - dt)
	atk_t = maxf(0.0, atk_t - dt)
	exit_t = maxf(0.0, exit_t - dt)
	jump_cd = maxf(0.0, jump_cd - dt)
	rec_t = maxf(0.0, rec_t - dt)
	hop_t -= dt
	if ov_r != null:
		ov_t += dt
	if r.spin_t > 0.0:
		rec_t = maxf(rec_t, 0.3 + (1.0 - float(prof["recover"])) * 1.2)
	if r.style.peak > int(stats["max_rank"]):
		stats["max_rank"] = r.style.peak
	if vc_jump_t >= 0.0 and race.t - vc_jump_t > 1.4:
		vc_jump_t = -1.0                          # не запрыгнул на крышу за 1,4 с — неудача
		stats["vclass_fail"] = int(stats["vclass_fail"]) + 1
		goal = {}

# ---------------- восприятие ----------------
func _sense() -> void:
	var i := track.at_s(r.s)
	right = track.T[i].cross(Vector3.UP).normalized()
	half_w = track.W[i] * 0.5
	my_lat = (r.global_position - track.P[i]).dot(right)
	_scan_road()
	_scan_riders()
	_scan_threats()
	_vclass_watch()
	_careful_check()
	in_drift_zone = _in_zone("drift", r.s + 8.0)

## V-Class: обогнал по дороге (не по крыше) — для диагностики
func _vclass_watch() -> void:
	if race.track_events == null:
		return
	for e in race.track_events.active:
		if e == null or not is_instance_valid(e) or String(e.kind) != "vclass" or e.stage != "active":
			continue
		var along: float = ((e.car_xf as Transform3D).origin - r.global_position).dot(r.fwd())
		var prev: float = float(vc_prev.get(e.uid, along))
		vc_prev[e.uid] = along
		if prev > 0.0 and along <= -4.0 and absf(along) < 30.0 and not e.on_roof(r) and roof_t <= 0.0:
			stats["vclass_pass"] = int(stats["vclass_pass"]) + 1

## повороты впереди: где начинается ближайший, куда и насколько; следующий за ним; длина прямой.
## Дорога режется на участки изгиба одной стороны; лёгкий изгиб (меньше 0,3 рад) поворотом не считается.
func _scan_road() -> void:
	corner_d = 999.0
	corner_turn = 0.0
	corner_dir = 0.0
	next_d = 999.0
	next_dir = 0.0
	straight = 96.0
	var step := 6.0
	var segs: Array = []                         # [начало, сторона, сумма угла]
	var cur: Array = []
	var d := 0.0
	while d < 102.0:
		var t0 := track.tangent(r.s + d)
		var t1 := track.tangent(r.s + d + step)
		var a := t0.angle_to(t1)
		var dir := -signf(t0.cross(t1).y)        # +1 — направо (в сторону right)
		if a > 0.05:
			if cur.is_empty() or float(cur[1]) != dir:
				if not cur.is_empty():
					segs.append(cur)
				cur = [d, dir, 0.0]
			cur[2] = float(cur[2]) + a
		elif not cur.is_empty():
			segs.append(cur)
			cur = []
		d += step
	if not cur.is_empty():
		segs.append(cur)
	for sg in segs:
		if float(sg[2]) < 0.3:
			continue
		if corner_d > 900.0:
			corner_d = float(sg[0])
			corner_dir = float(sg[1])
			corner_turn = float(sg[2])
			straight = corner_d
		else:
			next_d = float(sg[0])
			next_dir = float(sg[1])
			break

## соседи: впереди в своём коридоре, сбоку, сзади
func _scan_riders() -> void:
	ahead_r = null
	side_r = null
	behind_r = null
	var best_a := 40.0
	var best_b := 30.0
	var fw: Vector3 = r.fwd()
	var pos: Vector3 = r.global_position
	for o in race.riders:
		if o == r or o.disconnected or o.finished:
			continue
		var d: Vector3 = (o as RaceRider).global_position - pos
		if d.length_squared() > 1600.0:
			continue
		var along := d.dot(fw)
		var lat_o := my_lat + d.dot(right)
		var dlat := absf(lat_o - my_lat)
		if along > 1.5 and along < best_a and dlat < 2.6:
			best_a = along
			ahead_r = o
			ahead_d = along
			ahead_lat = lat_o
			ahead_v = (o as RaceRider).speed * (o as RaceRider).fwd().dot(fw)
		elif absf(along) <= 2.8 and dlat < 3.8 and side_r == null:
			side_r = o
			side_lat = lat_o
		elif along < -1.5 and -along < best_b:
			best_b = -along
			behind_r = o
			behind_d = -along
			behind_lat = lat_o

## событие видно: живая стадия, впереди не дальше SEE м; замечено с задержкой реакции (позже — ошибка)
func _event_known(e) -> bool:
	if e == null or not is_instance_valid(e) or e.done or e.stage == "" or e.stage == "done":
		return false
	var ahead := fposmod(float(e.s) - r.s + 20.0, track.L) - 20.0
	if ahead > SEE or ahead < -25.0:
		return false
	if not ev_seen.has(e.uid):
		var late := 1.0 + (2.0 if rng.randf() < err_p else 0.0)
		ev_seen[e.uid] = race.t + float(prof["react"]) * late
		if late > 1.0:
			stats["err_late"] = int(stats["err_late"]) + 1
	return race.t >= float(ev_seen[e.uid])

## ближайшая опасность на моей линии: препятствия трассы, видимые события, лужи и пыль от предметов
func _scan_threats() -> void:
	threat = {}
	var evs: Array = []
	if race.track_events != null:
		for e in race.track_events.active:
			if _event_known(e):
				evs.append(e)
	var unseen: Array = []                       # опасные места ещё не замеченных событий (реакция)
	if race.track_events != null:
		for e in race.track_events.active:
			if e != null and is_instance_valid(e) and not evs.has(e):
				unseen.append_array(e.danger)
	var fw: Vector3 = r.fwd()
	var pos: Vector3 = r.global_position
	var spd := maxf(absf(r.speed), 6.0)
	var best := LOOK_T + (1.0 - float(prof["risk"])) * 0.8     # осторожные смотрят дальше
	for o in race.obstacles:
		if unseen.has(o):
			continue
		var e = null
		for ev in evs:
			if (ev.danger as Array).has(o):
				e = ev
				break
		if e != null and goal.get("e") == e:
			continue                              # в эту опасность едет сам (струя, крыша)
		var kind := String(e.kind) if e != null else "static"
		_threat_try(o[0] as Vector3, float(o[1]), kind, e, fw, pos, spd, best)
		if not threat.is_empty():
			best = minf(best, float(threat["ttc"]))
	for h in race.hazards:
		if h["owner"] == r and float(h["age"]) < 1.5:
			continue
		var hk := String(h["kind"])
		_threat_try(h["pos"] as Vector3, float(h["r"]) + (0.4 if hk == "soap" else 0.0), hk, null, fw, pos, spd, best)
		if not threat.is_empty():
			best = minf(best, float(threat["ttc"]))

func _threat_try(p: Vector3, rad: float, kind: String, e, fw: Vector3, pos: Vector3, spd: float, best: float) -> void:
	var d := p - pos
	var along := d.dot(fw)
	# сбоку (ещё не проехал) — тоже опасность: иначе бот возвращается на линию прямо в борт
	if along < -(rad + 0.8) or along > spd * best + 4.0:
		return
	var ttc := maxf(0.05, along / spd)
	if not threat.is_empty() and ttc >= float(threat["ttc"]):
		return
	var lat_o := my_lat + d.dot(right)
	var my_path := lane_off if intent != "avoid" else my_lat
	var clear := rad + 1.0
	if absf(lat_o - my_lat) > clear + 0.6 and absf(lat_o - my_path) > clear + 0.6:
		return
	threat = {"pos": p, "rad": rad, "lat": lat_o, "along": along, "ttc": ttc, "kind": kind, "e": e,
		"key": "%s:%d:%d" % [kind, int(p.x), int(p.z)] if e == null else "%s:%d" % [kind, int(e.uid)],
		"h": _obstacle_h(kind)}

## высота, через которую можно перепрыгнуть (0 — не перепрыгнуть)
func _obstacle_h(kind: String) -> float:
	match kind:
		"falling_cylinders":
			return 0.7
		"janitor":
			return 0.62
		"soap":
			return 0.1
		"minibus":
			return 2.3
	return 0.0

# ---------------- решение ----------------
func _decide() -> void:
	stats["decisions"] = int(stats["decisions"]) + 1
	var W: Dictionary = prof["w"]
	var nz := float(prof["noise"])
	var u := {}
	var why := {}
	u["cruise"] = 0.3
	why["cruise"] = "своя линия"
	# восстановление — важнее всего
	u["recover"] = 0.0
	if rec_t > 0.0 or back_t > 0.0:
		u["recover"] = 2.0
		why["recover"] = "после удара" if back_t <= 0.0 else "застрял"
	# опасность впереди
	u["avoid"] = 0.0
	if not threat.is_empty():
		var ttc := float(threat["ttc"])
		u["avoid"] = float(W["avoid"]) * (1.8 - ttc * 0.45) + (0.25 if String(threat["kind"]) == "static" else 0.0)
		if float(threat["h"]) <= 0.0 and ttc < 1.8:
			u["avoid"] = maxf(float(u["avoid"]), 1.9)     # не перепрыгнуть — объезд важнее трамплина и обгона
		why["avoid"] = "%s через %.1f с" % [String(threat["kind"]), ttc]
	# заход на прыжок: трамплин, струя, крыша V-Class, прыжок ради трюка
	u["jump"] = 0.0
	_goal_update()
	if not goal.is_empty():
		u["jump"] = float(W["jump"]) * (0.9 if String(goal["kind"]) != "hop" else 0.45)
		why["jump"] = String(goal["kind"])
		if r.on_short:
			u["jump"] = 0.0
	# поворот: подготовка и занос
	var spd: float = r.speed
	u["corner"] = 0.0
	if corner_d < maxf(float(prof["drift_early"]), float(prof["corner_early"])) + spd * 0.6 and corner_turn > 0.4:
		u["corner"] = 0.45 + 0.25 * minf(corner_turn, 1.6) * (0.6 + absf(float(prof["line"])))
		why["corner"] = "поворот %.0f° через %.0f м" % [rad_to_deg(corner_turn), corner_d]
	u["drift"] = 0.0
	if r.drifting:
		u["drift"] = 1.1
		why["drift"] = "держит занос (ур. %d)" % r.drift_lvl
	elif drift_want or (corner_d < 6.0 + spd * 0.4 and corner_turn > 0.62 - 0.2 * drift_k and spd > float(RaceData.PHYS["drift_min"]) + 1.5):
		var p_dr := drift_k
		if in_drift_zone and float(prof["drift"]) >= 0.9:
			p_dr = 1.0                            # дрифтер в дрифт-зоне заносит в каждый поворот
		if careful and float(prof["drift"]) < 0.9:
			p_dr = 0.0                            # здесь уже бился — без заноса
		if drift_want or _roll("drift:%d:%d" % [r.lap, int(fposmod(r.s + corner_d, track.L) / 25.0)], p_dr):
			u["drift"] = float(W["drift"]) * (0.55 + 0.35 * minf(corner_turn, 1.5)) * (0.5 + drift_k)
			why["drift"] = "занос в поворот %.0f°" % rad_to_deg(corner_turn)
	# обгон
	u["overtake"] = 0.0
	if ov_r != null and _ov_valid():
		# начатый обгон держится: пересмотр не бросает его ради поворота, трамплина или толчка
		u["overtake"] = float(W["overtake"]) * 0.95 + 0.6 * float(prof["ov_commit"])
		why["overtake"] = "обгоняет %s %s" % [_name(ov_r), "справа" if ov_side > 0.0 else "слева"]
	elif ahead_r != null and ov_cool <= 0.0 and ahead_d < float(prof["gap"]) and not r.on_short:
		ov_plan = _ov_plan()
		if not ov_plan.is_empty():
			var closing := float(ov_plan["closing"])
			u["overtake"] = float(W["overtake"]) * (0.55 + clampf(closing / 8.0, 0.0, 0.45))
			why["overtake"] = "догнал %s (догон +%.1f м/с за %.1f с, %s)" % [_name(ahead_r), closing, float(ov_plan["t"]), "справа" if float(ov_plan["side"]) > 0.0 else "слева"]
			# перед крутым поворотом обгоняют только смелые (тактик ждёт прямой); внутрь поворота — охотнее
			if corner_d < 22.0 and corner_turn > 0.7:
				var inside := float(ov_plan["side"]) == corner_dir
				u["overtake"] = float(u["overtake"]) * clampf(float(prof["risk"]) * (1.5 if inside else 1.2), 0.05, 1.0)
				why["overtake"] = String(why["overtake"]) + ", перед поворотом"
	# тактик: по местам — отстаёт на последнем круге — обгоняет охотнее, ведёт — бережёт место (не рискует)
	if String(prof["id"]) == "tactician" and float(u["overtake"]) > 0.0:
		var last_lap: bool = r.lap >= race.laps - 1
		if r.rank > 2 and last_lap:
			u["overtake"] = float(u["overtake"]) + 0.25
			why["overtake"] = String(why["overtake"]) + ", последний круг"
		elif r.rank == 1 and corner_d < 30.0:
			u["overtake"] = 0.0
	if r.on_short:
		u["overtake"] = 0.0
	# толчок соседа
	u["attack"] = 0.0
	if side_r != null and atk_cool <= 0.0 and float(prof["aggr"]) > 0.25 and not r.drifting and (corner_d > 14.0 or corner_turn < 0.3) and not careful:
		var is_local: bool = side_r == race.local
		# только когда есть смысл: соперник за место рядом по таблице и без щита (маньяк — и просто так)
		var rival: bool = absi(int(side_r.rank) - int(r.rank)) <= 2 or float(prof["risk"]) > 0.9
		if not (is_local and atk_local_cool > 0.0) and rival and (side_r as RaceRider).shield_t <= 0.0:
			u["attack"] = float(W["attack"]) * float(prof["aggr"]) * (0.5 if is_local else 0.85)
			why["attack"] = "рядом %s" % _name(side_r)
	if r.on_short:
		u["attack"] = 0.0
	if atk_t > 0.0 and atk_r != null:
		u["attack"] = 1.2
		why["attack"] = "толкает %s" % _name(atk_r)
	# шум характера — непредсказуемость
	for k in u:
		if float(u[k]) > 0.0 and k != "recover":
			u[k] = float(u[k]) + rng.randf() * nz
	util = u
	var best := intent
	var bv := -1.0
	for k in u:
		if float(u[k]) > bv:
			bv = float(u[k])
			best = k
	var cur := float(u.get(intent, 0.0))
	# начатый обгон перебивают только восстановление и близкая опасность (у смелых — ещё ближе)
	if intent == "overtake" and ov_r != null and best != "overtake" and cur > 0.0:
		var commit := float(prof["ov_commit"])
		var danger := best == "recover" or (best == "avoid" and float(threat.get("ttc", 9.0)) < 1.0 + (1.0 - commit) * 1.2) \
			or (best == "jump" and int(GOAL_RANK.get(String(goal.get("kind", "hop")), 0)) >= 2)      # крыша V-Class, струя — тоже обгон
		if not danger:
			best = "overtake"
			bv = cur
	var urgent := best == "recover" or (best == "avoid" and (bv > 1.0 or float(threat.get("ttc", 9.0)) < 1.3))
	if best != intent and (cur <= 0.0 or urgent or (intent_t >= float(HOLD[intent]) and bv > cur + SWITCH)):
		_set_intent(best, String(why.get(best, "")))

func _set_intent(k: String, why: String) -> void:
	var prev := intent
	# обгон: объезд опасности его только приостанавливает (потом — продолжить), остальное заканчивает
	if prev == "overtake" and k != "overtake" and ov_r != null:
		if k == "avoid" or (k == "recover" and back_t <= 0.0):
			ov_pause = true                         # объезд или короткая встряска — потом продолжить
			stats["ov_pause"] = int(stats["ov_pause"]) + 1
		else:
			_ov_end(false, "прыжок (крыша, струя)" if k == "jump" else ("застрял" if k == "recover" else "другое намерение"))
	elif ov_pause and ov_r != null and k != "overtake" and k != "avoid" and k != "recover":
		_ov_end(false, "опасность")
	if k == "overtake":
		if ov_r == null:
			_ov_begin()
		elif ov_pause:
			stats["ov_resume"] = int(stats["ov_resume"]) + 1
		ov_pause = false
	if k == "attack" and atk_t <= 0.0 and side_r != null:
		atk_r = side_r
		# прижать без касания — обычно; толкнуть — когда сосед у края (к стене) или вздумалось рискнуть
		var far_room := half_w - absf(side_lat)
		atk_mode = "bump" if far_room < 1.7 or rng.randf() < float(prof["risk"]) * 0.25 else "press"
		atk_t = ATTACK_T * (1.0 if atk_mode == "bump" else 1.8)
		atk_cool = ATTACK_CD
		stats["rams" if atk_mode == "bump" else "press"] = int(stats["rams" if atk_mode == "bump" else "press"]) + 1
		stats["attacks"] = int(stats["attacks"]) + 1
		if side_r == race.local:
			atk_local_cool = ATTACK_CD_LOCAL
			stats["attacks_local"] = int(stats["attacks_local"]) + 1
	if k == "recover":
		stats["recoveries"] = int(stats["recoveries"]) + 1
	intent = k
	reason = why
	intent_t = 0.0
	stats["switches"] = int(stats["switches"]) + 1
	var n: Dictionary = stats["intent_n"]
	n[k] = int(n.get(k, 0)) + 1
	if DEBUG:
		print("BOT | %-9s %-9s | %-8s ← %s" % [r.title, String(prof["tag"]), k, why])

## решение один раз на объект (трамплин на круге, струя, машина, поворот): повторный пересмотр не перебрасывает
func _roll(key: String, p: float) -> bool:
	if not rolled.has(key):
		if rolled.size() > 64:
			rolled.clear()
		rolled[key] = rng.randf() < p
	return bool(rolled[key])

func _name(o) -> String:
	return String(o.title) if o != null and is_instance_valid(o) else "?"

# ---------------- линия ----------------
## желаемый сдвиг поперёк по намерению, м (плавно, без скачков)
func _line_offset(dt: float) -> float:
	var hw := maxf(1.0, half_w - 1.4)
	var want := 0.0
	wander_t -= dt
	if wander_t <= 0.0:
		wander_t = rng.randf_range(1.2, 3.5) / (0.5 + float(prof["wander"]))
		wander = rng.randf_range(-1.0, 1.0) * float(prof["wander"])
	# гуляет по дороге меньше перед поворотом и трамплином с боковинами (V1: маньяк влетал в торец трамплина)
	var calm := 0.35 if corner_d < 25.0 or _ramp_ahead(35.0) >= 0 else 1.0
	var cruise := wander * hw * 0.7 * calm
	var rate := 2.2                                  # м/с — как быстро меняет полосу
	match intent:
		"cruise", "recover":
			want = cruise
			# только что обогнал — не подрезать: держит полосу, пока обогнанный не отстал на корпус
			if merge_r != null and is_instance_valid(merge_r):
				var mb: float = ((merge_r as RaceRider).global_position - r.global_position).dot(r.fwd())
				if mb > -6.0 and mb < 2.0:
					want = lane_off
				else:
					merge_r = null
		"corner":
			var line := float(prof["line"])
			if corner_d > 7.0:
				want = -corner_dir * line * hw * 0.85       # line > 0 — снаружи (широкий вход), < 0 — внутри
			else:
				want = corner_dir * 0.45 * hw               # вершина — внутри
			rate = 2.6 + absf(line) * 1.5
		"drift":
			want = corner_dir * 0.3 * hw if r.drifting else -corner_dir * float(prof["line"]) * hw * 0.6
			rate = 3.0
		"overtake":
			if ov_r != null and is_instance_valid(ov_r):
				var o_lat: float = my_lat + ((ov_r as RaceRider).global_position - r.global_position).dot(right)
				# куда соперник сместится за полсекунды (по его боковой скорости — это видно)
				var o_pred: float = o_lat + clampf((ov_r as RaceRider).velocity.dot(right), -3.0, 3.0) * 0.5
				var raw: float = o_pred + ov_side * float(prof["pass_gap"])
				want = clampf(raw, -hw, hw)
				# сторона заперта (край дороги или кто-то ещё) — понемногу отказывается
				if absf(want - raw) > 0.9 or _side_busy(ov_side):
					ov_block += dt
				else:
					ov_block = maxf(0.0, ov_block - dt)
			rate = 3.2 + float(prof["risk"]) * 2.0
		"avoid":
			want = _dodge_offset(hw)
			rate = 5.0 + float(prof["precision"]) * 2.0
		"attack":
			if atk_r != null and is_instance_valid(atk_r) and atk_t > 0.0:
				var a_lat: float = my_lat + ((atk_r as RaceRider).global_position - r.global_position).dot(right)
				var a_gap := 0.3 if atk_mode == "bump" else 1.9      # давление — рядом, без касания
				want = clampf(a_lat - signf(a_lat - my_lat) * a_gap, -hw, hw)
			else:
				want = cruise
			rate = 4.0
		"jump":
			want = clampf(float(goal.get("lat", cruise)), -hw, hw)
			rate = 3.5
			if String(goal.get("kind", "")) == "ramp":
				# машина догоняет точку прицела примерно через её дальность — линия должна быть готова раньше
				var rd0: float = fposmod(float(goal["s0"]) - r.s + 10.0, track.L) - 10.0
				var lead := 5.5 + absf(r.speed) * 0.55 + 6.0
				var t_left := maxf(0.25, (rd0 - lead) / maxf(8.0, absf(r.speed)))
				rate = clampf(absf(want - lane_off) / t_left, 3.5, 9.0)
	lane_off = move_toward(lane_off, want, dt * rate)
	return lane_off

## План обгона: хватит ли догона (свой предел, мешок за спиной, турбо, если есть заряд), сколько это займёт,
## есть ли место на всём пути (самое узкое место впереди) с учётом того, куда смещается соперник. {} — не обгонять.
func _ov_plan() -> Dictionary:
	if ahead_r == null or not is_instance_valid(ahead_r):
		return {}
	var P := RaceData.PHYS
	var spd: float = r.speed
	var vtop: float = float(P["vmax"]) * float(cfg["pace"]) * (race.weather.mod("bot") if race.weather != null else 1.0)
	var v_me := maxf(spd, vtop if straight > 25.0 else spd + 1.0)
	if ahead_d < float(P["draft_range"]):
		v_me += float(P["draft_add"]) * 0.5
	var turbo_ok: bool = r.turbo > float(P["turbo_min"]) + 12.0 and float(prof["ov_turbo"]) > 0.3 and not careful
	var v_t := v_me + (float(P["boost_add"]) * 0.7 if turbo_ok else 0.0)
	var closing := v_t - ahead_v
	if closing < 0.8:
		return {}
	var t_pass := (ahead_d + 5.5) / closing
	if t_pass > 5.0 + float(prof["risk"]) * 3.0:
		return {}
	var t_base := minf(8.0, (ahead_d + 5.5) / maxf(0.5, v_me - ahead_v))     # без турбо (турбо может и не понадобиться)
	var run := maxf(spd, 8.0) * t_pass + 6.0
	var hw := half_w
	var d := 0.0
	while d <= run:
		hw = minf(hw, track.width(r.s + d) * 0.5)
		d += 8.0
	hw -= 0.9
	var o_pred: float = ahead_lat + clampf((ahead_r as RaceRider).velocity.dot(right), -3.0, 3.0) * minf(t_pass, 1.2)
	var side := _pass_side(o_pred, hw)
	if side == 0.0:
		return {}
	return {"side": side, "closing": closing, "t": t_pass, "t_base": t_base}

## сторона, по которой обходит соперника впереди: 0 — места нет
func _pass_side(o_lat := INF, hw_in := INF) -> float:
	var hw := half_w - 0.9 if hw_in == INF else hw_in
	var a_lat := ahead_lat if o_lat == INF else o_lat
	var need := float(prof["pass_room"])
	var room_r := hw - a_lat
	var room_l := a_lat + hw
	var ok_r := room_r > need and not _side_busy(1.0)
	var ok_l := room_l > need and not _side_busy(-1.0)
	if not ok_r and not ok_l:
		return 0.0
	if ok_r != ok_l:
		return 1.0 if ok_r else -1.0
	# обе свободны — по характеру
	if String(prof["id"]) == "tactician" or String(prof["id"]) == "drifter":
		if corner_d < 45.0 and corner_dir != 0.0:
			return corner_dir                      # внутрь ближайшего поворота — короче и безопаснее
	if String(prof["id"]) == "maniac":
		return 1.0 if rng.randf() < 0.5 else -1.0
	if absf(my_lat - a_lat) > 0.4:
		return signf(my_lat - a_lat)               # ближняя сторона — меньше перекладка
	return 1.0 if room_r >= room_l else -1.0

## с этой стороны кто-то едет рядом
func _side_busy(side: float) -> bool:
	for o in race.riders:
		if o == r or o == ov_r or o.disconnected or o.finished:
			continue
		var d: Vector3 = (o as RaceRider).global_position - r.global_position
		var along := d.dot(r.fwd())
		var lat := d.dot(right)
		if along > -3.0 and along < 9.0 and lat * side > 0.8 and absf(lat) < 4.2:
			return true
	return false

func _ov_begin() -> void:
	ov_r = ahead_r
	var plan := ov_plan if not ov_plan.is_empty() else _ov_plan()
	ov_side = float(plan.get("side", 0.0))
	if ov_side == 0.0:
		ov_side = _pass_side()
	if ov_side == 0.0:
		ov_side = 1.0
	ov_need_t = float(plan.get("t_base", plan.get("t", 3.0)))
	ov_swapped = false
	ov_stall = 0
	ov_pause = false
	ov_prog_t = race.t
	ov_prog_along = ahead_d
	# тот же соперник сразу после прошлой попытки, но с другой стороны — перекладка (её не должно быть)
	if ov_last == ov_r and race.t - ov_last_t < 2.0 and ov_last_side != ov_side:
		stats["ov_flip"] = int(stats["ov_flip"]) + 1
	ov_t = 0.0
	ov_block = 0.0
	stats["ov_tries"] = int(stats["ov_tries"]) + 1

## обгон ещё идёт? (заодно — итог: обогнал или бросил)
func _ov_valid() -> bool:
	if ov_r == null or not is_instance_valid(ov_r) or ov_r.finished or ov_r.disconnected:
		_ov_end(false, "соперника нет")
		return false
	var o: RaceRider = ov_r
	var along: float = (o.global_position - r.global_position).dot(r.fwd())
	if along < -2.5:
		_ov_end(true)
		return false
	if along > float(prof["gap"]) + 12.0:
		_ov_end(false, "оторвался")
		return false
	var o_lat: float = my_lat + (o.global_position - r.global_position).dot(right)
	# сторона заперта: один раз — на другую, если там есть место и ещё не поравнялись; иначе — бросить
	if ov_block > 0.6:
		var hw := half_w - 0.9
		var other_room: float = hw + o_lat * ov_side
		if not ov_swapped and along > 2.0 and other_room > float(prof["pass_room"]) and not _side_busy(-ov_side):
			ov_side = -ov_side
			ov_swapped = true
			ov_block = 0.0
			stats["ov_side_change"] = int(stats["ov_side_change"]) + 1
		else:
			_ov_end(false, "сторона заперта")
			return false
	# ход обгона: раз в 1,5 с — сократилось ли отставание (нет догона два раза подряд — бросить)
	if race.t - ov_prog_t > 1.5:
		ov_stall = ov_stall + 1 if along > ov_prog_along - 0.5 else 0
		ov_prog_t = race.t
		ov_prog_along = along
		if ov_stall >= 2:
			_ov_end(false, "не хватает скорости")
			return false
	if ov_t > clampf(ov_need_t * 1.6 + 2.5, 4.5, OV_MAX_T):
		_ov_end(false, "долго")
		return false
	# узко: на нашей стороне дороги не осталось места (впереди сужение)
	var hw_n: float = track.width(r.s + 8.0) * 0.5 - 0.9
	if along > 0.5 and hw_n - o_lat * ov_side < float(prof["pass_room"]) * 0.6:
		_ov_end(false, "узко")
		return false
	# крутой поворот вот-вот, а снаружи не успеть — осторожные бросают (внутри — продолжают)
	if corner_d < 12.0 and corner_turn > 0.9 and along > 1.0 and ov_side != corner_dir and float(prof["risk"]) < 0.5:
		_ov_end(false, "поворот")
		return false
	return true

func _ov_end(done: bool, why := "другое намерение") -> void:
	if ov_r == null:
		return
	var key := "%d" % int(ov_r.slot) if is_instance_valid(ov_r) else "?"
	if done:
		stats["overtakes"] = int(stats["overtakes"]) + 1
		ov_cool = 0.8                             # вернуться на свою линию, без перекладки обратно
		merge_r = ov_r
		ov_rival_fail.erase(key)
	else:
		stats["ov_abort"] = int(stats["ov_abort"]) + 1
		var aw: Dictionary = stats["ov_why"]
		aw[why] = int(aw.get(why, 0)) + 1
		# тот же соперник не даётся раз за разом — ждать дольше (не повторять неудачный манёвр)
		ov_rival_fail[key] = int(ov_rival_fail.get(key, 0)) + 1
		ov_cool = 1.6 + (1.0 - float(prof["risk"])) + 1.5 * float(maxi(0, int(ov_rival_fail[key]) - 1))
		if DEBUG:
			print("BOT | %-9s %-9s | обгон брошен: %s" % [r.title, String(prof["tag"]), why])
	ov_pause = false
	ov_last = ov_r
	ov_last_side = ov_side
	ov_last_t = race.t
	ov_r = null
	ov_t = 0.0

## куда уходит от опасности (сторона выбирается один раз на опасность и не меняется)
func _dodge_offset(hw: float) -> float:
	if threat.is_empty():
		return lane_off
	var key := String(threat["key"])
	var t_lat := float(threat["lat"])
	var rad := float(threat["rad"])
	var clear := rad + 1.1 + (1.0 - float(prof["risk"])) * 0.6
	if key != dodge_key:
		dodge_key = key
		dodge_jumped = false
		var room_r := hw - (t_lat + clear)
		var room_l := (t_lat - clear) + hw
		var h := float(threat["h"])
		# прыжок вместо объезда — по риску и тяге к прыжкам (струя и препятствие «на линии» у смелых)
		var p_jump := 0.0
		if h > 0.0 and h < 1.0:
			p_jump = float(prof["risk"]) * 0.55 + float(prof["air"]) * 0.45 - 0.25
		elif h >= 1.0:
			p_jump = 0.25 if float(prof["risk"]) >= 0.9 else 0.0      # маршрутка: решится только маньяк
		dodge_jump = rng.randf() < p_jump
		if room_r <= 0.2 and room_l <= 0.2:
			dodge_side = 0.0
			if h > 0.0 and h < 1.0:
				dodge_jump = true                 # не объехать — прыгает
		elif room_r > room_l:
			dodge_side = 1.0
		else:
			dodge_side = -1.0
		if dodge_jump:
			stats["jump_over"] = int(stats["jump_over"]) + 1
		elif dodge_side != 0.0:
			stats["dodges"] = int(stats["dodges"]) + 1
		else:
			stats["brake_for"] = int(stats["brake_for"]) + 1
	if dodge_jump or dodge_side == 0.0:
		return my_lat
	return clampf(t_lat + dodge_side * clear, -hw, hw)

# ---------------- цели прыжков ----------------
const GOAL_RANK := {"hop": 0, "ramp": 1, "jet": 2, "vclass": 3}

func _goal_update() -> void:
	# держит цель, пока она жива; более ценная (крыша, струя) может сменить трамплин или прыжок ради трюка
	if not goal.is_empty() and not _goal_alive():
		goal = {}
	if not goal.is_empty() and int(GOAL_RANK[String(goal["kind"])]) >= 2:
		return
	if r.on_short or not r.is_on_floor() or intent == "recover":
		return
	var had := goal.duplicate()
	var air := float(prof["air"]) * float(prof["w"]["jump"])
	# V-Class: запрыгнуть на крышу
	if race.track_events != null and float(prof["vclass"]) > 0.0:
		for e in race.track_events.active:
			if String(e.kind) == "vclass" and _event_known(e) and e.stage in ["prep", "active"] and int(vc_tries.get(e.uid, 0)) < VC_TRIES:
				var rear: Vector3 = (e.car_xf as Transform3D).origin - (e.car_xf as Transform3D).basis.z * float(e.cfg["size"].x) * 0.5
				var d: float = (rear - r.global_position).dot(r.fwd())
				if d > -15.0 and d < 70.0 and (e.car_v as Vector3).dot(r.fwd()) > 3.0 and _roll("vc:%d" % e.uid, float(prof["vclass"]) * 0.8):
					goal = {"kind": "vclass", "e": e, "uid": e.uid, "lat": _lat_at((e.car_xf as Transform3D).origin)}
					vc_fall = d < 1.0
					return
	# струя прорыва трубы: въехать, если будет бить, когда доеду
	if race.track_events != null and float(prof["jet"]) > 0.0:
		for e in race.track_events.active:
			if String(e.kind) == "pipe_burst" and _event_known(e):
				var d2: float = ((e.jet_pos as Vector3) - r.global_position).dot(r.fwd())
				if d2 > 6.0 and d2 < 75.0 and not _jet_window(e, d2).is_empty() and _roll("jet:%d" % e.uid, float(prof["jet"])):
					if String(prof["id"]) == "tactician" and (behind_r != null and behind_d < 6.0):
						continue                       # тактик: сзади вплотную — не время взлетать
					goal = {"kind": "jet", "e": e, "uid": e.uid, "lat": _lat_at(e.jet_pos)}
					stats["jet_tries"] = int(stats["jet_tries"]) + 1
					return
	if not had.is_empty():
		return                                    # трамплин или прыжок ради трюка уже выбран
	# трамплин впереди: выйти на его линию (и на кольцо над полётом). Стоит ли: успеет ли выровняться поперёк до
	# въезда (иначе удар в боковину — потеря больше награды); тактик — только если почти на линии и есть кольцо.
	var spd := maxf(10.0, absf(r.speed))
	for k in track.ramps.size():
		var rp: Dictionary = track.ramps[k]
		var ds := fposmod(float(rp["s0"]) - r.s, track.L)
		if ds <= 8.0 or ds >= 75.0:
			continue
		if _fail_near(float(rp["s0"])):
			continue                                                  # здесь уже бился на заходе — мимо
		var row: Dictionary = ramp_rows[k] if k < ramp_rows.size() else {"lat": 0.0, "hw": 0.0, "full": true}
		var rk := int(ring_of.get(k, -1))
		var lat := float(ring_lat[rk]) if rk >= 0 else float(row["lat"])
		var dl := absf(lat - my_lat)
		var reach := (3.0 + float(prof["risk"]) * 1.5) * maxf(0.2, (ds - 7.0) / spd)
		if not bool(row["full"]) and dl > reach:
			continue
		var p := air
		if rk >= 0:
			p = maxf(p, float(prof["ring"]))
		if bool(prof["evaluate"]):
			p = 0.9 if rk >= 0 and dl < 2.0 and not (behind_r != null and behind_d < 6.0) else 0.0
		if _roll("ramp:%d:%d" % [r.lap, k], p):
			goal = {"kind": "ramp", "k": k, "lat": lat, "s0": float(rp["s0"]), "s1": float(rp["s1"]), "ring": rk,
				"hw": float(row["hw"]), "full": bool(row["full"])}
			stats["ramp_tries"] = int(stats["ramp_tries"]) + 1
			return
	# прыжок на прямой ради трюка — только где хватает прямой на трюк и посадку, без трамплина и соседей рядом
	var hop_straight := 45.0 + (1.0 - float(prof["precision"])) * 40.0
	if float(prof["hop"]) > 0.0 and hop_t <= 0.0 and straight > hop_straight and r.speed > 16.0 and _ramp_ahead(60.0) < 0 and threat.is_empty() and ahead_r == null and side_r == null:
		hop_t = rng.randf_range(4.0, 9.0) / float(prof["hop"])
		goal = {"kind": "hop", "lat": lane_off, "t": race.t}

func _goal_alive() -> bool:
	match String(goal["kind"]):
		"vclass", "jet":
			var e = goal["e"]
			if e == null or not is_instance_valid(e) or e.done:
				return false
			if String(goal["kind"]) == "jet":
				var d: float = ((e.jet_pos as Vector3) - r.global_position).dot(r.fwd())
				return d > -2.0 and (d < 3.0 or not _jet_window(e, d).is_empty()) and r.air_src != "geyser"
			if e.on_roof(r):
				return true
			return int(vc_tries.get(e.uid, 0)) < VC_TRIES or vc_jump_t >= 0.0
		"ramp":
			var ds := fposmod(float(goal["s1"]) - r.s + 10.0, track.L) - 10.0
			return ds > -3.0 and ds < 90.0 and (r.is_on_floor() or not goal.has("lip"))
		"hop":
			return race.t - float(goal["t"]) < 1.6 and threat.is_empty()
	return false

## струя будет бить, когда доеду (видно по стадии: подготовка и предупреждение — заранее)
func _jet_on_arrival(e, d: float) -> bool:
	var t_arr := d / maxf(8.0, absf(r.speed))
	var a0: float = float(e.len_of("prep")) + float(e.len_of("warn"))
	var a1: float = a0 + float(e.len_of("active"))
	var at: float = float(e.age) + t_arr
	return at > a0 + 0.15 and at < a1 - 0.3

## Струя бьёт с конца предупреждения до конца активной стадии (стадии видны всем). С какой скоростью ехать, чтобы
## приехать, когда бьёт: [мин, макс] м/с; [] — не успеть или уже поздно
func _jet_window(e, d: float) -> Array:
	var a0: float = float(e.len_of("prep")) + float(e.len_of("warn")) + 0.15
	var a1: float = a0 + float(e.len_of("active")) - 0.45
	var age: float = float(e.age)
	var t_hi := a1 - age
	if t_hi <= 0.2:
		return []
	var t_lo := maxf(0.05, a0 - age)
	var v_lo := d / t_hi
	var v_hi := d / t_lo
	if v_lo > float(RaceData.PHYS["vmax"]) * float(cfg["pace"]) + 2.0 or v_hi < 9.0:
		return []
	return [v_lo, v_hi]

func _lat_at(p: Vector3) -> float:
	var i := track.at_s(r.s + (p - r.global_position).dot(r.fwd()))
	return (p - track.P[i]).dot(track.T[i].cross(Vector3.UP).normalized())

# ---------------- скорость по намерению ----------------
func _intent_speed(tgt: float) -> float:
	var spd: float = r.speed
	# идёт следом и не обгоняет — не въезжать в зад (агрессор держится ближе, но без тарана)
	var aggr := float(prof["aggr"])
	if intent != "overtake" and ahead_r != null and ahead_d < 5.5 - aggr * 2.5 and absf(ahead_lat - my_lat) < 1.6:
		tgt = minf(tgt, ahead_v + 0.5 + aggr * 0.8)
	# трамплин с боковинами: не успевает выровняться поперёк к въезду — сбавить (но не ниже скорости полёта)
	if intent == "jump" and String(goal.get("kind", "")) == "ramp" and not bool(goal.get("full", true)):
		var d0: float = fposmod(float(goal["s0"]) - r.s + 10.0, track.L) - 10.0
		var lerr := absf(float(goal["lat"]) - _lat_now())
		if d0 > 0.0 and d0 < 35.0 and lerr > 0.35:
			tgt = minf(tgt, maxf(13.0, d0 / maxf(lerr / 2.6, 0.05)))
	if intent == "avoid" and not threat.is_empty():
		var ttc := float(threat["ttc"])
		if dodge_side == 0.0 and not dodge_jump and ttc < 1.6:
			tgt = minf(tgt, spd * (0.55 + ttc * 0.2))        # не объехать и не перепрыгнуть — тормозит
		elif String(threat["kind"]) == "minibus" and not dodge_jump and ttc < 1.2 and absf(float(threat["lat"]) - my_lat) < 2.2:
			tgt = minf(tgt, spd * 0.7)
	if intent == "recover" and rec_t > 0.0:
		tgt *= lerpf(0.8, 1.0, float(prof["recover"]))
	# к струе: не приехать раньше, чем она ударит (стадии видны)
	if intent == "jump" and String(goal.get("kind", "")) == "jet":
		var je = goal.get("e")
		if je != null and is_instance_valid(je):
			var jd: float = ((je.jet_pos as Vector3) - r.global_position).dot(r.fwd())
			var jw := _jet_window(je, maxf(jd, 0.1))
			if jd > 3.0 and not jw.is_empty():
				tgt = minf(tgt, maxf(9.5, float(jw[1]) - 0.5))
	# к V-Class: подравняться, чтобы запрыгнуть, а не влететь в корму (быстрее машины на 5–7 м/с)
	if intent == "jump" and String(goal.get("kind", "")) == "vclass" and vc_jump_t < 0.0:
		var e = goal.get("e")
		if e != null and is_instance_valid(e) and not e.on_roof(r):
			var xf: Transform3D = e.car_xf
			var rear: Vector3 = xf.origin - xf.basis.z * float(e.cfg["size"].x) * 0.5
			if vc_fall:
				tgt = minf(tgt, maxf(5.0, (e.car_v as Vector3).dot(r.fwd()) - 4.0))
			elif (rear - r.global_position).dot(r.fwd()) < 30.0:
				tgt = minf(tgt, (e.car_v as Vector3).length() + 6.5)
	return tgt

# ---------------- занос ----------------
func _drift_input(inp: RaceInput, steer: float, turn: float, spd: float) -> float:
	var P := RaceData.PHYS
	# дрифтер на обгоне через поворот тоже заносит (обгон не перебивается, занос — способ его пройти)
	var ov_drift: bool = intent == "overtake" and drift_k > 0.6 and corner_d < 6.0 + spd * 0.4 and corner_turn > 0.62
	if (intent == "drift" or ov_drift) and not r.drifting and not drift_want and corner_turn > 0.3:
		drift_want = true
		drift_lvl_goal = clampi(int(prof["drift_lvl"]), 1, 3)
		if corner_turn < 1.4:
			drift_lvl_goal = mini(drift_lvl_goal, 2)          # уровень по длине поворота: короткий — не тянуть
		if corner_turn < 0.75:
			drift_lvl_goal = 1
		if rng.randf() < err_p:                       # ошибка: отпустит раньше (недодержал) или позже (вынесет)
			drift_lvl_goal = maxi(1, drift_lvl_goal - 1) if rng.randf() < 0.5 else drift_lvl_goal + 1
			stats["err_drift"] = int(stats["err_drift"]) + 1
		if careful:
			drift_lvl_goal = 1                        # здесь уже бился — короткий занос
	if not r.drifting:
		# начать: в сторону поворота, с рулём туда же
		var into := corner_dir == 0.0 or signf(steer) == corner_dir
		if (drift_want or relink) and turn > 0.3 and absf(steer) > 0.25 and into and spd > float(P["drift_min"]):
			inp.drift = true
		elif drift_want and corner_d > 40.0 and turn < 0.15:
			drift_want = false                        # поворот прошёл без заноса
		drift_saved = false
		return steer
	# держит
	inp.drift = true
	# края дороги: куда вынесет через 0,45 с. Снаружи близко — круче в поворот; совсем близко (или внутрь
	# режет край) — бросить занос, пока не стена
	var pj: Dictionary = r.proj
	var rt := (pj.get("tan", track.tangent(r.s)) as Vector3).cross(Vector3.UP).normalized()
	var hw_now: float = float(pj.get("half", track.width(r.s) * 0.5)) + RaceTrack.SHOULDER * 0.6
	var pred: float = float(pj.get("lat", 0.0)) + r.velocity.dot(rt) * 0.45
	var to_out: float = hw_now - pred * (-r.drift_dir)
	var to_in: float = hw_now - pred * r.drift_dir
	if to_out < 0.3 or to_in < 0.15:
		inp.drift = false
		drift_want = false
		relink = false
		exit_t = 0.8
		stats["drift_abort"] = int(stats["drift_abort"]) + 1
		return steer
	if to_out < 1.2:
		steer = r.drift_dir                           # полная дуга — внутрь
		if not drift_saved:
			drift_saved = true
			stats["drift_save"] = int(stats["drift_save"]) + 1
	elif to_in < 0.8:
		steer = -r.drift_dir * 0.2                    # дуга шире — не зацепить внутренний край
	var left := track.turn_ahead(r.s, 12.0)
	var lvl: int = r.drift_lvl
	var release := false
	if left < 0.16 and (lvl >= drift_lvl_goal or left < 0.07):
		release = true
	# перекладка: следующий поворот в другую сторону совсем рядом — отпустить (ускорение) и сразу новый занос
	var opp_d := 999.0
	if corner_dir != 0.0 and corner_dir != r.drift_dir:
		opp_d = corner_d
	elif next_dir != 0.0 and next_dir != r.drift_dir:
		opp_d = next_d
	if lvl >= 1 and opp_d < (24.0 if in_drift_zone else 18.0) and left < 0.3 and drift_k > 0.6:
		release = true
		relink = true
		stats["drift_links"] = int(stats["drift_links"]) + 1
	if lvl > drift_lvl_goal + 1 and left < 0.35:
		release = true
	if release:
		inp.drift = false
		drift_want = relink
		exit_t = 1.6
		relink = false
	return steer

# ---------------- прыжки и трюки ----------------
func _jump_input(inp: RaceInput, dt: float) -> void:
	var fl: bool = r.is_on_floor()
	if jump_hold_t > 0.0:
		jump_hold_t -= dt
		inp.jump_held = true
	if fl:
		air_on = false
		dj_used = false
		ring_goal = -1
		if r.spin_t > 0.0 or jump_cd > 0.0 or not race.go:
			return
		# перепрыгнуть опасность на линии
		if intent == "avoid" and dodge_jump and not dodge_jumped and not threat.is_empty():
			var ttc: float = ((threat["pos"] as Vector3) - r.global_position).dot(r.fwd()) / maxf(6.0, absf(r.speed))
			var at := 0.19 + _misjudge(0.12)
			if ttc < at + float(threat["rad"]) / maxf(6.0, r.speed) * 0.6:
				_press_jump(inp, 0.28 if float(threat["h"]) < 1.0 else 0.32)
				dodge_jumped = true
			return
		if intent != "jump" or goal.is_empty():
			return
		match String(goal["kind"]):
			"ramp":
				var d0: float = fposmod(float(goal["s0"]) - r.s + 10.0, track.L) - 10.0
				# трамплин с боковинами, а поперёк не успевает (прогноз по боковой скорости) — отказ заранее (объедет
				# сбоку, с тормозом), а не удар в торец
				var ln := _lat_now()
				var vl: float = r.velocity.dot(track.T[track.at_s(r.s)].cross(Vector3.UP).normalized())
				var miss := absf(ln + vl * minf(maxf(0.0, d0) / maxf(8.0, absf(r.speed)), 0.6) - float(goal["lat"]))
				if not bool(goal.get("full", true)) and d0 < 16.0 and d0 > -0.5 and miss > float(goal["hw"]) - 0.5 and absf(ln - float(goal["lat"])) > float(goal["hw"]) - 0.5:
					stats["ramp_abort"] = int(stats["ramp_abort"]) + 1
					if int(goal.get("ring", -1)) >= 0:
						stats["ring_abort"] = int(stats["ring_abort"]) + 1
					goal = {}
					return
				# любители воздуха подпрыгивают на кромке с удержанием — полёт выше (так может и игрок)
				var ds: float = float(goal["s1"]) - r.s
				ds = fposmod(ds + 10.0, track.L) - 10.0
				if float(prof["air"]) >= 0.5 and not goal.has("lip") and ds < 1.6 + r.speed * 0.03 + _misjudge(0.5) and ds > -0.5 and r.get_floor_normal().y < 0.999:
					_press_jump(inp, 0.3)
					goal["lip"] = true
			"hop":
				if absf(lane_off - my_lat) < 0.8 and r.speed > 14.0:
					_press_jump(inp, 0.26)
					stats["hops"] = int(stats["hops"]) + 1
					goal = {}
			"vclass":
				var e = goal["e"]
				if e == null or not is_instance_valid(e):
					return
				var xf: Transform3D = e.car_xf
				var sz: Vector3 = e.cfg["size"]
				if e.on_roof(r):
					# на крыше: у переднего края — прыжок с крыши (импульс и полёт для трюка)
					roof_t += dt
					var front: Vector3 = xf.origin + xf.basis.z * sz.x * 0.5
					var df: float = (front - r.global_position).dot(r.fwd())
					if df < 1.6 + r.speed * 0.04 and roof_t > 0.25:
						_press_jump(inp, 0.3)
						goal = {}
					return
				roof_t = 0.0
				if vc_jump_t >= 0.0:
					return
				var rear: Vector3 = xf.origin - xf.basis.z * sz.x * 0.5
				var d: float = (rear - r.global_position).dot(r.fwd())
				var rel: float = r.speed - (e.car_v as Vector3).dot(r.fwd())
				var lat_err := absf(_lat_at(xf.origin) - my_lat)
				goal["lat"] = _lat_at(xf.origin)
				if rel > 3.0 and lat_err < sz.y * 0.35 and d > 0.5 and d / rel < 0.5 + _misjudge(0.1):
					_press_jump(inp, 0.32)
					vc_tries[e.uid] = int(vc_tries.get(e.uid, 0)) + 1
					vc_jump_t = race.t
					vc_uid = e.uid
					stats["vclass_tries"] = int(stats["vclass_tries"]) + 1
				# корма рядом или позади — отстать и зайти сзади; машина далеко позади — бросить и обгонять
				if d < 1.0:
					vc_fall = true
				elif d > 12.0:
					vc_fall = false
				if d < -18.0 and vc_jump_t < 0.0:
					goal = {}
		return
	# в воздухе: запрыгивает на V-Class — без трюков; не хватает высоты — двойной прыжок
	if vc_jump_t >= 0.0:
		var ve = goal.get("e")
		if ve != null and is_instance_valid(ve) and not dj_used and not r.double_hop_used and r.double_hop_cd <= 0.0 and r.velocity.y < 1.2:
			var vxf: Transform3D = ve.car_xf
			var vrear: Vector3 = vxf.origin - vxf.basis.z * float(ve.cfg["size"].x) * 0.5
			var vd: float = (vrear - r.global_position).dot(r.fwd())
			var top: float = vxf.origin.y + float(ve.cfg["size"].z)
			if vd > -0.5 and r.global_position.y < top - 0.2:
				inp.jump = true
				dj_used = true
		return
	if not air_on:
		air_on = true
		# оторвался с трамплина, на который заходил: заход удался; кольцо над полётом — цель
		if r.ramp_air and String(goal.get("kind", "")) == "ramp":
			stats["ramp_ok"] = int(stats["ramp_ok"]) + 1
			if int(goal.get("ring", -1)) >= 0:
				ring_goal = int(goal["ring"])
				stats["ring_tries"] = int(stats["ring_tries"]) + 1
			goal = {}
		air_err = rng.randfn(0.0, (1.0 - float(prof["precision"])) * 0.35)    # насколько ошибается в оценке полёта
		var qualified: bool = r.ramp_air or r.air_qualified()
		air_tricks = rng.randf() < float(prof["air"]) * (1.0 if qualified else float(prof["hop"]))
	_ring_air(inp)
	if not air_tricks or r.spin_t > 0.0:
		return
	var g := float(RaceData.PHYS["gravity"])
	var vy: float = r.velocity.y
	var h: float = r._height_above_ground()
	var t_left := (vy + sqrt(maxf(0.0, vy * vy + 2.0 * g * h))) / g
	var est := t_left * (1.0 + air_err)
	var dj_ok: bool = not r.double_hop_used and r.double_hop_cd <= 0.0 and not dj_used
	if r.trick_t > 0.0:
		# не успевает докрутить — двойной прыжок (тем, кто любит воздух)
		if r.trick_t > est - 0.04 and dj_ok and float(prof["air"]) >= 0.5:
			inp.jump = true
			dj_used = true
		return
	if r.trick_n >= int(RaceData.AIR.flight_limit):
		return
	var mode := _pick_trick(est)
	if mode == 0:
		# стиляга: после трюка не хватает на следующий — двойной прыжок, чтобы продлить полёт
		if r.trick_n >= 1 and dj_ok and float(prof["air"]) >= 0.9 and rng.randf() < 0.04:
			inp.jump = true
			dj_used = true
		return
	inp.trick = mode
	last_modes.append(mode)
	if last_modes.size() > 3:
		last_modes.pop_front()

## Кольцо над полётом: пролетит ли его по высоте (баллистика по видимой скорости). Ниже — двойной прыжок, если с
## ним не перелетит. Вбок в воздухе не поправить (руль лишь поворачивает корпус, как у игрока) — поэтому линия
## выбирается до отрыва. Без притягивания и начислений: пролёт засчитывает только race._rings_tick.
func _ring_air(inp: RaceInput) -> void:
	if ring_goal < 0 or ring_goal >= track.rings.size() or dj_used or r.double_hop_used or r.double_hop_cd > 0.0:
		return
	var rg: Dictionary = track.rings[ring_goal]
	var c: Vector3 = rg["pos"]
	var me: Vector3 = r.global_position + Vector3(0, 0.6, 0)
	var along: float = (c - me).dot(rg["tan"] as Vector3)
	var hv := Vector2(r.velocity.x, r.velocity.z).length()
	if along < 0.6 or hv < 2.0:
		return
	var t: float = along / hv
	var g := float(RaceData.PHYS["gravity"])
	var R := float(RaceData.PHYS["ring_r"]) * float(RaceData.PHYS["ring_vis"]) - 0.15
	var y0: float = me.y + r.velocity.y * t - 0.5 * g * t * t
	if y0 > c.y - R * 0.7:
		return
	var vy2: float = maxf(r.velocity.y, 0.0) + float(RaceData.PHYS["hop"]) * float(RaceData.PHYS["double_hop_ratio"])
	var y2: float = me.y + vy2 * t - 0.5 * g * t * t
	if absf(y2 - c.y) < R * 0.8 or float(prof["risk"]) > 0.9:
		inp.jump = true
		dj_used = true
		stats["ring_dj"] = int(stats["ring_dj"]) + 1

## какой трюк крутить: хватает ли полёта (с запасом по риску); стиляга чередует виды. Высокий ранг стиля —
## больше запас (сорванный трюк сбросит весь стиль: награда должна стоить риска)
func _pick_trick(est: float) -> int:
	var margin := 1.12 - float(prof["risk"]) * 0.16
	if r.style.rank >= 4:
		margin += 0.1 * (1.0 - float(prof["risk"]))
	var modes: Array = [1, 2, 3, 4, 5]
	if String(prof["id"]) != "styler" and String(prof["id"]) != "maniac":
		modes = [1, 2, 3]
	modes.shuffle()
	# свежие — вперёд (повтор даёт меньше стиля)
	modes.sort_custom(func(a, b): return last_modes.count(a) < last_modes.count(b))
	var A := RaceData.AIR
	var stretch: float = r.trick_duration(1) / float(A.spin_dur[1])     # один луч вниз на кадр
	for m in modes:
		var need: float = float(A.spin_dur[int(m)]) * stretch * margin + 0.03
		if est > need:
			return int(m)
	return 0

func _press_jump(inp: RaceInput, hold: float) -> void:
	inp.jump = true
	inp.jump_held = true
	jump_hold_t = hold
	jump_cd = 0.5
	stats["jumps"] = int(stats["jumps"]) + 1

## ошибка момента (секунды), от точности характера; изредка — заметная
func _misjudge(scale: float) -> float:
	var e := rng.randfn(0.0, (1.0 - float(prof["precision"])) * scale)
	if rng.randf() < err_p * 0.5:
		e += scale * (1.0 if rng.randf() < 0.5 else -1.0)
		stats["err_jump"] = int(stats["err_jump"]) + 1
	return e

# ---------------- турбо ----------------
func _turbo_decide() -> void:
	var P := RaceData.PHYS
	early_turbo = false
	if r.turbo < float(P["turbo_min"]) + 3.0 or r.on_short or r.spin_t > 0.0 or intent == "recover":
		turbo_hold = turbo_hold and r.turbo > 8.0 and intent != "recover"
		return
	if careful:
		turbo_hold = false
		return
	# обгон без догона — турбо (насколько охотно и на какой прямой — по характеру)
	if intent == "overtake" and ov_r != null and is_instance_valid(ov_r) and straight > 15.0 + (1.0 - float(prof["risk"])) * 25.0 and corner_d > r.speed * 1.2:
		var o_al: float = ((ov_r as RaceRider).global_position - r.global_position).dot(r.fwd())
		if o_al > -1.0 and r.speed - (ov_r as RaceRider).speed < 3.0 and rng.randf() < float(prof["ov_turbo"]):
			if not turbo_hold:
				stats["turbo_uses"] = int(stats["turbo_uses"]) + 1
				stats["ov_turbo"] = int(stats["ov_turbo"]) + 1
			turbo_hold = true
			return
	var use := rng.randf() < float(cfg["turbo"]) * float(prof["w"]["turbo"])
	var want := false
	var last_lap: bool = r.lap >= race.laps - 1
	var sharp_soon: bool = corner_d < r.speed * 1.6 and corner_turn > 0.6
	match String(prof["turbo"]):
		"attack":
			want = (intent == "overtake" and straight > 25.0) or (ahead_r != null and ahead_d < 25.0 and straight > 30.0) or (r.turbo > 85.0 and straight > 45.0) \
				or (side_r != null and straight > 25.0 and r.turbo > 30.0)        # бок о бок — вырваться вперёд
		"exit":
			want = (exit_t > 0.0 and straight > 22.0) or (r.turbo > 92.0 and straight > 60.0)
		"air":
			var g := String(goal.get("kind", ""))
			# к трамплину — только выровнявшись по его линии (иначе на скорости в боковину)
			var aligned: bool = g != "ramp" or absf(float(goal.get("lat", 0.0)) - my_lat) < 0.5
			want = ((g == "ramp" or g == "jet" or g == "vclass") and straight > 20.0 and aligned) or (r.turbo > 80.0 and straight > 50.0)
		"save":
			want = (r.turbo > 95.0 and straight > 70.0) or (last_lap and straight > 40.0) \
				or (behind_r != null and behind_d < 7.0 and straight > 35.0) \
				or (intent == "overtake" and straight > 55.0 and r.turbo > 50.0)
		"random":
			want = rng.randf() < 0.3 and not sharp_soon        # вздумалось — но не прямо в крутой поворот
		_:
			want = r.turbo > 60.0 and straight > 40.0
	if want and use:
		if not turbo_hold:
			stats["turbo_uses"] = int(stats["turbo_uses"]) + 1
		turbo_hold = true
		# ошибка: включил перед самым поворотом и не выключит
		if corner_d < r.speed * 0.9 and corner_turn > 0.45 and rng.randf() < err_p:
			early_turbo = true
			stats["err_turbo"] = int(stats["err_turbo"]) + 1
	elif not want and turbo_hold and String(prof["turbo"]) != "random":
		turbo_hold = straight > 30.0 and (intent == "overtake" or exit_t > 0.0)

# ---------------- предметы ----------------
func _item_decide() -> void:
	var id: String = r.item
	if id == "" or r.finished or item_press or hold_t < 0.5 or intent == "recover" or r.spin_t > 0.0:
		return
	var I: Dictionary = RaceData.ITEMS[id]
	var pid := String(prof["id"])
	var eager := float(prof["items"]) * float(prof["item_w"].get(id, 1.0)) * float(cfg["items"])
	var why := ""
	match id:
		"missile":
			var tg = _missile_target(float(I["seek"]))
			if tg != null:
				var gap: float = fposmod((tg as RaceRider).s - r.s, track.L)
				if pid == "tactician":
					if (tg as RaceRider).shield_t <= 0.0 and (gap < 40.0 or (tg as RaceRider).rank == r.rank - 1):
						why = "цель впереди %.0f м" % gap
				elif (tg as RaceRider).shield_t <= 0.0 or pid == "maniac":
					why = "цель впереди %.0f м" % gap
		"super_suck", "air_blast":
			var tg2 = race.find_target(r, float(I["range"]), float(I["cone"]))
			if tg2 != null and ((tg2 as RaceRider).shield_t <= 0.0 or pid == "maniac"):
				if pid != "tactician" or straight > 20.0 or id == "air_blast":
					why = "цель в конусе"
		"turbo_balloon", "overclock":
			if intent == "overtake" and straight > 20.0:
				why = "обгон"
			elif pid == "drifter" and exit_t > 0.0 and straight > 25.0:
				why = "выход из заноса"
			elif pid == "styler" and String(goal.get("kind", "")) in ["ramp", "jet", "vclass"]:
				why = "разгон к прыжку"
			elif straight > (55.0 if pid == "tactician" else 35.0):
				why = "прямая %.0f м" % straight
		"dust_bomb", "soap":
			if behind_r != null and behind_d < (14.0 if pid == "tactician" else 20.0):
				if pid != "tactician" or absf(behind_lat - my_lat) < 2.0:
					why = "погоня сзади %.0f м" % behind_d
		"filter":
			if _incoming():
				why = "летит железяка"
			elif behind_r != null and behind_d < 25.0 and String((behind_r as RaceRider).item) in ["missile", "super_suck", "air_blast"]:
				why = "сзади с оружием"
			elif pid != "tactician" and pid != "drifter" and hold_t > 3.0:
				why = "на всякий случай"
	# маньяк: иногда — просто так, неожиданно
	if why == "" and pid == "maniac" and rng.randf() < 0.06:
		why = "вздумалось"
	# держал слишком долго — пускает как получится
	if why == "" and hold_t > float(prof["hold"]):
		why = "надоело держать"
	if why == "":
		return
	if rng.randf() > clampf(eager, 0.15, 1.0) and hold_t < float(prof["hold"]):
		return                                     # не решился в этот раз
	item_press = true
	item_why = why
	var w: Dictionary = stats["item_why"]
	w[id + ": " + why] = int(w.get(id + ": " + why, 0)) + 1
	if DEBUG:
		print("BOT | %-9s %-9s | item %s ← %s" % [r.title, String(prof["tag"]), id, why])

func _missile_target(seek: float):
	var best = null
	var bd := seek
	for o in race.riders:
		if o == r or o.finished or o.disconnected:
			continue
		var gap: float = fposmod((o as RaceRider).s - r.s, track.L)
		if gap > 2.0 and gap < bd:
			bd = gap
			best = o
	return best

## в меня летит ЖЕЛЕЗЯКА (её видно)
func _incoming() -> bool:
	for m in race.missiles:
		if m.get("target") == r and m.get("owner") != r:
			return true
	return false

## срезка на этот круг
func _short_choice() -> bool:
	if track.SP.size() <= 1:
		return false
	if bool(prof["evaluate"]):
		# тактик: короче — едет (с запасом на узкую дорогу), длиннее — нет
		return short_gain > 6.0
	return rng.randf() < clampf(float(prof["short"]) * (0.6 + float(cfg["short"])), 0.0, 1.0)

## Память ошибок по месту: стена или застревание — запомнить корзину пути; дважды (у маньяка — трижды) —
## дальше там осторожнее (careful). Тот же приём не повторяется вслепую в том же месте.
func _bin(s: float) -> String:
	return "%s%d" % ["c" if r.on_short else "m", int(fposmod(s, track.L) / FAIL_BIN)]

func _fail_note(w: int) -> void:
	var k := _bin(r.s)
	fail_mem[k] = int(fail_mem.get(k, 0)) + w

func _careful_check() -> void:
	careful = false
	var need := int(prof["learn"]) * 2
	for ahead in [0.0, 12.0, 24.0]:
		var k := _bin(r.s + ahead)
		if int(fail_mem.get(k, 0)) >= need:
			careful = true
			if int(careful_lap.get(k, -1)) != r.lap:
				careful_lap[k] = r.lap
				stats["careful"] = int(stats["careful"]) + 1
				if DEBUG:
					print("BOT | %-9s %-9s | осторожно: тут уже ошибался (%s)" % [r.title, String(prof["tag"]), k])
			return

func _fail_near(s: float) -> bool:
	var need := int(prof["learn"]) * 2
	for back in [0.0, 12.0, 24.0]:
		if int(fail_mem.get(_bin(s - back), 0)) >= need:
			return true
	return false

func _route(k: String) -> void:
	var rt: Dictionary = stats["route"]
	rt[k] = int(rt.get(k, 0)) + 1

func _lat_now() -> float:
	return float(r.proj.get("lat", my_lat))

## трамплин с боковинами в пределах max_d м впереди (−1 — нет)
func _ramp_ahead(max_d: float) -> int:
	for k in track.ramps.size():
		if k < ramp_rows.size() and bool(ramp_rows[k]["full"]):
			continue
		var ds := fposmod(float(track.ramps[k]["s0"]) - r.s, track.L)
		if ds < max_d:
			return k
	return -1

## Трамплин с боковинами впереди: линия не должна попадать на его край (удар в торец = стена). Либо целиком
## по трамплину, либо целиком сбоку (если там есть дорога). Свой трамплин (цель прыжка) — не трогает.
func _ramp_guard(off: float, s: float) -> float:
	for k in track.ramps.size():
		if k >= ramp_rows.size() or bool(ramp_rows[k]["full"]):
			continue
		var rp: Dictionary = track.ramps[k]
		var ds := fposmod(float(rp["s0"]) - s + 4.0, track.L) - 4.0
		if ds > 30.0 or ds < -(float(rp["s1"]) - float(rp["s0"])):
			continue
		var lat := float(ramp_rows[k]["lat"])
		var edge := float(ramp_rows[k]["hw"])
		var cur := absf(_lat_now() - lat)
		if ds < 14.0 and ds > -1.0 and cur > edge - 0.6 and cur < edge + 1.0:
			ramp_squeeze = true                   # сейчас — на краю: тормоз, пока не выйдет на трамплин или вбок
		if intent == "jump" and int(goal.get("k", -1)) == k:
			continue
		var d := off - lat
		if absf(d) < edge - 0.9 or absf(d) > edge + 1.1:
			continue
		var beside := lat + (signf(d) if d != 0.0 else 1.0) * (edge + 1.2)
		if absf(beside) <= track.width(float(rp["s0"])) * 0.5 - 1.0:
			return beside
		return lat
	return off

func _note_stuck() -> void:
	stats["stuck"] = int(stats["stuck"]) + 1
	_fail_note(4)
	# неудачный манёвр — бросить, а не повторять (обгон, заход на трамплин)
	if ov_r != null:
		_ov_end(false, "застрял")
	if not goal.is_empty() and String(goal["kind"]) != "vclass":
		goal = {}
	var at: Array = stats["stuck_at"]
	if at.size() < 12:
		at.append("s%.0f поперёк %.1f %s%s%s скор %.1f" % [r.s, _lat_now(), intent, "/" + String(goal["kind"]) if not goal.is_empty() else "", " срезка" if r.on_short else "", r.speed])
	rec_t = maxf(rec_t, 0.4)

# ---------------- события гонщика (диагностика и реакции) ----------------
func on_event(k: String, v) -> void:
	match k:
		"drift_start":
			stats["drifts"] = int(stats["drifts"]) + 1
			if in_drift_zone:
				stats["zone_drifts"] = int(stats["zone_drifts"]) + 1
		"drift_boost":
			stats["drift_boosts"] = int(stats["drift_boosts"]) + 1
			stats["drift_max"] = maxi(int(stats["drift_max"]), int(v))
		"trick":
			stats["tricks"] = int(stats["tricks"]) + 1
		"trick_land":
			stats["tricks_landed"] = int(stats["tricks_landed"]) + int(v)
		"trick_fail":
			stats["trick_fails"] = int(stats["trick_fails"]) + 1
			rec_t = maxf(rec_t, (1.0 - float(prof["recover"])) * 0.8)
		"double_jump":
			stats["double_jumps"] = int(stats["double_jumps"]) + 1
		"item_get":
			stats["item_get"] = int(stats.get("item_get", 0)) + 1
		"item_use":
			var it: Dictionary = stats["items"]
			it[String(v)] = int(it.get(String(v), 0)) + 1
		"ring":
			stats["rings"] = int(stats["rings"]) + 1
			if int(v) == ring_goal:
				stats["ring_hits"] = int(stats["ring_hits"]) + 1
				ring_goal = -1
		"geyser":
			stats["jet_launch"] = int(stats["jet_launch"]) + 1
		"roof_on":
			stats["vclass_roof"] = int(stats["vclass_roof"]) + 1
			vc_jump_t = -1.0
		"cyl_clear", "trash_clear", "bus_clear":
			stats["clears"] = int(stats["clears"]) + 1
		"hit", "hit_cyl", "hit_bus", "hit_trash", "hit_van":
			stats["hits"] = int(stats["hits"]) + 1
			rec_t = maxf(rec_t, (1.0 - float(prof["recover"])) * 0.9)
		"wall":
			stats["walls"] = int(stats["walls"]) + 1
			var wb: Dictionary = stats["wall_by"]
			var wk := intent + ("/" + String(goal["kind"]) if not goal.is_empty() else "") + (" турбо" if r.turbo_on else "") + (" занос" if r.drifting else "") + (" срезка" if r.on_short else "")
			wb[wk] = int(wb.get(wk, 0)) + 1
			if r.drifting:
				stats["drift_walls"] = int(stats["drift_walls"]) + 1
				if in_drift_zone:
					stats["zone_walls"] = int(stats["zone_walls"]) + 1
			if float(v) > 0.2:
				_fail_note(2 if float(v) > 0.45 else 1)
		"bump":
			stats["bumps"] = int(stats["bumps"]) + 1
		"spin":
			stats["spins"] = int(stats["spins"]) + 1
		"respawn":
			stats["respawns"] = int(stats["respawns"]) + 1
			rec_t = maxf(rec_t, 0.5)
		"finish":
			if DEBUG:
				print(summary_line())

## итог для отчёта и проверки
func summary() -> Dictionary:
	var s := stats.duplicate(true)
	s["finished"] = r.finished
	s["rank"] = r.rank
	s["time"] = r.finish_t
	var mr := int(stats["max_rank"])
	s["style_rank"] = String(RaceStyleData.RANKS[mr]["id"]) if mr >= 0 else "—"
	return s

func summary_line() -> String:
	var s := stats
	var mr := int(s["max_rank"])
	return "BOTSUM | %s %s | место %d | обгонов %d/%d (брошено %d, перекладок %d) | заносов %d, выходов с ускорением %d (макс. ур. %d), перекладок заноса %d | трюков %d, докручено %d, сорвано %d, двойных %d | макс. ранг %s | срезок %d | V-Class %d/%d на крыше | струя %d/%d | объездов %d, прыжков через %d, перепрыгнул %d | ударов %d, стен %d, толкотни %d, разворотов %d, выбирался %d | толчков %d (игрока %d) | предметы %s" % [
		r.title, String(s["tag"]), r.rank, int(s["overtakes"]), int(s["ov_tries"]), int(s["ov_abort"]), int(s["ov_flip"]),
		int(s["drifts"]), int(s["drift_boosts"]), int(s["drift_max"]), int(s["drift_links"]),
		int(s["tricks"]), int(s["tricks_landed"]), int(s["trick_fails"]), int(s["double_jumps"]), String(RaceStyleData.RANKS[mr]["id"]) if mr >= 0 else "—",
		int(s["shortcuts"]), int(s["vclass_roof"]), int(s["vclass_tries"]), int(s["jet_launch"]), int(s["jet_tries"]),
		int(s["dodges"]), int(s["jump_over"]), int(s["clears"]), int(s["hits"]), int(s["walls"]), int(s["bumps"]),
		int(s["spins"]), int(s["stuck"]), int(s["attacks"]), int(s["attacks_local"]), str(s["items"])] \
		+ " | V2: кольца %d из %d попыток (всего пролётов %d, отказов %d, двойных к кольцу %d) | трамплины %d/%d (отказ %d) | заносов брошено у стены %d, поправок %d, стен в заносе %d, в дрифт-зоне заносов %d / стен %d | толчков %d, давлений %d | осторожно %d | пути %s | обгон: пауз %d, продолжил %d, турбо %d, смен стороны %d" % [
		int(s["ring_hits"]), int(s["ring_tries"]), int(s["rings"]), int(s["ring_abort"]), int(s["ring_dj"]), int(s["ramp_ok"]), int(s["ramp_tries"]), int(s["ramp_abort"]),
		int(s["drift_abort"]), int(s["drift_save"]), int(s["drift_walls"]), int(s["zone_drifts"]), int(s["zone_walls"]), int(s["rams"]), int(s["press"]),
		int(s["careful"]), str(s["route"]), int(s["ov_pause"]), int(s["ov_resume"]), int(s["ov_turbo"]), int(s["ov_side_change"])]
