## Участник гонки: персонаж игры на ТЯГЕ-812. Один класс на всех — кем он управляется, решает не он:
##   kind "local"  — ввод игрока (RaceInput.from_actions) — race.gd;
##   kind "bot"    — ИИ (race_ai.gd);
##   kind "remote" — на хосте: ввод, присланный клиентом по сети; на клиенте — «кукла» (puppet), которая только
##                   показывает присланные хостом снимки (физику не считает).
## Физика одна — simulate(RaceInput, dt): разгон, тормоз, руль, занос с тремя уровнями заряда и ускорением на
## выходе, турбо с зарядом, прыжок и толчок с трамплина, приземление, удар о стену с отскоком, разворот на мыле,
## замедления от предметов. Числа — RaceData.PHYS. Обычная ТЯГА-812 кампании (tyaga.gd) здесь не используется и
## не меняется: общие у них модель, позы езды (TyagaClips) и звук мотора.
class_name RaceRider
extends CharacterBody3D

var race                       # race.gd
var rider_id := "pahan"        # кто (RaceVisual.RIDERS)
var title := "ПАХАН"
var slot := 0
var kind := "bot"              # local / bot / remote
var peer := 1                  # сетевой id владельца (1 — хост)
var puppet := false            # клиент: только показывает снимки хоста
var ai                         # RaceAI у бота
var net_input := RaceInput.new()   # хост: последний ввод удалённого игрока
var vis: RaceVisual
var pivot: Node3D              # наклоны и разворот поверх тела (видимые)
var smooth: Node3D             # сглаживание между шагами физики (top_level)
var prev_xf := Transform3D()
var cur_xf := Transform3D()
# ---- физика ----
var heading := 0.0
var vdir := Vector3.FORWARD
var speed := 0.0
var yaw_rate := 0.0
var drive_accel := 0.0
var drift_blend := 0.0
var drift_offset := 0.0
var drifting := false
var drift_dir := 0.0
var drift_t := 0.0
var drift_lvl := 0
var drift_air := 0.0
var boost_t := 0.0             # общее ускорение от заноса, площадок и других бонусов
var drift_boost_t := 0.0
var drift_boost_level := 0
var pad_boost_t := 0.0
var pad_boost_dir := Vector3.ZERO
var item_boost_t := 0.0        # ускорение от ТУРБО-БАЛЛОНА
var turbo := 30.0              # заряд турбо
var turbo_on := false
var spin_t := 0.0              # разворот на мыле
var spin_dir := 1.0
var slows := {}                # источник → [множитель, сколько ещё]
var side_v := Vector3.ZERO     # толчок вбок (выброс воздуха, столкновение)
var pull_v := Vector3.ZERO     # притяжение (супер-всасывание) — задаёт гонка
var shield_t := 0.0
var air_t := 0.0
var pop_v := 0.0               # толчок снизу на следующем шаге физики (пар теплотрассы), м/с
var was_floor := true
var wall_cd := 0.0            # пауза между эффектами удара
var wall_drift_cd := 0.0
var wall_push := Vector3.ZERO
var wall_yaw := 0.0
var wall_bounce_t := 0.0       # после отскока от стены: тот же контакт второй импульс не даёт
var wall_bounce_v := 0.0       # с какой скоростью в стену был тот отскок
var mass_k := 1.0              # масса для толкотни (RaceData.RIDER_MASS)
var wall_drive_t := 0.0
var hop_hold_elapsed := -1.0
var double_hop_used := false
var double_hop_cd := 0.0
var pushing_drive := false
var stuck_t := 0.0
var wrong_t := 0.0
var pace := 1.0                # множитель предела скорости (догоняющий механизм ботов)
var rev_t := 0.0               # сколько держит тормоз стоя (задний ход — не сразу)
var draft := 0.0               # 0..1: воздушный мешок за соперником (считает гонка)
var draft_t := 0.0
var overclock_t := 0.0         # РАЗГОН МОТОРА
var ramp_air := false          # в воздухе после трамплина или пара — можно крутить трюк
var air_src := ""              # откуда подбросило: "geyser" (струя), "roof" (сошёл с крыши V-Class) — для будущих трюков и комбо; гаснет при приземлении
var trick_t := 0.0             # идёт трюк
var trick_n := 0               # сколько трюков за этот прыжок
var trick_mode := 0
var trick_visual_mode := 0
var trick_visual_t := 0.0
var air_actions := {}
var air_tricks := PackedInt32Array()
var landed_tricks := PackedInt32Array()
var landed_tricks_qualified := false
var air_rings := {}
var air_invalid := false
var air_reward_cd := 0.0
var air_reward_due := Vector2.ZERO # x: секунды ускорения, y: заряд
var air_landing_notice := 0
var combo_seen := {}
var combo_paid := false
var pivot_pitch := 0.0
var jump_style := ""
var jump_visual_time := 0.0
var jump_visual_side := 0.0
var combo := 0                 # множитель комбо: трюки и заносы подряд
var combo_t := 0.0
var combo_done := false        # награда за длинное комбо уже выдана (один раз за комбо)
var style := RaceStyle.new()   # STYLE RANK (race_style.gd): единый счётчик наград, бафы рангов
var _style_sync_in := 0.0
var _style_sync_pts := 0.0
var trick_dur := 0.0           # длительность идущего трюка, с (от вертикальной скорости и времени полёта)
var trick_visual_dur := 0.0
var trick_ang := 0.0           # вид: угол вращения трюка сейчас, рад (0..TAU)
var trick_ang_v := 0.0         # и его угловая скорость (инерция гонщика и камера)
var trick_cam := Vector3.ZERO  # смещение камеры от трюка: x — тангаж, z — крен, y — прибавка FOV
var trick_settle_t := -1.0     # после докрученного трюка — затухающее «довращение» (инерция)
var trick_settle_mode := 0
var trick_snap_t := -1.0       # недокрутил: корпус с силой доворачивается к ближайшему положению
var trick_snap_ang := 0.0
var trick_snap_mode := 0
var land_kick := 0.0           # отдача посадки после трюка, 1 → 0 (вид: тело и камера)
var score := 0                 # очки стиля за гонку (трюки, заносы, мешок)
# ---- вид предметов ----
var item_shown := ""           # какой предмет сейчас висит над гонщиком
var item_node: Node3D
var aura_shield: Node3D        # три шестигранника фильтра вокруг гонщика
var aura_oc: Node3D            # кольца РАЗГОНА МОТОРА
var flame: Node3D              # пламя сзади при ускорении
var steer_vis := 0.0
var brake_vis := false
var lean := 0.0
# ---- гонка ----
var item := ""                 # что в руках
var item_cd := 0.0
var lap := 0                   # сколько кругов пройдено
var next_gate := 1             # какую контрольную точку ждём (0 — финиш)
var last_gate := 0
var s := 0.0                   # путь по трассе (главной дороге)
var prev_s := 0.0
var lat := 0.0
var half := 6.0
var on_short := false
var proj := {}
var dist := 0.0                # пройдено с начала гонки (для мест)
var rank := 1
var finished := false
var finish_t := 0.0
var lap_t0 := 0.0
var lap_times: Array = []
var best_lap := 0.0
var events: Array = []         # что было: [вид, значение] — для проверок и HUD
var disconnected := false
var snaps: Array = []          # клиент: снимки хоста [время хоста, положение, нос] — для кукол
var net_err := Vector3.ZERO    # клиент: поправка от хоста, которую ещё доводим (мягко)
var net_jump_count := 0
var net_jump_pending := 0
var net_trick_count := 0
var net_trick_pending := 0
var net_seq := 0               # хост: номер последнего учтённого ввода этого гонщика
var vis_off := Vector3.ZERO    # клиент: видимый сдвиг после поправки хоста — гаснет, чтобы не было рывка
# ---- звук ----
var engine: AudioStreamPlayer3D

func setup(r, who: String, k: int, how: String, shadows := true) -> void:
	race = r
	rider_id = who
	mass_k = float(RaceData.RIDER_MASS.get(who, 1.0))
	title = RaceVisual.rider_name(who)
	slot = k
	kind = how
	collision_layer = 2
	collision_mask = 1
	floor_snap_length = 0.35
	floor_max_angle = deg_to_rad(40.0)
	safe_margin = 0.04
	var cs := CollisionShape3D.new()
	var sh := SphereShape3D.new()
	sh.radius = float(RaceData.PHYS["radius"])
	cs.shape = sh
	cs.position = Vector3(0, float(RaceData.PHYS["radius"]), 0)
	add_child(cs)
	smooth = Node3D.new()
	smooth.top_level = true
	add_child(smooth)
	pivot = Node3D.new()
	smooth.add_child(pivot)
	vis = RaceVisual.new()
	pivot.add_child(vis)
	vis.setup(who, shadows)
	engine = AudioStreamPlayer3D.new()
	engine.stream = Tyaga._synth_hum()
	engine.bus = "SFX"
	engine.unit_size = 6.0
	engine.max_db = -4.0
	engine.volume_db = -14.0 if how == "local" else -20.0
	smooth.add_child(engine)

## Даже пологий трамплин на спуске определяется по разметке трассы.
func _ramp_here() -> bool:
	return race != null and race.track != null and proj.has("s") and not proj.get("short", false) and race.track.ramp_near(float(proj["s"]))

func place(xf: Transform3D) -> void:
	global_transform = Transform3D(Basis.IDENTITY, xf.origin)
	heading = atan2(xf.basis.z.x, xf.basis.z.z)
	vdir = Vector3(sin(heading), 0, cos(heading))
	speed = 0.0
	yaw_rate = 0.0
	drive_accel = 0.0
	drift_blend = 0.0
	drift_offset = 0.0
	velocity = Vector3.ZERO
	side_v = Vector3.ZERO
	pad_boost_t = 0.0
	drifting = false
	spin_t = 0.0
	ramp_air = false
	trick_t = 0.0
	trick_n = 0
	trick_mode = 0
	trick_visual_t = 0.0
	air_src = ""
	air_actions.clear()
	air_tricks.clear()
	air_rings.clear()
	air_invalid = false
	clear_combo(false)
	trick_dur = 0.0
	trick_visual_dur = 0.0
	trick_settle_t = -1.0
	trick_snap_t = -1.0
	land_kick = 0.0
	jump_style = ""
	pivot_pitch = 0.0
	air_t = 0.0
	was_floor = true
	wall_cd = 0.0
	wall_drift_cd = 0.0
	wall_push = Vector3.ZERO
	wall_yaw = 0.0
	wall_drive_t = 0.0
	hop_hold_elapsed = -1.0
	double_hop_used = false
	pushing_drive = false
	stuck_t = 0.0
	rev_t = 0.0
	prev_xf = _vis_xf()
	cur_xf = prev_xf
	smooth.global_transform = cur_xf

func fwd() -> Vector3:
	return Vector3(sin(heading), 0, cos(heading))

func ev(k: String, v = 0) -> void:
	events.append([k, v])
	if ai != null:
		ai.on_event(k, v)                       # диагностика и реакции бота (race_ai.gd)
	if events.size() > 200:
		events = events.slice(-120)
	if race != null:
		race.on_rider_event(self, k, v)
	if k == "fall" or k == "respawn":
		style_lose(k)

func slow_mul() -> float:
	var m := 1.0
	for k in slows:
		m = minf(m, float(slows[k][0]))
	return m

func add_slow(src: String, mul: float, t: float) -> void:
	slows[src] = [mul, t]

func boosting() -> bool:
	return boost_t > 0.0 or item_boost_t > 0.0 or turbo_on

## стильное действие: комбо (новое действие — множитель растёт) и STYLE RANK (повтор — меньше очков стиля).
## style_mul — множитель очков стиля. Во время трюка комбо регистрируется сразу, очки стиля ждут посадки.
func course_action(action: String, points: int, in_flight := false, style_mul := 1.0) -> void:
	if finished or (race != null and not race.authority) or (in_flight and air_invalid):
		return
	if in_flight:
		air_actions[action] = true
	if not combo_seen.has(action) and combo < int(RaceData.AIR.combo_limit):
		combo_seen[action] = true
		combo = combo_seen.size()
		combo_t = float(RaceData.AIR.combo_window)
		score += roundi(float(points) * (1.0 + 0.25 * float(combo - 1)))
		ev("combo", combo)
	_award_style(action, float(RaceStyleData.POINTS.get(action, 0.0)) * style_mul)

func _award_style(action: String, base: float, counts_for_turbo := true) -> void:
	if base > 0.0 and style.add(action, base, maxi(1, combo), counts_for_turbo) > 0.0:
		_style_confirm(action, "")

func _style_confirm(action: String, lost: String) -> void:
	_style_sync_pts = style.pts
	_style_sync_in = RaceStyleData.SYNC_INTERVAL
	var payload := [style.pts, action, lost, style.chances]
	if action != "" or lost != "":
		ev("style", payload)
	elif race != null and race.net != null:
		race.net.send_event(slot, "style", payload)

func style_lose(kind: String, k := 1.0) -> void:
	if race != null and not race.authority:
		return
	if style.lose(kind, k):
		_style_confirm("", kind)

## окно комбо истекло без ошибки: длинное комбо — турбо-импульс (один раз за комбо)
func _combo_finish() -> void:
	if combo_done or finished or (race != null and not race.authority):
		return
	var D := RaceStyleData
	if combo < D.COMBO_MIN or style.combo_pts < D.COMBO_PTS:
		return
	combo_done = true
	var i := mini(combo, D.COMBO_BOOST.size() - 1)
	boost_t = maxf(boost_t, float(D.COMBO_BOOST[i]))
	gain_turbo(float(D.COMBO_CHARGE[i]))
	ev("combo_finish", combo)

func clear_combo(notify := true) -> void:
	var had_combo := combo > 0
	combo = 0
	combo_t = 0.0
	combo_seen.clear()
	combo_paid = false
	combo_done = false
	style.combo_pts = 0.0
	landed_tricks.clear()
	air_reward_due = Vector2.ZERO
	air_landing_notice = 0
	if notify and had_combo and (race == null or race.authority):
		ev("combo", 0)

func register_air_source(source: String) -> void:
	air_src = source
	course_action(source, 35, true)

## полёт со стильного источника (трамплин, струя, пар, крыша) или через препятствие — трюк в нём даёт стиль
func air_qualified() -> bool:
	return RaceData.AIR.sources.has(air_src) or ["ring", "cyl_clear", "bus_clear", "trash_clear"].any(
		func(k): return air_actions.has(k))

func _trick_step(request: int, dt: float) -> void:
	if trick_t > 0.0:
		trick_t = maxf(0.0, trick_t - dt)
		if is_zero_approx(trick_t):
			# ровно ноль: иначе крошечный остаток засчитал бы трюк ещё раз кадром позже — с пустым видом 0
			# (ошибка «air_0» при начислении стиля)
			trick_t = 0.0
			trick_n += 1
			air_tricks.append(trick_mode)
			course_action("air_%d" % trick_mode, 70, true, 0.0)
			trick_mode = 0
	if request >= 1 and request <= 5 and not air_invalid and trick_t <= 0.0 and trick_n < int(RaceData.AIR.flight_limit):
		trick_mode = request
		trick_dur = trick_duration(request)
		trick_t = trick_dur
		ev("trick", request)

## Длительность вращения = база вида (сальто тяжелее бочки) × растяжение от оставшегося полёта: долгий полёт —
## размашистее (не больше spin_slow), короткий — быстрее, но не быстрее spin_pop (сильный толчок вверх — резче):
## начал поздно — не докрутишь.
func trick_duration(mode: int) -> float:
	var A := RaceData.AIR
	var base := float(A.spin_dur[mode])
	var vy := velocity.y
	var pop := lerpf(float(A.spin_pop[1]), float(A.spin_pop[0]), clampf((vy + 2.0) / 12.0, 0.0, 1.0))
	var g := float(RaceData.PHYS["gravity"])
	var h := _height_above_ground()
	var t_air := (maxf(vy, -40.0) + sqrt(maxf(0.0, vy * vy + 2.0 * g * h))) / g
	return base * clampf(t_air * float(A.spin_air_k), pop, float(A.spin_slow))

## высота низа гонщика над дорогой (луч вниз по миру), м
func _height_above_ground() -> float:
	if not is_inside_tree():
		return 0.0
	var from := global_position + Vector3.UP * 0.3
	var q := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 40.0, 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return 0.0
	return maxf(0.0, global_position.y - (hit["position"] as Vector3).y)

func _finish_air(vy: float, off_road: bool) -> void:
	var attempted := trick_n > 0 or trick_t > 0.0
	var is_authority: bool = race == null or race.authority
	var clean := not air_invalid and not off_road and spin_t <= 0.0 and vy >= -float(RaceData.AIR.safe_landing_v)
	if not clean or trick_t > 0.0001:
		clear_combo()
		if attempted and is_authority:
			ev("trick_fail", 0)
			style_lose("trick_fail" if clean else "bad_landing")
	elif attempted or not air_actions.is_empty():
		var qualified := air_qualified()
		if qualified:
			course_action("land", 45, false, 1.0 + float(trick_n) * float(RaceStyleData.POINTS["land_trick"]) / float(RaceStyleData.POINTS["land"]))
		if attempted and is_authority:
			landed_tricks = air_tricks.duplicate()
			landed_tricks_qualified = qualified
			air_landing_notice = trick_n
		# An ordinary hop remains useful for practice. A course obstacle or powered launch
		# must be part of the flight to earn extra propulsion.
		var chain := 0                         # цепочка оплачивается в конце комбо (_combo_finish, STYLE RANK)
		if qualified and (trick_n > 0 or chain > 0) and air_reward_cd <= 0.0 and is_authority:
			var base := float(RaceData.AIR.trick_boost) if trick_n > 0 else 0.0
			var seconds := minf(float(RaceData.AIR.boost_cap), base + maxi(0, trick_n - 1) * float(RaceData.AIR.extra_trick_boost) + chain * float(RaceData.AIR.combo_boost))
			var charge := float(RaceData.AIR.trick_charge) if trick_n > 0 else 0.0
			charge = minf(float(RaceData.AIR.charge_cap), charge + maxi(0, trick_n - 1) * float(RaceData.AIR.extra_trick_charge) + chain * float(RaceData.AIR.combo_charge))
			air_reward_due = Vector2(seconds, charge)
	trick_n = 0
	trick_t = 0.0
	trick_mode = 0
	trick_visual_t = 0.0
	air_invalid = false
	air_actions.clear()
	air_tricks.clear()
	air_rings.clear()
	if race == null:
		settle_air_landing()

# Pending landing rewards are settled after rider contact and track events.
# An impact or respawn in the landing frame cancels them via clear_combo().
func settle_air_landing() -> void:
	if finished or disconnected:
		landed_tricks.clear()
		air_landing_notice = 0
		air_reward_due = Vector2.ZERO
		return
	for mode in landed_tricks:
		var action := "air_%d" % mode
		var base := float(RaceStyleData.POINTS[action]) if landed_tricks_qualified else float(RaceStyleData.FLAT_TRICK_POINTS[mode])
		_award_style(action, base, landed_tricks_qualified)
	landed_tricks.clear()
	if air_landing_notice > 0:
		ev("trick_land", air_landing_notice)
		air_landing_notice = 0
	if air_reward_due.x <= 0.0:
		return
	var seconds := air_reward_due.x
	gain_turbo(air_reward_due.y)
	air_reward_due = Vector2.ZERO
	combo_paid = true
	air_reward_cd = float(RaceData.AIR.reward_cd)
	boost_t = maxf(boost_t, seconds)
	ev("air_reward", seconds)

func play_air_trick(mode: int) -> void:
	if mode < 1 or mode > 5:
		return
	trick_visual_mode = mode
	# свой трюк — точная длительность из физики; у кукол соперников — обычная
	trick_visual_dur = trick_dur if trick_mode == mode and trick_dur > 0.0 else float(RaceData.AIR.spin_dur[mode])
	trick_visual_t = trick_visual_dur
	trick_settle_t = -1.0
	trick_snap_t = -1.0

## посадка после трюка: если вид ещё крутится (кукла соперника) — быстрый доворот; отдача тела и камеры
func trick_landed_visual(n: int) -> void:
	if trick_visual_t > 0.0:
		trick_failed_visual()
	land_kick = clampf(0.55 + 0.15 * float(n), 0.55, 1.0)

## трюк оборвался у земли: корпус с силой доворачивается к ближайшему положению (вид)
func trick_failed_visual() -> void:
	if trick_visual_t > 0.0 and trick_visual_mode > 0:
		trick_snap_ang = wrapf(trick_ang, -PI, PI)
		trick_snap_mode = trick_visual_mode
		trick_snap_t = 0.0
	trick_visual_t = 0.0
	trick_settle_t = -1.0

func gain_turbo(n: float) -> void:
	if n > 0.0:
		n *= style.turbo_mul()                   # бафы STYLE RANK: всё, что пополняет турбо
	turbo = minf(float(RaceData.PHYS["turbo_max"]), turbo + n)

func drift_level() -> int:
	return drift_lvl

static func steer_rate_at(spd: float) -> float:
	var P := RaceData.PHYS
	var magnitude := absf(spd)
	var mix := smoothstep(0.0, float(P["vmax"]), magnitude)
	return lerpf(float(P["steer_low"]), float(P["steer"]), mix) * minf(1.0, magnitude / float(P["steer_full_speed"]))

func _drift_max_rate() -> float:
	var P := RaceData.PHYS
	return minf(float(P["steer_drift"]), float(P["drift_lateral_accel"]) / maxf(1.0, speed))

## Какой руль нужен боту для этой угловой скорости дуги (рад/с, + вправо).
func steer_for_rate(rate_right: float) -> float:
	var into := inverse_lerp(float(RaceData.PHYS["drift_turn_min"]), _drift_max_rate(), rate_right * drift_dir)
	return (clampf(into, 0.0, 1.0) * 2.0 - 1.0) * drift_dir

func _drive(inp: RaceInput, dt: float, limit: float, base_limit: float, engine_mul: float, brake_mul: float, road_grip: float, boost_accel: float) -> Vector3:
	var P := RaceData.PHYS
	var throttle := inp.throttle
	var goal := 0.0
	var effort := float(P["coast"])
	var bonus := 0.0
	var pad_effort := 0.0
	var grip := road_grip * lerpf(1.0, float(P["drift_long_grip"]), drift_blend)
	if inp.brake > 0.05:
		# Задний ход включается после полной остановки и паузы.
		rev_t = 0.0 if speed > 0.05 else rev_t + dt
		effort = float(P["brake"]) * inp.brake * brake_mul * grip
		if rev_t >= float(P["rev_delay"]) or speed < -0.5:
			goal = -float(P["rev_max"])
			effort = float(P["rev_accel"]) * grip
	else:
		rev_t = 0.0
		if (boost_t > 0.0 or item_boost_t > 0.0) and speed > -0.5:
			throttle = 1.0
		if throttle > 0.05:
			goal = limit * throttle
			effort = float(P["over_drag"])
			if speed < goal:
				var k := pow(clampf(speed / maxf(1.0, base_limit), 0.0, 1.0), float(P["accel_curve"]))
				effort = lerpf(float(P["accel_low"]), float(P["accel"]), k) * engine_mul * throttle
				bonus = boost_accel * throttle
				if pad_boost_t > 0.0 and bonus > 0.0:
					pad_effort = effort + bonus
				var drive_recovery := _wall_drive_scale()
				effort *= grip * drive_recovery
				bonus *= drive_recovery
	var direction := signf(goal - speed)
	drive_accel = lerpf(drive_accel, direction * effort, 1.0 - exp(-float(P["drive_response"]) * dt))
	if pad_effort > 0.0:
		# Площадка сохраняет прежнюю силу и толкает по своей трёхмерной касательной.
		var horizontal := Vector2(pad_boost_dir.x, pad_boost_dir.z).length()
		return pad_boost_dir * (minf(goal - speed, pad_effort * dt) / horizontal)
	speed = move_toward(speed, goal, maxf(0.0, drive_accel * direction + bonus) * dt)
	return Vector3.ZERO

func _steer(inp: RaceInput, dt: float, grounded: bool, surface_grip: float, charge_mul: float) -> void:
	var P := RaceData.PHYS
	var road_rate := inp.steer * steer_rate_at(speed)
	var drift_turn := road_rate
	var slip_target := 0.0
	if not drifting and inp.drift and grounded and wall_drift_cd <= 0.0 and speed >= float(P["drift_min"]) and absf(inp.steer) > float(P["drift_enter_steer"]):
		drifting = true
		drift_dir = signf(inp.steer)
		drift_t = 0.0
		drift_lvl = 0
		drift_air = 0.0
		ev("drift_start", int(drift_dir))
	if drifting:
		drift_air = 0.0 if grounded else drift_air + dt
		if not inp.drift or speed < float(P["drift_min"]) * 0.7 or drift_air > 0.35:
			_end_drift(inp.drift)
		else:
			var into := (clampf(inp.steer * drift_dir, -1.0, 1.0) + 1.0) * 0.5
			var drift_rate := lerpf(float(P["drift_turn_min"]), _drift_max_rate(), into)
			drift_turn = drift_dir * drift_rate
			slip_target = drift_dir * lerpf(float(P["drift_slip_min"]), float(P["drift_slip"]), into)
			if grounded:
				# Накопление заряда зависит от дуги, встречный руль распускает её.
				drift_t += dt * clampf(0.35 + drift_rate / 0.9, 0.0, 1.4) * charge_mul
				while drift_lvl < P["drift_levels"].size() and drift_t >= float(P["drift_levels"][drift_lvl]):
					drift_lvl += 1
					ev("drift_lvl", drift_lvl)
	var response := float(P["drift_response"] if drifting else P["drift_recovery"])
	var settle := 1.0 - exp(-response * dt)
	drift_blend = lerpf(drift_blend, 1.0 if drifting else 0.0, settle)
	drift_offset = lerpf(drift_offset, slip_target, settle)
	var traction := _wall_drive_scale()
	var rate := lerpf(road_rate, drift_turn, drift_blend) * lerpf(float(P["wall_steer_min"]), 1.0, traction)
	if not grounded:
		rate *= float(P["air_steer"])
	var target_yaw := -rate if speed >= 0.0 else rate
	var steer_response := float(P["steer_response"])
	var drift_yaw_response := float(P["drift_yaw_response"])
	var yaw_response := drift_yaw_response if drifting else lerpf(steer_response, drift_yaw_response, drift_blend)
	yaw_rate = lerpf(yaw_rate, target_yaw, 1.0 - exp(-yaw_response * dt))
	var turn := yaw_rate * dt
	if not grounded:
		heading = wrapf(heading + turn, -PI, PI)
		return

	# Корпус поворачивается раньше вектора движения, сцепление ограничивает боковое ускорение.
	var travel_yaw := atan2(vdir.x, vdir.z)
	var slip := angle_difference(travel_yaw, heading)
	var limit := lerpf(float(P["slip_limit"]), float(P["drift_slip_limit"]), drift_blend)
	turn = clampf(turn, minf(0.0, -limit - slip), maxf(0.0, limit - slip))
	heading = wrapf(heading + turn, -PI, PI)
	var speed_mix := clampf(absf(speed) / float(P["vmax"]), 0.0, 1.0)
	var grip := lerpf(lerpf(float(P["grip_low"]), float(P["grip"]), speed_mix), float(P["grip_drift"]), drift_blend) * surface_grip
	var lateral_accel := lerpf(float(P["lateral_accel"]), float(P["drift_lateral_accel"]), drift_blend)
	# Сразу после удара шины постепенно забирают скольжение под контроль.
	grip *= traction
	var max_step := lateral_accel * traction * sqrt(surface_grip) / maxf(1.0, absf(speed)) * dt
	# Частичное упреждение сглаживает дугу. Скорость смещения всё ещё ограничивает сцепление.
	var drift_lead := turn * drift_blend * float(P["drift_yaw_follow"]) / (dt * float(P["grip_drift"]))
	var aim := heading + drift_offset + drift_lead
	var step := angle_difference(travel_yaw, aim) * (1.0 - exp(-grip * dt))
	vdir = vdir.rotated(Vector3.UP, clampf(step, -max_step, max_step)).normalized()

# ---------------- шаг физики ----------------
func simulate(inp: RaceInput, dt: float, go: bool) -> void:
	var P := RaceData.PHYS
	var fl := is_on_floor()
	if not go or finished and kind == "remote":
		inp = RaceInput.new()
	wall_cd = maxf(0.0, wall_cd - dt)
	wall_drift_cd = maxf(0.0, wall_drift_cd - dt)
	wall_drive_t = maxf(0.0, wall_drive_t - dt)
	wall_bounce_t = maxf(0.0, wall_bounce_t - dt)
	wall_push = (wall_push * exp(-float(P["wall_recoil_decay"]) * dt)).move_toward(Vector3.ZERO, float(P["wall_recoil_drag"]) * dt)
	wall_yaw *= exp(-float(P["wall_yaw_decay"]) * dt)
	double_hop_cd = maxf(0.0, double_hop_cd - dt)
	item_cd = maxf(0.0, item_cd - dt)
	shield_t = maxf(0.0, shield_t - dt)
	boost_t = maxf(0.0, boost_t - dt)
	drift_boost_t = maxf(0.0, drift_boost_t - dt)
	pad_boost_t = maxf(0.0, pad_boost_t - dt)
	item_boost_t = maxf(0.0, item_boost_t - dt)
	overclock_t = maxf(0.0, overclock_t - dt)
	air_reward_cd = maxf(0.0, air_reward_cd - dt)
	if fl and combo_t > 0.0:
		combo_t = maxf(0.0, combo_t - dt)
		if combo_t <= 0.0:
			_combo_finish()
			clear_combo()
	if go and (race == null or race.authority):
		var before := style.rank
		style.recover(dt, fl and not is_on_wall() and spin_t <= 0.0 and not has_meta("fell"))
		style.tick(dt, RaceStyleData.FREEZE_IN_AIR and (trick_t > 0.0 or (not fl and (ramp_air or air_qualified()))))
		_style_sync_in -= dt
		if race != null and race.net != null and (style.rank != before or (_style_sync_in <= 0.0 and style.pts != _style_sync_pts)):
			_style_confirm("", "")
	for k in slows.keys():
		slows[k][1] = float(slows[k][1]) - dt
		if float(slows[k][1]) <= 0.0:
			slows.erase(k)
	# разворот на мыле: управления нет, нос крутится, скорость падает
	var spinning := spin_t > 0.0
	if spinning:
		spin_t -= dt
		heading += spin_dir * 9.0 * dt
		speed = move_toward(speed, 0.0, 16.0 * dt)
		inp = RaceInput.new()
		yaw_rate = 0.0
		drift_blend = 0.0
		drift_offset = 0.0
		drifting = false
	# предел скорости
	var wx = race.weather if race != null else null          # погода (race_weather.gd)
	var vlim: float = float(P["vmax"]) * pace * slow_mul()
	if wx != null and wx.wind != Vector3.ZERO:
		vlim += (wx.wind as Vector3).dot(fwd()) * 0.25            # по ветру быстрее, против — медленнее
	var off_road := absf(lat) > half + 0.2
	if off_road:
		vlim *= float(P["shoulder_slow"])
	vlim *= lerpf(1.0, float(P["drift_slow"]), drift_blend)
	if overclock_t > 0.0:
		vlim += float(RaceData.ITEMS["overclock"]["add"])
	vlim += float(P["draft_add"]) * draft                      # воздушный мешок за соперником
	# турбо: только с газом — оно усиливает тягу и поднимает предел, а не «ставит» скорость.
	# Держишь — расходуется; копится понемногу само, в воздухе, в мешке, заносами и трюками.
	var want_turbo: bool = inp.boost and go and not spinning and inp.brake <= 0.05 and inp.throttle > 0.05 and speed > -0.5
	turbo_on = want_turbo and (turbo > (0.5 if turbo_on else float(P["turbo_min"])))
	if turbo_on:
		turbo = maxf(0.0, turbo - float(P["turbo_use"]) * dt)
		if turbo <= 0.0:
			turbo_on = false
	elif go:
		var regen: float = float(P["turbo_regen"]) + (float(P["turbo_air"]) if not fl else 0.0) + float(P["draft_turbo"]) * draft
		if overclock_t > 0.0:
			regen *= float(RaceData.ITEMS["overclock"]["regen"])
		gain_turbo(regen * dt)
	var base_lim := vlim                                       # предел без ускорений — по нему считается кривая тяги
	var add := 0.0
	var boost_accel := 0.0
	if boost_t > 0.0 or turbo_on:
		add = float(P["boost_add"])
		boost_accel = float(P["boost_accel"])
		# Сила других ускорителей сохраняет приоритет при пересечении бонусов.
		if drift_boost_t > 0.0 and pad_boost_t <= 0.0 and not turbo_on and item_boost_t <= 0.0:
			add = float(P["drift_boost_add"][drift_boost_level - 1])
			boost_accel = float(P["drift_boost_accel"][drift_boost_level - 1])
	if item_boost_t > 0.0:
		add = maxf(add, float(P["item_add"]))
		boost_accel = float(P["item_accel"])
	vlim += add
	var road_grip := float(P["shoulder_grip"]) if off_road else 1.0
	var engine_mul: float = wx.mod("accel") if wx != null else 1.0
	if overclock_t > 0.0:
		engine_mul *= float(RaceData.ITEMS["overclock"]["acc"])
	# бафы STYLE RANK: тяга мотора и ускорителей (предел скорости не трогаем)
	var style_k := style.accel_mul()
	engine_mul *= style_k
	boost_accel *= style_k
	pushing_drive = inp.throttle > 0.1 or inp.brake > 0.1
	var pad_push := _drive(inp, dt, vlim, base_lim, engine_mul, wx.mod("brake") if wx != null else 1.0, road_grip, boost_accel)
	brake_vis = inp.brake > 0.05 and speed > 2.0
	steer_vis = lerpf(steer_vis, inp.steer, 1.0 - exp(-8.0 * dt))
	if not spinning:
		var grip: float = wx.mod("grip") if wx != null else 1.0
		_steer(inp, dt, fl, grip * road_grip, wx.mod("charge") if wx != null else 1.0)
		heading = wrapf(heading + wall_yaw * dt, -PI, PI)
	if pad_push != Vector3.ZERO:
		var motion := vdir * speed + Vector3(pad_push.x, 0, pad_push.z)
		var reversing := speed < 0.0 and motion.dot(vdir) < 0.0
		speed = -motion.length() if reversing else motion.length()
		if not is_zero_approx(speed):
			vdir = motion / speed
	side_v = side_v.move_toward(Vector3.ZERO, 9.0 * dt)
	# Изменение тяги ограничено в _drive. Вся учтённая скорость колёс попадает в движение.
	var hv := vdir * speed + side_v + pull_v + wall_push
	if wx != null and wx.wind != Vector3.ZERO and fl and go:          # до старта ветер не двигает
		var side := fwd().cross(Vector3.UP)
		hv += side * (wx.wind as Vector3).dot(side) * 0.22          # порыв сбоку сносит
	if not fl:
		_trick_step(inp.trick if go and not spinning else 0, dt)
	# прыжок, склон, полёт
	if fl:
		if pop_v > 0.0:
			velocity = Vector3(hv.x, pop_v, hv.z)      # подбросило снизу (пар теплотрассы)
			pop_v = 0.0
			ramp_air = true
			register_air_source(air_src if not air_src.is_empty() else "steam")
		elif inp.jump and go and spin_t <= 0.0:
			velocity = Vector3(hv.x, float(P["hop"]), hv.z)
			ramp_air = get_floor_normal().y < 0.9999 and _ramp_here()
			if ramp_air:
				register_air_source("ramp")
			hop_hold_elapsed = 0.0 if inp.jump_held else -1.0
			ev("jump", 0)
		else:
			var n := get_floor_normal()
			var vy := -(n.x * hv.x + n.z * hv.z) / maxf(0.3, n.y)
			velocity = Vector3(hv.x, vy, hv.z)
	else:
		velocity = Vector3(hv.x, _air_vertical(inp, dt, go and not spinning) + pad_push.y, hv.z)
	var vy_before := velocity.y
	var from := global_position
	move_and_slide()
	var floor_now := is_on_floor()
	# слетел с трамплина: толчок вверх — прыжок выше и веселее
	if was_floor and not floor_now and not inp.jump and not ramp_air and vy_before > 0.5 and _ramp_here():
		velocity.y += 3.2
		hop_hold_elapsed = -1.0
		ramp_air = true
		register_air_source("ramp")
		ev("ramp", 0)
	_resolve_wall_contacts(Vector3(hv.x, 0.0, hv.z), from)
	# приземление
	if floor_now:
		if not was_floor and air_t > 0.22:
			speed *= float(P["land_keep"])
			@warning_ignore("narrowing_conversion")
			ev("land", air_t)
			vis.squash = clampf(air_t * 1.6, 0.4, 1.4)
		if not was_floor or trick_n > 0 or trick_t > 0.0:
			_finish_air(vy_before, off_road)
		else:
			air_invalid = false
		ramp_air = false
		air_src = ""
		hop_hold_elapsed = -1.0
		double_hop_used = false
		air_t = 0.0
	else:
		air_t += dt
	was_floor = floor_now
	_after_step()

func _air_vertical(inp: RaceInput, dt: float, can_jump: bool) -> float:
	var P := RaceData.PHYS
	var vy := velocity.y - float(P["gravity"]) * dt
	if can_jump and inp.jump:

		if not double_hop_used and double_hop_cd <= 0.0:          # у ботов — те же правила (раньше им было нельзя)
			double_hop_used = true
			double_hop_cd = float(P["double_hop_cooldown"])
			hop_hold_elapsed = -1.0
			ev("double_jump", 0)
			var hop := float(P["hop"])
			var impulse := hop * float(P["double_hop_ratio"])
			return maxf(vy, 0.0) + impulse
	if hop_hold_elapsed < 0.0:
		return vy
	if not can_jump or not inp.jump_held or vy <= 0.0 or is_on_ceiling():
		hop_hold_elapsed = -1.0
		return vy
	var delay := float(P["hop_hold_delay"])
	var duration := float(P["hop_hold_time"])
	var previous_lift := clampf(hop_hold_elapsed - delay, 0.0, duration)
	hop_hold_elapsed += dt
	var lift := clampf(hop_hold_elapsed - delay, 0.0, duration)
	if previous_lift <= 0.0 and lift > 0.0:
		ev("jump_lift", 0)
	if lift >= duration:
		hop_hold_elapsed = -1.0
	return vy + (lift - previous_lift) * float(P["hop_hold_accel"])

func _wall_drive_scale() -> float:
	var P := RaceData.PHYS
	var recovery := clampf(wall_drive_t / float(P["wall_drive_recover"]), 0.0, 1.0)
	return lerpf(float(P["wall_drive_min"]), 1.0, (1.0 - recovery) * (1.0 - recovery))

func _resolve_wall_contacts(incoming: Vector3, from: Vector3) -> void:
	if not is_on_wall():
		return
	var P := RaceData.PHYS
	var floor_dot := cos(floor_max_angle + 0.01)
	var contact_normals := PackedVector3Array()
	var motion := incoming
	var drive := vdir * speed
	var impact := 0.0
	var spin_impulse := 0.0
	var bounced := 0.0
	var center := from + up_direction * float(P["radius"]) - fwd() * float(P["wall_com_offset"])
	for i in get_slide_collision_count():
		var contact := get_slide_collision(i)
		center += contact.get_travel()
		for j in contact.get_collision_count():
			var normal := contact.get_normal(j)
			# Предел уклона тот же, что у Godot для пола и потолка.
			if absf(normal.dot(up_direction)) >= floor_dot:
				continue
			normal = Vector3(normal.x, 0.0, normal.z).normalized()
			contact_normals.append(normal)
			# движущееся тело (машина события) — сближение считается относительно него; у стен move_v нет
			var body := contact.get_collider(j)
			var mv: Vector3 = body.get_meta("move_v", Vector3.ZERO) if body != null else Vector3.ZERO
			var mvn := mv.dot(normal)
			var closing := -motion.dot(normal) + mvn
			if closing <= 0.0:
				continue
			var alignment := clampf(closing / motion.length(), 0.0, 1.0)
			var strength := clampf(closing / float(P["wall_full_impact_speed"]), 0.0, 1.0)
			var keep := clampf(1.0 - float(P["wall_friction"]) * alignment * strength, 0.0, 1.0)
			var rebound := rebound_speed(closing, alignment)
			if wall_bounce_t > 0.0 and closing < wall_bounce_v + float(P["wall_rebound_repeat"]):
				rebound = 0.0                       # тот же контакт: импульс уже был — только скольжение
			bounced = maxf(bounced, rebound)
			var after := motion.slide(normal) * keep + normal * (rebound + mvn)
			var arm := contact.get_position(j) - center
			arm.y = 0.0
			spin_impulse += arm.limit_length(float(P["radius"])).cross(after - motion).y
			motion = after
			# Отскок хранится отдельно от тяги. Газ не поглощает этот импульс.
			drive = drive.slide(normal) * keep + normal * minf(mvn, 0.0)      # в корму уезжающей машины: дальше едет с её скоростью
			side_v = side_v.slide(normal) * keep
			wall_push = wall_push.slide(normal) * keep + normal * (rebound + maxf(mvn, 0.0))   # машина наезжает — толкает
			impact = maxf(impact, closing)
	if bounced > 0.5:
		wall_bounce_t = float(P["wall_rebound_cd"])
		wall_bounce_v = impact
	if impact <= 0.0:
		return

	# На стыке блоков оставляем возможную касательную к обеим граням.
	if contact_normals.size() > 1:
		motion = _clip_to_contacts(motion, contact_normals)
		drive = _clip_to_contacts(drive, contact_normals)
		side_v = _clip_to_contacts(side_v, contact_normals)
		wall_push = _clip_to_contacts(wall_push, contact_normals)
	velocity = Vector3(motion.x, velocity.y, motion.z)
	_set_contact_drive(drive)
	_absorb_impact(impact, spin_impulse)
	if wall_cd <= 0.0 and impact >= float(P["wall_feedback_min_speed"]):
		wall_cd = 0.25
		ev("wall", clampf(impact / float(P["wall_full_impact_speed"]), 0.0, 1.0))
		if impact < float(RaceData.AIR.hard_hit):
			style_lose("light_hit", RaceStyleData.LIGHT_HIT_K * clampf(impact / float(RaceData.AIR.hard_hit), 0.2, 1.0))

static func rebound_speed(closing: float, alignment: float, rider := false) -> float:
	var p := RaceData.PHYS
	# гонщик о гонщика — свои пороги: корпуса мягче стены, но и лёгкий толчок ощутим
	var solid := smoothstep(float(p.bump_rebound_min), float(p.bump_rebound_full), closing) if rider else smoothstep(float(p.wall_rebound_min_speed), float(p.wall_rebound_full), closing)
	var grazing := float(p.wall_rebound_alignment)
	# Мягкое насыщение сохраняет разницу между ударами на гоночной скорости.
	var cap := float(p.bump_rebound_max) if rider else float(p.wall_rebound_max_speed)
	var speed_out := cap * (1.0 - exp(-closing * float(p.bump_restitution if rider else p.wall_restitution) / cap))
	return speed_out * solid * smoothstep(grazing, grazing * 2.0, alignment)

static func _clears_contacts(v: Vector3, normals: PackedVector3Array) -> bool:
	for normal in normals:
		if v.dot(normal) < -0.001:
			return false
	return true

static func _clip_to_contacts(v: Vector3, normals: PackedVector3Array) -> Vector3:
	if _clears_contacts(v, normals):
		return v
	# Ближайший допустимый вектор в плоскости дороги лежит на одной из касательных
	# либо равен нулю, когда обе грани блокируют движение.
	var best := Vector3.ZERO
	for normal in normals:
		var tangent := v.slide(normal)
		if tangent.length_squared() > best.length_squared() and _clears_contacts(tangent, normals):
			best = tangent
	return best

func _set_contact_drive(drive: Vector3) -> void:
	drive.y = 0.0
	var along_travel := drive.dot(vdir)
	var backing := along_travel < 0.0 if not is_zero_approx(along_travel) else speed < 0.0
	speed = drive.length() * (-1.0 if backing else 1.0)
	vdir = fwd() if is_zero_approx(speed) else drive / speed

func _absorb_impact(impact: float, spin_impulse: float) -> void:
	var P := RaceData.PHYS
	if impact >= float(RaceData.AIR.hard_hit):
		clear_combo()
		air_invalid = true
		style_lose("hard_hit")
	var yaw_limit := float(P["wall_yaw_max"])
	wall_yaw = clampf(wall_yaw + spin_impulse * float(P["wall_yaw_gain"]), -yaw_limit, yaw_limit)
	var drive_cut := smoothstep(float(P["wall_rebound_min_speed"]), float(P["wall_control_full"]), impact)
	var recovery := drive_cut * float(P["wall_drive_recover"])
	if recovery > wall_drive_t:
		wall_drive_t = recovery
		drive_accel *= _wall_drive_scale()
	if drifting and impact >= float(P["wall_drift_break_speed"]):
		wall_drift_cd = float(P["wall_drift_recover"])
		_end_drift(true, false)

## Два гонщика равной массы разделяют нормальную скорость. Остаток отскока
## живёт в том же канале, что и удар о стену, и входит в снимок хоста.
func rider_contact(normal: Vector3, incoming: Vector3, after: Vector3, rebound: float, closing: float, point: Vector3) -> void:
	var center := global_position - fwd() * float(RaceData.PHYS.wall_com_offset)
	var arm := point - center
	arm.y = 0.0
	side_v = side_v.slide(normal)
	wall_push = wall_push.slide(normal) + normal * rebound
	_set_contact_drive(after - wall_push - side_v - pull_v)
	velocity.x = after.x
	velocity.z = after.z
	_absorb_impact(closing, arm.cross(after - incoming).y)

func _end_drift(still_held: bool, reward := true) -> void:
	var P := RaceData.PHYS
	if reward and drift_lvl > 0:
		course_action("drift", 40 * drift_lvl, false, float(drift_lvl))
		var duration := float(P["drift_boost"][drift_lvl - 1])
		boost_t = maxf(boost_t, duration)
		if duration >= drift_boost_t:
			drift_boost_t = duration
			drift_boost_level = drift_lvl
		gain_turbo(float(P["drift_turbo"][drift_lvl - 1]))
		ev("drift_boost", drift_lvl)
	drifting = false
	drift_lvl = 0
	drift_t = 0.0
	if still_held:
		ev("drift_cut", 0)

## разворот (мыльная лужа): щит его съедает
func spin_out(t: float, src: String) -> bool:
	if shield_t > 0.0:
		shield_t = 0.0
		ev("blocked", src)
		return false
	spin_t = t
	spin_dir = -1.0 if randf() < 0.5 else 1.0
	if drifting:
		_end_drift(false)
	clear_combo()
	air_invalid = true
	style_lose("spin", RaceStyleData.ITEM_HIT_K)
	ev("spin", src)
	return true

## воздействие предмета соперника: щит его съедает
func hit_by(src: String) -> bool:
	if shield_t > 0.0:
		shield_t = 0.0
		ev("blocked", src)
		return false
	if src != "trash":
		clear_combo()
		air_invalid = true
		style_lose("item", RaceStyleData.ITEM_HIT_K)
	return true

# ---------------- вид ----------------
## Предмет в руках виден всем: его модель висит над гонщиком и крутится (соперники тоже — видно, чего ждать).
## Фильтр — три шестигранника по кругу, РАЗГОН МОТОРА — светящиеся кольца, ускорение — пламя за пылесосом.
func _item_vis(dt: float) -> void:
	if item != item_shown:
		item_shown = item
		if item_node != null and is_instance_valid(item_node):
			item_node.queue_free()
		item_node = null
		if item != "":
			item_node = RaceItems.model(item, 0.62)
			item_node.position = Vector3(0, 2.25, -0.35)
			smooth.add_child(item_node)
			item_node.scale = Vector3.ONE * 1.5
			item_node.create_tween().tween_property(item_node, "scale", Vector3.ONE * 0.62, 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	if item_node != null and is_instance_valid(item_node):
		item_node.rotation.y += dt * 2.4
		item_node.position.y = 2.25 + sin(Time.get_ticks_msec() * 0.004 + float(slot)) * 0.07
	if shield_t > 0.0:
		if aura_shield == null:
			aura_shield = Node3D.new()
			aura_shield.position = Vector3(0, 0.9, 0)
			smooth.add_child(aura_shield)
			for k in 3:
				var h := RaceItems.model("filter", 0.75)
				var a := TAU * k / 3.0
				h.position = Vector3(sin(a) * 1.15, 0, cos(a) * 1.15)
				h.rotation.y = a
				aura_shield.add_child(h)
		@warning_ignore("integer_division")
		aura_shield.visible = shield_t > 1.5 or int(Time.get_ticks_msec() / 120) % 2 == 0      # под конец мигает
		aura_shield.rotation.y += dt * 2.2
	elif aura_shield != null:
		aura_shield.visible = false
	if overclock_t > 0.0:
		if aura_oc == null:
			aura_oc = Node3D.new()
			aura_oc.position = Vector3(0, 0.45, -0.2)
			smooth.add_child(aura_oc)
			for k in 2:
				RaceItems.ring(aura_oc, 0.75 + 0.2 * k, 0.03, RaceItems.mat("oc_bolt", Color(0.3, 0.85, 1.0), 0.3, 0.0, 1.6), Vector3(0, 0.25 * k, 0))
		aura_oc.visible = true
		aura_oc.rotation.y -= dt * 6.0
		aura_oc.scale = Vector3.ONE * (1.0 + 0.08 * sin(Time.get_ticks_msec() * 0.02))
	elif aura_oc != null:
		aura_oc.visible = false
	if boosting():
		if flame == null:
			flame = Node3D.new()
			flame.position = Vector3(0, 0.42, -1.0)
			pivot.add_child(flame)
			RaceItems.cyl(flame, 0.2, 0.0, 0.8, RaceItems.mat("tb_fire", Color(1.0, 0.55, 0.1), 0.3, 0.0, 2.6, 0.9), Vector3(0, 0, -0.35), Vector3(PI / 2, 0, 0))
			RaceItems.cyl(flame, 0.1, 0.0, 0.5, RaceItems.mat("tb_fire2", Color(1.0, 0.95, 0.6), 0.3, 0.0, 3.2), Vector3(0, 0, -0.22), Vector3(PI / 2, 0, 0))
		flame.visible = true
		var big := 1.5 if item_boost_t > 0.0 else 1.0
		flame.scale = Vector3(big, big, big * (0.8 + 0.4 * randf()))
	elif flame != null:
		flame.visible = false

func _vis_xf() -> Transform3D:
	return Transform3D(Basis(Vector3.UP, heading), global_position)

func _after_step() -> void:
	prev_xf = cur_xf
	cur_xf = _vis_xf()

## кукла (клиент): положение и состояние пришли с хоста
func set_snapshot_xf(pos: Vector3, h: float) -> void:
	prev_xf = cur_xf
	global_position = pos
	heading = h
	cur_xf = _vis_xf()

func play_jump_pose(kind: String) -> void:
	jump_style = kind
	jump_visual_time = 0.0
	jump_visual_side = clampf(steer_vis,-1.0,1.0)

func _process(dt: float) -> void:
	if vis == null:
		return
	var f := Engine.get_physics_interpolation_fraction() if not puppet else 1.0
	var a := prev_xf
	var b := cur_xf
	var xf := Transform3D(a.basis.slerp(b.basis, f), a.origin.lerp(b.origin, f))
	if puppet:
		xf = cur_xf                               # кукла: race.gd уже сгладил по снимкам
	if vis_off.length() > 0.001:
		vis_off = vis_off * exp(-10.0 * dt)
		xf.origin += vis_off
	smooth.global_transform = xf
	# Наклон в поворот и подъём носа в воздухе.
	var turn_k := clampf(absf(speed) / 14.0, 0.0, 1.0)
	var want_lean := -steer_vis * 0.22 * turn_k
	if drifting:
		want_lean = -drift_dir * 0.32
	lean = lerpf(lean, want_lean, 1.0 - exp(-8.0 * dt))
	var air := air_t > 0.08
	pivot.position.y = 0.0
	pivot_pitch = lerpf(pivot_pitch, -0.16 if air else (0.05 if boosting() else 0.0), 1.0 - exp(-8.0 * dt))
	pivot.rotation = Vector3(pivot_pitch, 0.0, lean)
	var showing_trick := trick_visual_t > 0.0
	_trick_visual(dt, showing_trick)
	jump_visual_time += dt
	# Add a short pose envelope after the physics and camera transforms.
	var envelope := sin(PI*clampf(jump_visual_time/0.55,0.0,1.0))
	if not showing_trick and jump_style=="land":
		pivot.position.y = -0.07*sin(PI*clampf(jump_visual_time/0.24,0.0,1.0))
	elif not showing_trick and jump_visual_time<0.55:
		var style_pitch := 0.0
		var style_roll := 0.0
		match jump_style:
			"jump":
				style_pitch = -0.11
				style_roll = -jump_visual_side*0.15
			"jump_lift":
				style_pitch = -0.24
				style_roll = -jump_visual_side*0.23
			"double_jump":
				style_pitch = 0.28
				style_roll = -jump_visual_side*0.36
			"ramp":
				style_pitch = -0.23*cos(jump_visual_time*4.3)
				style_roll = -jump_visual_side*0.28
		# Compose the rotation locally, so the existing pose smoothing never feeds
		# this additive pose back into the next frame.
		pivot.basis *= Basis.from_euler(Vector3(style_pitch*envelope,0,style_roll*envelope))
	vis.power = 0.35 + 0.65 * clampf(absf(speed) / 20.0, 0.0, 1.0)
	_item_vis(dt)
	var clip := "RideSit"
	if air:
		clip = "RideJump"
	elif speed < -0.5:
		clip = "RideReverse"
	elif drifting:
		clip = "RideDrift"
	elif boosting():
		clip = "RideBoost"
	elif brake_vis:
		clip = "RideBrake"
	if showing_trick:
		var air_clip := vis.trick_clip(trick_visual_mode)
		if vis.rig.cur != air_clip:
			vis.rig.play_for(air_clip, float(RaceData.AIR.duration[trick_visual_mode]), 0.045)
	elif clip == "RideJump":
		if vis.rig.cur != "RideJump":
			vis.rig.play_for("RideJump", 0.75, 0.06)
	else:
		vis.rig.play(clip, 0.15)
	# мотор: громче и выше на скорости и в ускорении
	if engine != null and race != null and race.sound_on:
		if not engine.playing:
			engine.play()
		var k := clampf(absf(speed) / 22.0, 0.0, 1.2)
		engine.pitch_scale = lerpf(engine.pitch_scale, 0.75 + 0.75 * k + (0.2 if boosting() else 0.0), 0.15)
		engine.volume_db = lerpf(engine.volume_db, (-16.0 if kind == "local" else -22.0) + 8.0 * k, 0.1)
	elif engine != null and engine.playing:
		engine.stop()

## Профиль вращения трюка: x — доля оборота 0..1, y — угловая скорость (оборотов на всю длительность).
## Скорость нарастает за долю a, держится, к концу спадает за долю b до остатка e (остаток гасит «довращение»).
static func spin_profile(u: float, prof: Array) -> Vector2:
	var a := float(prof[0])
	var b := float(prof[1])
	var e := float(prof[2])
	var vmax := 1.0 / (1.0 - a * 0.5 - b * (1.0 - e) * 0.5)
	u = clampf(u, 0.0, 1.0)
	if u < a:
		return Vector2(vmax * u * u / (2.0 * a), vmax * u / a)
	var x := vmax * a * 0.5
	if u < 1.0 - b:
		return Vector2(x + vmax * (u - a), vmax)
	x += vmax * (1.0 - a - b)
	var w := u - (1.0 - b)
	return Vector2(minf(1.0, x + vmax * (w - (1.0 - e) * w * w / (2.0 * b))), vmax * (1.0 - (1.0 - e) * w / b))

## ось вращения вида трюка (оси корпуса: 1 — вокруг вертикали, 2/3 — бочки, 4/5 — сальто)
static func spin_axis(mode: int) -> Vector3:
	match mode:
		1: return Vector3.UP
		2: return Vector3(0, 0, -1)
		3: return Vector3(0, 0, 1)
		4: return Vector3(1, 0, 0)
		5: return Vector3(-1, 0, 0)
	return Vector3.ZERO

## Вид трюка (коллизия не вращается — только pivot и гонщик): угол по профилю раскрутки, инерция тела
## (vis.lag/tuck), камера (trick_cam), «довращение» после докрученного и рывок доворота после недокрученного.
func _trick_visual(dt: float, showing: bool) -> void:
	var A := RaceData.AIR
	var lag_want := Vector3.ZERO
	var tuck_want := 0.0
	var cam := Vector3.ZERO
	var rot := Vector3.ZERO           # поворот корпуса (оси pivot)
	var mode := trick_visual_mode
	if showing and mode > 0:
		var dur := maxf(0.05, trick_visual_dur)
		var u := 1.0 - trick_visual_t / dur
		var prof: Array = A.spin_prof[mode]
		var sp := spin_profile(u, prof)
		trick_ang = sp.x * TAU
		trick_ang_v = sp.y * TAU / dur
		var ax := spin_axis(mode)
		rot = ax * trick_ang
		if mode == 1:
			rot += Vector3(-0.19 * sin(PI * sp.x), 0.0, 0.44 * sin(PI * sp.x))
		# раскрутка — тело отстаёт; ровное вращение — чуть отстаёт; торможение — уходит вперёд по вращению
		var a := float(prof[0])
		var b := float(prof[1])
		var phase := -1.0 if u < a else (-0.35 if u < 1.0 - b else 0.8)
		lag_want = ax * phase * float(A.spin_lag[mode])
		tuck_want = float(A.spin_tuck[mode]) * sin(PI * clampf(u, 0.0, 1.0))
		var env := sin(PI * clampf(u, 0.0, 1.0))
		var C: Array = A.cam_trick
		cam = Vector3(-ax.x * float(C[0]) * env, float(C[2]) * env, ax.z * float(C[1]) * env)
		trick_visual_t = maxf(0.0, trick_visual_t - dt)
		if trick_visual_t <= 0.0:
			trick_settle_t = 0.0             # докрутил: остаток вращения гасит пружина
			trick_settle_mode = mode
	elif trick_settle_t >= 0.0:
		# «довращение»: x(t) = v/ωd · e^(−ζωt) · sin(ωd t) — корпус чуть проскакивает и возвращается
		var S: Array = A.spin_settle
		var w := float(S[0])
		var z := float(S[1])
		var wd := w * sqrt(1.0 - z * z)
		var v0 := trick_ang_v
		v0 = minf(v0, 9.0)
		var x := v0 / wd * exp(-z * w * trick_settle_t) * sin(wd * trick_settle_t)
		var ax := spin_axis(trick_settle_mode)
		rot = ax * x
		lag_want = ax * 0.6 * float(A.spin_lag[trick_settle_mode]) * exp(-6.0 * trick_settle_t)
		trick_settle_t += dt
		if trick_settle_t > 0.6:
			trick_settle_t = -1.0
	elif trick_snap_t >= 0.0:
		# недокрутил: корпус рывком доворачивается к ровному положению (тело по инерции кидает дальше)
		var ft := float(A.spin_fail_t)
		var k := clampf(trick_snap_t / ft, 0.0, 1.0)
		var ang := trick_snap_ang * (1.0 - (1.0 - pow(1.0 - k, 3.0)))
		var ax := spin_axis(trick_snap_mode)
		rot = ax * ang
		lag_want = ax * signf(trick_snap_ang) * 0.35 * (1.0 - k)
		trick_snap_t += dt
		if trick_snap_t > ft:
			trick_snap_t = -1.0
	if rot.length_squared() > 0.0:
		pivot.basis *= Basis.from_euler(rot)
		var center_of_model := vis.trick_center()
		pivot.position = center_of_model - pivot.basis * center_of_model
	# отдача посадки (land_kick ставит race_rider.settle_air_landing): кивок камеры и приседание тела
	if land_kick > 0.0:
		var L: Array = A.cam_land
		var lk := land_kick
		cam.x -= float(L[0]) * lk * sin(PI * clampf(1.0 - lk, 0.0, 1.0) + PI * 0.5)
		land_kick = maxf(0.0, land_kick - dt / maxf(0.05, float(L[1])))
	vis.recoil = land_kick
	vis.lag = vis.lag.lerp(lag_want, 1.0 - exp(-16.0 * dt))
	vis.tuck = lerpf(vis.tuck, tuck_want, 1.0 - exp(-12.0 * dt))
	trick_cam = trick_cam.lerp(cam, 1.0 - exp(-10.0 * dt))
