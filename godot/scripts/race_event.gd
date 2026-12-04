## Одно динамическое событие трассы VACUUM RACING (основа для всех видов; менеджер — race_events.gd).
## Стадии: prep (подготовка) → warn (предупреждение) → active → end (затухание) → done (узел удаляется).
## Длительности стадий — RaceData.EVENTS[вид]. Всё, что видно, строится из места (s), зерна и параметров,
## которые прислала власть гонки, — поэтому у всех участников событие одно и то же. Решающие попадания по
## гонщикам считает только власть (`race.authority`); клиент заранее показывает своё (как пар теплотрассы).
## Новый вид события: наследник с _build / _enter / _tick, строка в RaceData.EVENTS и в RaceEvents.KINDS.
class_name RaceEvent
extends Node3D

const STAGES := ["prep", "warn", "active", "end"]

var race
var kind := ""
var cfg: Dictionary = {}
var uid := 0
var params: Dictionary = {}      # что решила власть сверх зерна (например, число баллонов)
var s := 0.0                     # место на главной дороге
var center := Vector3.ZERO       # точка дороги в этом месте
var tan := Vector3.FORWARD
var right := Vector3.RIGHT
var half := 4.0                  # полуширина дороги
var rng := RandomNumberGenerator.new()
var age := 0.0
var stage := ""
var done := false
var hits := {}                   # кому уже досталось (вид сам решает ключи) — повторов нет
var danger: Array = []           # [[точка, радиус]] — сейчас в race.obstacles (боты объезжают)
var warned := false              # игроку уже показали предупреждение
var dur := {}                    # стадия → длительность, если у этого экземпляра своя (иначе — из cfg)
var met := {}                    # слот → человек проехал событие, пока оно было живым (встреча засчитана)
var met_any := false
var _meet_prev := {}             # слот → прошлое положение относительно события (для «проехал мимо»)

func setup(r, k: String, id: int, s_v: float, seed_v: int, p: Dictionary, age0: float) -> void:
	race = r
	kind = k
	cfg = RaceData.EVENTS[k]
	uid = id
	params = p
	rng.seed = seed_v
	var tr: RaceTrack = r.track
	s = fposmod(s_v, tr.L)
	var i := tr.at_s(s)
	center = tr.P[i]
	tan = tr.T[i].normalized()
	right = tan.cross(Vector3.UP).normalized()
	half = tr.W[i] * 0.5
	_build()
	advance(maxf(0.0, age0))

## длительность стадии этого экземпляра
func len_of(st: String) -> float:
	return float(dur.get(st, cfg.get(st, 0.0)))

## сколько длится всё событие
func total() -> float:
	var sum := 0.0
	for st in STAGES:
		sum += len_of(st)
	return sum

func stage_at(a: float) -> String:
	var acc := 0.0
	for st in STAGES:
		acc += len_of(st)
		if a < acc:
			return st
	return "done"

## сколько уже идёт текущая стадия и её доля 0..1
func stage_t() -> float:
	var acc := 0.0
	for st in STAGES:
		if st == stage:
			return age - acc
		acc += len_of(st)
	return 0.0

func stage_u() -> float:
	return clampf(stage_t() / maxf(0.001, len_of(stage)), 0.0, 1.0)

## с начала стадии active, с
func active_t() -> float:
	return age - len_of("prep") - len_of("warn")

func advance(dt: float) -> void:
	if done:
		return
	age += dt
	var want := stage_at(age)
	while stage != want and stage != "done":
		var i := STAGES.find(stage)
		stage = STAGES[i + 1] if i + 1 < STAGES.size() else "done"
		_enter(stage)
		if race.track_events != null:
			race.track_events.on_stage(self, stage)
	if stage == "done":
		done = true
		set_danger([])
		return
	_tick(dt)
	_meet_tick()

## встреча: человек (офлайн — игрок) проехал точку события, пока оно живое — значит, видел его и мог
## с ним сыграть. По этому менеджер считает, сколько раз событие действительно попалось игрокам.
func _meet_tick() -> void:
	if race == null or race.track == null:
		return
	var live := meet_live()
	var ms := meet_s()
	for r in race.riders:
		if r.kind == "bot" or r.disconnected or r.finished:
			continue
		if race.online == false and r != race.local:
			continue
		if not meet_route(r):
			_meet_prev.erase(r.slot)
			continue
		var rel: float = fposmod(float(r.s) - ms + race.track.L * 0.5, race.track.L) - race.track.L * 0.5
		var prev: float = float(_meet_prev.get(r.slot, rel))
		_meet_prev[r.slot] = rel
		if live and prev < 0.0 and rel >= 0.0 and rel - prev < 40.0 and not met.has(r.slot):
			met[r.slot] = race.t
			met_any = true
			if race.track_events != null:
				race.track_events.on_met(self, r)

## точка дороги: сдвиг по пути и поперёк
func road_at(ds: float, lat: float) -> Vector3:
	var tr: RaceTrack = race.track
	var i := tr.at_s(s + ds)
	return tr.P[i] + tr.T[i].cross(Vector3.UP).normalized() * lat

## точка главной дороги с плавным переходом между точками кривой (у at_s шаг 1 м — для движущихся
## объектов мало): [центр, касательная, полуширина]
func road_lerp(sv: float) -> Array:
	var tr: RaceTrack = race.track
	var ss := fposmod(sv, tr.L)
	var i := tr.at_s(ss)
	var j := (i + 1) % tr.P.size()
	var seg: float = (tr.S[j] if j > 0 else tr.L) - tr.S[i]
	var f := clampf((ss - tr.S[i]) / maxf(0.001, seg), 0.0, 1.0)
	var t := tr.T[i].lerp(tr.T[j], f).normalized()
	return [tr.P[i].lerp(tr.P[j], f), t, lerpf(tr.W[i], tr.W[j], f) * 0.5]

## опасные места для ботов: старые убираются из race.obstacles, новые добавляются
func set_danger(list: Array) -> void:
	if race == null or not is_instance_valid(race):
		return
	for d in danger:
		race.obstacles.erase(d)
	danger = list
	for d in danger:
		race.obstacles.append(d)

func cleanup() -> void:
	set_danger([])
	done = true
	queue_free()

func _exit_tree() -> void:
	set_danger([])

## для HUD: где событие (по нему считается «игрок приближается»)
func warn_s() -> float:
	return s

## где событие для «встречи» (движущееся — своё место сейчас)
func meet_s() -> float:
	return s

## событие сейчас живое: проезжающий его видит и может с ним сыграть
func meet_live() -> bool:
	return stage in ["warn", "active"]

## гонщик проехал по той дороге, где событие (срезка обходит главную дорогу)
func meet_route(r) -> bool:
	return not r.on_short

## какой участок главной дороги событие занимает [от, до] (м по пути) — чтобы события не наслаивались
func span() -> Vector2:
	return Vector2(s - 12.0, s + 12.0)

# ---------- для наследников ----------
func _build() -> void:
	pass

func _enter(_st: String) -> void:
	pass

func _tick(_dt: float) -> void:
	pass

## простой материал без света (вода, разметка): виден и ночью
static func glow_mat(col: Color, emit := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	if col.a < 0.999:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	if emit > 0.0:
		m.emission_enabled = true
		m.emission = Color(col.r, col.g, col.b)
		m.emission_energy_multiplier = emit
	return m
