## Характеры ботов VACUUM RACING (ADVANCED BOT PERSONALITIES V1). Профиль — не «скорость побольше», а свои
## приоритеты: что бот замечает, что выбирает в одной и той же ситуации и насколько рискует. Ядро — race_ai.gd:
## оно читает поля профиля одинаково для всех, поэтому новый характер — новая запись в PROFILES (и в ORDER,
## если он должен выпадать в обычной гонке), без правок ядра. Пропущенные поля берутся из BASE.
##
## Профиль не привязан к персонажу: характер достаётся боту при старте гонки по её зерну (assign) — одна и та же
## гонка с тем же зерном раздаёт те же характеры. Будущая система персонажей может задать характер явно —
## поле "bot_profile" у участника в cfg.riders (race.gd: _spawn_riders).
##
## Честность: профиль меняет только решения. Физика, предел скорости, турбо, предметы и правила стиля у бота
## те же, что у игрока (RaceRider.simulate и race.use_item одни на всех).
class_name RaceBotProfiles
extends RefCounted

## порядок раздачи: пять ботов — пять разных характеров
const ORDER := ["aggressor", "drifter", "styler", "tactician", "maniac"]

## Поля профиля:
##  tag        — название для диагностики
##  aggr       0..1  агрессивность: прижимает соседа, атакующие предметы — сразу, как только есть цель
##  risk       0..1  риск: тормозит позже (corner), прыгает через препятствия, обгоняет в узком месте, меньше
##                   запас по времени на трюк
##  react      с     время реакции: как часто пересматривает решение и как поздно замечает новое событие
##  precision  0..1  точность: дрожь руля, оценка оставшегося полёта, момент прыжка
##  corner     ±     поправка к скорости в повороте (доля от безопасной): + — позднее торможение
##  line       −1..1 любимая линия входа в поворот: + — заходит широко снаружи, − — режет внутрь
##  wander     0..1  как сильно гуляет по дороге без причины (непредсказуемость)
##  drift      0..1  тяга к заносу; drift_lvl — до какого уровня заряда держит; drift_early — за сколько м до
##                   поворота начинает готовиться (отходит наружу)
##  air        0..1  тяга к прыжкам и трюкам (трамплины, кольца, струи, крыша V-Class, прыжок через препятствие)
##  hop        0..1  прыжки на прямой ради трюка (плоские трюки дают немного стиля)
##  vclass     0..1  желание запрыгнуть на крышу V-Class (0 — только обгоняет)
##  jet        0..1  желание въехать в струю прорыва трубы (0 — объезжает)
##  items      0..1  как быстро пускает предмет в ход
##  hold       с     сколько готов держать предмет без повода (потом — как получится)
##  item_w     вес предмета: какие любит пускать в ход (по id из RaceData.ITEMS)
##  turbo      стратегия турбо: attack — для обгона и атаки; exit — на выходе из заноса; air — к трамплину и
##             струе; save — копит и тратит на длинной прямой, для защиты и на последнем круге; random — когда
##             вздумается
##  short      0..1  тяга к срезке (с evaluate — сравнивает выгоду пути и проверяет, не закроют ли её)
##  evaluate   bool  считает выгоду срезки и обгона, а не бросает монетку
##  gap        м     с какой дистанции начинает обгон (чем меньше — тем ближе подъезжает)
##  pass_gap   м     с каким запасом поперёк обходит соперника
##  pass_room  м     сколько свободной дороги сбоку ему нужно, чтобы начать обгон
##  err        0..1  вероятность естественной ошибки на решение (поздний поворот, ранний турбо, неточный занос,
##                   неверно оценённый прыжок)
##  recover    0..1  восстановление: как быстро снова едет уверенно после удара, разворота или стены
##  noise      0..1  шум оценок решений (непредсказуемость выбора)
##  w          веса намерений (utility): чем больше вес, тем чаще бот выбирает это действие в равной ситуации
## V2:
##  corner_early м  за сколько до поворота выходит на свою линию входа (снаружи или внутрь)
##  ov_commit  0..1  как твёрдо держит начатый обгон (перебивает только опасность; чем больше — тем ближе)
##  ov_turbo   0..1  тратит турбо, когда на обгоне не хватает догона
##  ring       0..1  тяга к кольцу над трамплином (тактик — только «дёшево»: почти на линии, см. evaluate)
##  learn      раз   после скольких ошибок в одном месте едет там осторожнее (маньяк учится дольше)
const BASE := {
	"tag": "БОТ", "aggr": 0.2, "risk": 0.4, "react": 0.22, "precision": 0.85, "corner": 0.0, "line": 0.2,
	"wander": 0.2, "drift": 0.5, "drift_lvl": 1, "drift_early": 8.0, "air": 0.3, "hop": 0.0, "vclass": 0.0,
	"jet": 0.0, "items": 0.7, "hold": 9.0,
	"item_w": {"turbo_balloon": 1.0, "dust_bomb": 1.0, "super_suck": 1.0, "soap": 1.0, "filter": 1.0,
		"air_blast": 1.0, "missile": 1.0, "overclock": 1.0},
	"turbo": "attack", "short": 0.3, "evaluate": false, "gap": 11.0, "pass_gap": 2.6, "pass_room": 2.6,
	"err": 0.06, "recover": 0.8, "noise": 0.08,
	"w": {"overtake": 1.0, "attack": 0.5, "avoid": 1.0, "drift": 1.0, "jump": 0.5, "item": 1.0, "turbo": 1.0},
	"corner_early": 12.0, "ov_commit": 0.7, "ov_turbo": 0.5, "ring": 0.3, "learn": 2,
}

const PROFILES := {
	# АГРЕССОР: активно обгоняет, толкается в удобный момент, атакующие предметы — сразу, турбо — для атаки,
	# тормозит позже и режет поворот внутрь. Игрока не таранит постоянно (своя пауза — race_ai.ATTACK_CD_LOCAL).
	"aggressor": {
		"tag": "АГРЕССОР", "aggr": 0.9, "risk": 0.7, "react": 0.2, "precision": 0.85, "corner": 0.02,
		"line": -0.45, "corner_early": 16.0, "ov_commit": 0.9, "ov_turbo": 0.9, "ring": 0.15, "learn": 2, "wander": 0.12, "drift": 0.35, "drift_lvl": 1, "drift_early": 4.0, "air": 0.2,
		"items": 0.95, "hold": 6.0,
		"item_w": {"turbo_balloon": 1.0, "dust_bomb": 0.7, "super_suck": 1.4, "soap": 0.7, "filter": 0.4,
			"air_blast": 1.5, "missile": 1.4, "overclock": 1.0},
		"turbo": "attack", "short": 0.35, "gap": 15.0, "pass_gap": 2.0, "pass_room": 2.0,
		"err": 0.07, "recover": 0.9, "noise": 0.08,
		"w": {"overtake": 1.6, "attack": 1.4, "avoid": 0.8, "drift": 0.6, "jump": 0.35, "item": 1.0, "turbo": 1.1},
	},
	# ДРИФТЕР: готовит занос заранее, заходит широко, держит длинный управляемый занос, перекладывает его между
	# соседними поворотами, выходит с ускорением заноса; рискованные прыжки не любит.
	"drifter": {
		"tag": "ДРИФТЕР", "aggr": 0.15, "risk": 0.35, "react": 0.2, "precision": 0.9, "corner": 0.02,
		"line": 0.75, "wander": 0.08, "drift": 1.0, "drift_lvl": 3, "drift_early": 26.0, "air": 0.12,
		"ov_commit": 0.7, "ov_turbo": 0.45, "ring": 0.1, "learn": 2,
		"items": 0.6, "hold": 10.0,
		"item_w": {"turbo_balloon": 1.3, "dust_bomb": 0.8, "super_suck": 0.8, "soap": 0.8, "filter": 1.0,
			"air_blast": 0.8, "missile": 0.9, "overclock": 1.3},
		"turbo": "exit", "short": 0.25, "gap": 10.5, "pass_gap": 2.6, "pass_room": 2.8,
		"err": 0.05, "recover": 0.8, "noise": 0.06,
		"w": {"overtake": 0.9, "attack": 0.1, "avoid": 1.0, "drift": 1.7, "jump": 0.25, "item": 0.9, "turbo": 0.9},
	},
	# СТИЛЯГА: трамплины, кольца, струи, крыша V-Class; бочки, сальто и простые вращения вперемешку, двойной
	# прыжок, чтобы докрутить; трюк — только когда хватает полёта (но иногда ошибается).
	"styler": {
		"tag": "СТИЛЯГА", "aggr": 0.1, "risk": 0.55, "react": 0.22, "precision": 0.82, "corner": 0.0,
		"line": 0.25, "wander": 0.25, "drift": 0.6, "drift_lvl": 2, "drift_early": 12.0, "air": 1.0, "hop": 0.8,
		"vclass": 0.9, "jet": 1.0, "items": 0.7, "hold": 9.0, "ov_commit": 0.65, "ov_turbo": 0.4, "ring": 1.0, "learn": 2,
		"item_w": {"turbo_balloon": 1.4, "dust_bomb": 0.7, "super_suck": 0.7, "soap": 0.8, "filter": 1.0,
			"air_blast": 0.7, "missile": 0.9, "overclock": 1.4},
		"turbo": "air", "short": 0.3, "gap": 10.5, "pass_gap": 2.6, "pass_room": 2.6,
		"err": 0.08, "recover": 0.85, "noise": 0.1,
		"w": {"overtake": 0.9, "attack": 0.15, "avoid": 0.9, "drift": 0.9, "jump": 1.7, "item": 0.9, "turbo": 0.8},
	},
	# ТАКТИК: сравнивает пути и срезки, копит турбо и предметы до удачного момента, рано замечает опасность,
	# обгоняет только там, где безопасно, следит за местами соперников. Будущих событий не знает.
	"tactician": {
		"tag": "ТАКТИК", "aggr": 0.05, "risk": 0.2, "react": 0.17, "precision": 0.95, "corner": -0.02,
		"line": 0.15, "wander": 0.05, "drift": 0.55, "drift_lvl": 2, "drift_early": 10.0, "air": 0.25,
		"jet": 0.35, "items": 0.75, "hold": 22.0, "ov_commit": 0.75, "ov_turbo": 0.7, "ring": 0.4, "learn": 2,
		"item_w": {"turbo_balloon": 1.0, "dust_bomb": 1.1, "super_suck": 1.0, "soap": 1.1, "filter": 1.2,
			"air_blast": 1.0, "missile": 1.1, "overclock": 1.0},
		"turbo": "save", "short": 0.7, "evaluate": true, "gap": 12.0, "pass_gap": 3.0, "pass_room": 3.4,
		"err": 0.03, "recover": 0.95, "noise": 0.04,
		"w": {"overtake": 1.0, "attack": 0.05, "avoid": 1.5, "drift": 0.8, "jump": 0.4, "item": 1.1, "turbo": 1.0},
	},
	# МАНЬЯК: часто меняет линию, рискованно обгоняет, много прыгает (и через препятствия), предметы — неожиданно,
	# рискованные трюки; ошибается чаще всех, но не бессмысленно: решения те же, только с риском и шумом.
	"maniac": {
		"tag": "МАНЬЯК", "aggr": 0.6, "risk": 0.95, "react": 0.3, "precision": 0.65, "corner": 0.06,
		"line": 0.0, "wander": 0.75, "drift": 0.6, "drift_lvl": 1, "drift_early": 6.0, "air": 0.8, "hop": 0.5,
		"vclass": 0.6, "jet": 0.7, "items": 1.0, "hold": 5.0, "ov_commit": 0.6, "ov_turbo": 0.6, "ring": 0.8, "learn": 3,
		"item_w": {"turbo_balloon": 1.0, "dust_bomb": 1.0, "super_suck": 1.0, "soap": 1.0, "filter": 0.6,
			"air_blast": 1.0, "missile": 1.0, "overclock": 1.0},
		"turbo": "random", "short": 0.55, "gap": 12.0, "pass_gap": 1.8, "pass_room": 1.7,
		"err": 0.16, "recover": 0.6, "noise": 0.35,
		"w": {"overtake": 1.3, "attack": 0.8, "avoid": 0.6, "drift": 0.8, "jump": 1.3, "item": 1.0, "turbo": 1.0},
	},
}

## профиль целиком: BASE + поля характера (вложенные словари тоже дополняются)
static func make(id: String) -> Dictionary:
	var p: Dictionary = BASE.duplicate(true)
	var own: Dictionary = PROFILES.get(id, {})
	for k in own:
		if own[k] is Dictionary and p.get(k) is Dictionary:
			var d: Dictionary = (p[k] as Dictionary).duplicate()
			d.merge(own[k], true)
			p[k] = d
		else:
			p[k] = own[k]
	p["id"] = id if PROFILES.has(id) else "base"
	return p

## Раздача характеров n ботам по зерну гонки: перемешанный ORDER (пять ботов — пять разных), дальше по кругу
## новыми перемешанными наборами. Одно зерно — одна раздача.
static func assign(n: int, seed_v: int) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var out: Array = []
	while out.size() < n:
		var deck: Array = ORDER.duplicate()
		for i in range(deck.size() - 1, 0, -1):
			var j := rng.randi_range(0, i)
			var t = deck[i]
			deck[i] = deck[j]
			deck[j] = t
		out.append_array(deck)
	return out.slice(0, n)
