## STYLE RANK одного гонщика (как индикатор стиля DMC5): очки стиля копятся за стильные действия, ранг — по
## порогам RaceStyleData.RANKS, после паузы шкала тает (быстрее на высоких рангах), во время трюка стоит.
## Повтор одного и того же действия даёт всё меньше (свежесть), разные действия подряд — больше (разнообразие
## комбо). Это единственный счётчик наград: комбо гонщика (race_rider.course_action) кормит его, награды за
## длинное комбо и бафы рангов считаются отсюда. Решает хост (власть гонки): клиенты получают подтверждённое
## состояние событием «style» (apply_confirmed) и только показывают его — HUD, музыка.
class_name RaceStyle
extends RefCounted

signal rank_changed(rank: int, prev: int)

var pts := 0.0
var rank := -1                   # −1 — ранга нет (ниже D)
var hold_t := 0.0                # сколько прошло после последнего стильного действия
var fresh := {}                  # действие → свежесть 0..1 (повторы)
var last_action := ""            # для HUD: последнее стильное действие
var last_gain := 0.0
var last_serial := 0             # растёт с каждым начислением (HUD видит новое)
var lost_kind := ""              # чем сбило в последний раз (HUD: анимация разрушения)
var lost_serial := 0
var chances := RaceStyleData.CHANCES
var spent_chance := -1         # последняя погасшая насечка, включая последнюю перед понижением
var _incident := false
var _recovery := 0.0
var _fall_pending := false
var peak := -1                   # лучший ранг за гонку
var combo_pts := 0.0             # очков за текущее комбо (награда за длинное комбо)
var gains := 0                   # для проверок
var history: Array = []          # [действие, очки, ранг] — для проверок, последние 64

func reset() -> void:
	var prev := rank
	pts = 0.0
	rank = -1
	hold_t = 0.0
	fresh.clear()
	last_action = ""
	last_gain = 0.0
	lost_kind = ""
	spent_chance = -1
	chances = RaceStyleData.CHANCES
	_incident = false
	_recovery = 0.0
	_fall_pending = false
	combo_pts = 0.0
	peak = -1
	history.clear()
	if prev != rank:
		rank_changed.emit(rank, prev)

## стильное действие: очки = база × свежесть × разнообразие комбо; возвращает начисленное
func add(action: String, base: float, combo_n: int, counts_for_turbo := true) -> float:
	if base <= 0.0:
		return 0.0
	var D := RaceStyleData
	var k := float(fresh.get(action, 1.0))
	var variety := minf(D.VARIETY_CAP, 1.0 + D.VARIETY * float(maxi(0, combo_n - 1)))
	var gain := base * k * variety
	fresh[action] = maxf(D.FRESH_MIN, k * D.REPEAT_K)
	pts = minf(D.MAX_PTS, pts + gain)
	if counts_for_turbo:
		combo_pts += gain
	hold_t = 0.0
	last_action = action
	last_gain = gain
	last_serial += 1
	gains += 1
	history.append([action, gain, rank])
	if history.size() > 64:
		history = history.slice(-48)
	_update_rank()
	return gain

## шаг времени; frozen — идёт трюк или стильный полёт: шкала не тает (свежесть возвращается всегда)
func tick(dt: float, frozen: bool) -> void:
	var D := RaceStyleData
	for a in fresh.keys():
		fresh[a] = minf(1.0, float(fresh[a]) + D.FRESH_RECOVER * dt)
		if float(fresh[a]) >= 1.0:
			fresh.erase(a)
	if frozen or pts <= 0.0:
		return
	hold_t += dt
	if hold_t < D.GRACE:
		return
	var rate: float = D.NO_RANK_DECAY if rank < 0 else float(D.rank_info(rank)["decay"])
	pts = maxf(0.0, pts - rate * dt)
	_update_rank()

## Сцепленные последствия (контакт, посадка, падение, восстановление) составляют одно происшествие.
func recover(dt: float, settled: bool) -> void:
	if not settled:
		_recovery = 0.0
		return
	if _incident or _fall_pending:
		_recovery += dt
		if _recovery >= RaceStyleData.RECOVERY_TIME:
			_incident = false
			_fall_pending = false

func lose(kind: String, k := 1.0) -> bool:
	var D := RaceStyleData
	if kind in D.SERIOUS_FAULTS:
		var linked_fall := _fall_pending and kind == "respawn"
		if kind == "fall":
			_fall_pending = true
		elif kind == "respawn":
			_fall_pending = false
		_recovery = 0.0
		if linked_fall or _incident:
			return false
		_incident = true
		if rank < 0:
			return false
		chances -= 1
		spent_chance = chances
		if chances == 0:
			chances = D.CHANCES
			pts = 0.0 if rank == 0 else lerpf(float(D.RANKS[rank - 1]["at"]), float(D.RANKS[rank]["at"]), D.DOWNGRADE_PROGRESS)
	else:
		if pts <= 0.0 or (kind == "light_hit" and _incident):
			return false
		spent_chance = -1
		pts = maxf(0.0, pts - maxf(D.LIGHT_HIT_MIN, pts * k))
	combo_pts = 0.0
	lost_kind = kind
	lost_serial += 1
	history.append(["lose:" + kind, -k, rank])
	_update_rank()
	return true

## Клиент принимает очки и шансы от хоста. Обновления таяния не перезапускают анимации.
func apply_confirmed(new_pts: float, action: String, lost: String, remaining: int) -> void:
	var before := pts
	if lost in RaceStyleData.SERIOUS_FAULTS:
		spent_chance = 0 if remaining == RaceStyleData.CHANCES else remaining
	elif not lost.is_empty():
		spent_chance = -1
	chances = remaining
	pts = clampf(new_pts, 0.0, RaceStyleData.MAX_PTS)
	if lost != "":
		lost_kind = lost
		lost_serial += 1
		combo_pts = 0.0
	elif action != "":
		last_gain = maxf(0.0, pts - before)
		last_action = action
		last_serial += 1
		combo_pts += last_gain
	_update_rank()

func accel_mul() -> float:
	return 1.0 + RaceStyleData.accel_bonus(rank)

func turbo_mul() -> float:
	return 1.0 + RaceStyleData.turbo_bonus(rank)

func _update_rank() -> void:
	var r := RaceStyleData.rank_of(pts)
	if r == rank:
		return
	var prev := rank
	rank = r
	peak = maxi(peak, r)
	rank_changed.emit(r, prev)
