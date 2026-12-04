## Шлагбаум на срезке (RaceData.EVENTS["barrier"], постоянное событие трассы: "fixture").
## Стоит на альтернативном проезде (срезке трассы) в cfg.at метрах от развилки; главная дорога не перекрывается
## никогда. Цикл: open (открыт) → warn (мигает красным, «ЗАКРЫВАЕТСЯ») → closing (опускается плавно) →
## closed → opening → open. Длительности — из зерна власти. Фазы меняет только власть гонки и шлёт клиентам
## «track_phase»; клиенты только показывают. Закрываться не начинает, пока на срезке перед шлагбаумом кто-то
## едет к нему (уже выбрал срезку) или кто-то стоит под стрелой; опускание замирает, если под стрелу заехали.
## Столкновение — настоящее тело на слое стен (работает общий отскок гонщика), включено только когда стрела
## опущена (угол меньше collide_deg) — то есть совпадает с её положением. Боты спрашивают short_ok(), «НЕ ТУДА»
## у развернувшихся перед закрытым шлагбаумом не показывается (excuse_wrong_way).
extends RaceEvent

const RED := Color(1.0, 0.12, 0.08)
const GREEN := Color(0.2, 1.0, 0.35)

var phase := "open"
var phase_t := 0.0
var phase_len := 8.0
var angle := 90.0                # 90 — поднят, 0 — опущен
var cycle := 0
var warned_cycle := -1
var ss := 0.0
var pos := Vector3.ZERO
var tdir := Vector3.FORWARD
var rgt := Vector3.RIGHT
var width := 6.0
var pivot: Node3D
var body: StaticBody3D
var shape: CollisionShape3D
var lamp: MeshInstance3D
var lamp_m: StandardMaterial3D
var holds := 0                   # сколько раз ждал, пока проедут (для проверки)
var phases_seen: Array = []

func _build() -> void:
	var tr: RaceTrack = race.track
	ss = clampf(float(cfg["at"]), 4.0, tr.SL * 0.5)
	var i := tr.short_point(ss)
	pos = tr.SP[i]
	tdir = tr.ST[i].normalized()
	rgt = tdir.cross(Vector3.UP).normalized()
	width = tr.short_w + float(cfg["extra_w"])
	s = tr.short_from
	global_position = pos
	# столб справа, стрела влево; полосы красно-белые
	var post := MeshInstance3D.new()
	var pm := BoxMesh.new()
	pm.size = Vector3(0.35, 1.25, 0.35)
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.3, 0.32, 0.34)
	pm.material = gm
	post.mesh = pm
	add_child(post)
	post.global_position = pos + rgt * (width * 0.5 + 0.35) + Vector3.UP * 0.62
	pivot = Node3D.new()
	add_child(pivot)
	pivot.global_transform = Transform3D(Basis(rgt, Vector3.UP, rgt.cross(Vector3.UP)).orthonormalized(), pos + rgt * (width * 0.5 + 0.35) + Vector3.UP * 1.1)
	var seg := 8
	var arm_len := width + 0.6
	for k in seg:
		var m := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(arm_len / seg, 0.14, 0.12)
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.85, 0.1, 0.08) if k % 2 == 0 else Color(0.95, 0.95, 0.95)
		mat.emission_enabled = true
		mat.emission = mat.albedo_color
		mat.emission_energy_multiplier = 0.25
		bm.material = mat
		m.mesh = bm
		m.position = Vector3(-(float(k) + 0.5) * arm_len / seg, 0, 0)
		pivot.add_child(m)
	lamp = MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.2
	sm.height = 0.4
	lamp_m = RaceEvent.glow_mat(GREEN, 3.0)
	sm.material = lamp_m
	lamp.mesh = sm
	add_child(lamp)
	lamp.global_position = pos + rgt * (width * 0.5 + 0.35) + Vector3.UP * 1.45
	# тело: стенка под стрелой, на слое стен; включается только у опущенной стрелы
	body = StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	shape = CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(width, 2.4, 0.4)
	shape.shape = bs
	shape.disabled = true
	body.add_child(shape)
	add_child(body)
	body.global_transform = Transform3D(Basis(rgt, Vector3.UP, rgt.cross(Vector3.UP)).orthonormalized(), pos + Vector3.UP * 1.2)
	_set_angle(90.0)
	phase_len = rng.randf_range(float(cfg["open_t"][0]), float(cfg["open_t"][1]))

## постоянное: стадий у него нет, только свой цикл
func advance(dt: float) -> void:
	age += dt
	stage = "active"
	_tick(dt)

func set_phase(p: String, from_net := false) -> void:
	if p == phase:
		return
	phase = p
	phase_t = 0.0
	phases_seen.append(p)
	if p == "warn":
		cycle += 1
	match p:
		"open":
			phase_len = rng.randf_range(float(cfg["open_t"][0]), float(cfg["open_t"][1]))
		"warn":
			phase_len = float(cfg["warn_t"])
		"closed":
			phase_len = rng.randf_range(float(cfg["closed_t"][0]), float(cfg["closed_t"][1]))
	if race.track_events != null:
		race.track_events.on_stage(self, p)
		if race.authority and not from_net:
			race.track_events.send_phase(self, p)

func _set_angle(a: float) -> void:
	angle = clampf(a, 0.0, 90.0)
	pivot.rotation.z = -deg_to_rad(angle)
	var down := angle < float(cfg["collide_deg"])
	if shape.disabled == down:
		shape.set_deferred("disabled", not down)

func is_blocking() -> bool:
	return angle < float(cfg["collide_deg"])

## есть ли кто под стрелой (или вот-вот там будет)
func _under() -> bool:
	for r in race.riders:
		if r.disconnected:
			continue
		var d: Vector3 = r.global_position - pos
		if absf(d.dot(tdir)) < float(cfg["clear_len"]) and absf(d.dot(rgt)) < width * 0.5 + 0.6:
			return true
	return false

## кто уже на срезке и едет к шлагбауму — ему дают проехать
func _committed() -> bool:
	for r in race.riders:
		if r.disconnected or r.finished or not r.on_short:
			continue
		var rs := float(r.proj.get("ss", -1.0))
		if rs >= 0.0 and rs < ss and r.speed > 2.0:
			return true
	return false

func _tick(dt: float) -> void:
	phase_t += dt
	var host: bool = race.authority
	# обрушение главной дороги (race_event_collapse.gd): срезка — единственный путь, шлагбаум открыт
	var forced: bool = race.track_events != null and race.track_events.short_forced()
	if forced and host and phase in ["warn", "closing", "closed"]:
		set_phase("opening")
	match phase:
		"open":
			_set_angle(angle + dt * 90.0 / float(cfg["anim_t"]))
			if host and phase_t >= phase_len and not forced:
				set_phase("warn")
		"warn":
			if host and phase_t >= phase_len:
				if _committed() or _under():
					holds += 1
				else:
					set_phase("closing")
		"closing":
			if not _under():
				_set_angle(angle - dt * 90.0 / float(cfg["anim_t"]))
			if host and angle <= 0.0:
				set_phase("closed")
		"closed":
			_set_angle(0.0)
			if host and phase_t >= phase_len:
				set_phase("opening")
		"opening":
			_set_angle(angle + dt * 90.0 / float(cfg["anim_t"]))
			if host and angle >= 90.0:
				set_phase("open")
	var blink := fmod(age, 0.4) < 0.2
	match phase:
		"open":
			lamp_m.albedo_color = GREEN
			lamp_m.emission = GREEN
			lamp.visible = true
		"warn", "closing":
			lamp_m.albedo_color = RED
			lamp_m.emission = RED
			lamp.visible = blink
		_:
			lamp_m.albedo_color = RED
			lamp_m.emission = RED
			lamp.visible = true
	_warn_local()

## предупреждение игроку: подъезжает к развилке, а срезку закрывают или она закрыта — раз за цикл
func _warn_local() -> void:
	var me = race.local
	if me == null or race.hud == null or me.on_short or warned_cycle == cycle:
		return
	if race.track_events != null and race.track_events.short_forced():
		return
	if not (phase in ["warn", "closing", "closed"]):
		return
	var ahead := fposmod(race.track.short_from - float(me.s), race.track.L)
	if ahead < float(cfg["warn_dist"]) and ahead > 5.0:
		warned_cycle = cycle
		var closed_now := phase == "closed"
		race.hud.happening(String(cfg["title_closed" if closed_now else "title"]), String(cfg["sub"]))
		if race.track_events != null:
			race.track_events.ev_log.append([race.t, kind, uid, "hud_warn"])

## можно ли боту свернуть на срезку: открыт и не закроется, пока он доедет до шлагбаума
func short_ok(r) -> bool:
	var dist := fposmod(race.track.short_from - float(r.s), race.track.L) + ss
	var eta := dist / maxf(10.0, absf(float(r.speed)))
	match phase:
		"open":
			return phase_len - phase_t > eta + float(cfg["bot_margin"])
		"opening":
			return true
	return false

## развернулся перед закрытым шлагбаумом — это не «не туда»
func excuse_wrong_way(r) -> bool:
	if phase == "open" or not r.on_short:
		return false
	return float(r.proj.get("ss", 999.0)) < ss + 4.0
