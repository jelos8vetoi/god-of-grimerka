## Адаптивная музыка по рангу стиля — пока только интерфейс: песен и дорожек нет, поэтому RaceStyleData.MUSIC пуст
## и музыка гонки играет как раньше. Когда у гонщика появится запись в MUSIC (набор cue, слои по ступеням, bpm),
## этот узел сам начнёт управлять слоями: ранг → ступень (MUSIC_TIER) → громкости слоёв, переход плавный
## (MUSIC_FADE, вниз вдвое медленнее), набор не перезапускается (меняются только слои — MusicDirector держит трек).
## Песня без дорожек — фильтр низких частот по ступеням (lowpass_hz в ситуации; режиссёру — когда появится шина).
## Переход «на долю такта» (bpm + quantize) — заготовка: смена ступени ждёт ближайшую долю по часам гонки.
## Ступени: 0 — нет ранга / D–C (приглушённо), 1 — B–A (ударные и бас), 2 — S (основная тема), 3 — SS (доп. слои),
## 4 — SSS (полная версия). «Династия» на финише и экран результатов не трогаются (race.finale / state results).
## Решает только подтверждённый ранг своего гонщика (у клиента — от хоста): музыка у каждого своя, локальная.
class_name RaceStyleMusic
extends RefCounted

signal tier_changed(tier: int, prev: int)      # событие смены ступени (для будущих стингеров и проверок)

var rider_id := ""
var cfg := {}
var style: RaceStyle
var rank := -1
var tier := 0
var want_tier := 0
var wait_t := 0.0                              # до ближайшей доли (bpm + quantize), с
var clock := 0.0
var levels: Array = []                         # громкости слоёв сейчас (0..1)
var cutoff := 20000.0
var changes := 0                               # для проверки: сколько раз сменилась ступень

func setup(rider: String, st: RaceStyle) -> RaceStyleMusic:
	rider_id = rider
	cfg = RaceStyleData.MUSIC.get(rider, {})
	bind(st)
	return self

func bind(st: RaceStyle) -> void:
	if style != null and style.rank_changed.is_connected(_on_rank):
		style.rank_changed.disconnect(_on_rank)
	style = st
	if style != null:
		style.rank_changed.connect(_on_rank)
		_on_rank(style.rank, -1)

## у гонщика есть своя адаптивная тема
func active() -> bool:
	return not cfg.is_empty() and cfg.has("layers")

static func tier_of(r: int) -> int:
	var T: Array = RaceStyleData.MUSIC_TIER
	return int(T[clampi(r + 1, 0, T.size() - 1)])

func _on_rank(r: int, _prev: int) -> void:
	rank = r
	want_tier = tier_of(r)
	if want_tier != tier:
		wait_t = _to_beat()

## сколько ждать до ближайшей доли (quantize — каждая N-я доля); без bpm — сразу
func _to_beat() -> float:
	var bpm := float(cfg.get("bpm", 0.0))
	if bpm <= 0.0:
		return 0.0
	var step := 60.0 / bpm * float(maxi(1, int(cfg.get("quantize", 1))))
	return step - fmod(clock, step)

func tick(dt: float) -> void:
	clock += dt
	if want_tier != tier:
		wait_t -= dt
		if wait_t <= 0.0:
			var prev := tier
			tier = want_tier
			changes += 1
			tier_changed.emit(tier, prev)
	if not active():
		return
	var want: Array = target_layers()
	if levels.size() != want.size():
		levels = want.duplicate()
	var fade := maxf(0.05, RaceStyleData.MUSIC_FADE)
	for i in levels.size():
		var w := float(want[i])
		var up := w > float(levels[i])
		levels[i] = move_toward(float(levels[i]), w, dt / (fade if up else fade * 2.0))
	var lp: Array = cfg.get("lowpass", [])
	if not lp.is_empty():
		var c := float(lp[clampi(tier, 0, lp.size() - 1)])
		cutoff = lerpf(cutoff, c, 1.0 - exp(-dt * 2.0 / fade))

func target_layers() -> Array:
	var L: Array = cfg.get("layers", [])
	return L[clampi(tier, 0, L.size() - 1)] if not L.is_empty() else []

## дополнить ситуацию музыки гонки (audio._race): набор и слои по ступени. Финиш, результаты — без изменений.
func situation(sit: Dictionary, race, director) -> Dictionary:
	if not active() or race.finale or race.state == "results":
		return sit
	var s := sit.duplicate()
	if cfg.has("cue") and director != null:
		s["cue"] = director.resolve_cue(String(cfg["cue"]), String(sit.get("cue", "")))
	if not levels.is_empty():
		s["layers"] = levels.duplicate()
	if cfg.has("lowpass"):
		s["lowpass_hz"] = cutoff
	s["style_tier"] = tier
	return s
