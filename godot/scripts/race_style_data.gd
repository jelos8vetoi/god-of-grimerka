## STYLE RANK гонок на пылесосах — все числа, названия и цвета (логика — race_style.gd, вид — race_style_hud.gd,
## музыка — race_style_music.gd). Названия рангов временные: заменить можно здесь, логику трогать не нужно.
## Шрифт букв — Grenze Gotisch (Omnibus-Type, SIL OFL 1.1, godot/assets/fonts/GrenzeGotisch-OFL.txt, THIRD_PARTY.md).
class_name RaceStyleData

## Ранги снизу вверх. at — с какого числа очков ранг (ниже первого — ранга нет, индикатор спрятан);
## decay — сколько очков в секунду тает после паузы GRACE; accel / turbo — бафы ранга (доли: 0.1 = +10 %):
## accel умножает тягу мотора и ускорителей (не предел скорости), turbo — всё, что пополняет турбо.
## Нижние ранги — холодный металл, S — тёмная латунь, SS и SSS — тёплое золото.
## metal/rim — поверхность и фаска знака, glow — ореол и шкала, fx — акценты старших рангов.
const RANKS := [
	{"id": "D", "name": "DULL", "at": 60.0, "decay": 30.0, "accel": 0.00, "turbo": 0.00,
		"metal": Color("#8c879d"), "rim": Color("#dad3f2"), "glow": Color("#b4a6c8"), "name_col": Color("#b9c3c6"), "fx": 0},
	{"id": "C", "name": "CRAZY", "at": 180.0, "decay": 40.0, "accel": 0.02, "turbo": 0.03,
		"metal": Color("#b1c9df"), "rim": Color("#deefff"), "glow": Color("#3f63ff"), "name_col": Color("#c6d0d6"), "fx": 0},
	{"id": "B", "name": "BADASS", "at": 360.0, "decay": 55.0, "accel": 0.04, "turbo": 0.05,
		"metal": Color("#80b6aa"), "rim": Color("#bff9e7"), "glow": Color("#2fd6b0"), "name_col": Color("#7fe3d8"), "fx": 0},
	{"id": "A", "name": "AWESOME", "at": 600.0, "decay": 70.0, "accel": 0.06, "turbo": 0.08,
		"metal": Color("#accddc"), "rim": Color("#daffff"), "glow": Color("#6cc8ff"), "name_col": Color("#a2dff0"), "fx": 0},
	{"id": "S", "name": "SAVAGE!", "at": 900.0, "decay": 90.0, "accel": 0.10, "turbo": 0.12,
		"metal": Color("#4b3b22"), "rim": Color("#ffda78"), "glow": Color("#ffc23a"), "name_col": Color("#ffd84a"), "fx": 1},
	{"id": "SS", "name": "SICK SKILLS!!", "at": 1250.0, "decay": 115.0, "accel": 0.15, "turbo": 0.20,
		"metal": Color("#e8a64d"), "rim": Color("#ffdc99"), "glow": Color("#ff8a24"), "name_col": Color("#ffcf45"), "fx": 2},
	{"id": "SSS", "name": "SMOKIN' SEXY STYLE!!!", "at": 1650.0, "decay": 140.0, "accel": 0.20, "turbo": 0.25,
		"metal": Color("#ffd179"), "rim": Color("#fff1b7"), "glow": Color("#ff4424"), "name_col": Color("#ffd24a"), "fx": 3},
]
const MAX_PTS := 1950.0          # потолок шкалы (выше SSS не копится)
const NO_RANK_DECAY := 25.0      # таяние ниже D, очков/с

## Сколько очков даёт действие (ключ — имя действия гонщика: course_action / register_air_source).
## POINTS содержит повышенные награды за трюки в полёте со стильным источником.
const POINTS := {
	"drift": 40.0,               # за каждый уровень заноса (I — 40, II — 80, III — 120) — длинный занос ценнее
	"air_1": 95.0, "air_2": 110.0, "air_3": 110.0, "air_4": 130.0, "air_5": 130.0,   # 360, бочки, сальто
	"land": 60.0,                # чистое приземление после трюка или препятствия
	"land_trick": 25.0,          # + за каждый трюк этого полёта
	"ring": 120.0,               # пролёт через кольцо
	"cyl_clear": 95.0, "bus_clear": 120.0, "trash_clear": 75.0,   # перепрыгнул препятствие
	"geyser": 85.0, "steam": 50.0, "ramp": 40.0,                 # взлёт от струи, пара, трамплина
	"roof": 60.0,                # сошёл с крыши V-Class в полёт
	"roof_land": 160.0,          # приземлился на крышу V-Class
	"roof_jump": 120.0,          # прыжок с крыши V-Class
}
## подписи действий в индикаторе (мелкой строкой под шкалой)
const ACTION_NAMES := {
	"drift": "ЗАНОС", "air_1": "ВОЗДУШНЫЙ 360", "air_2": "БОЧКА ВЛЕВО", "air_3": "БОЧКА ВПРАВО",
	"air_4": "САЛЬТО ВПЕРЁД", "air_5": "САЛЬТО НАЗАД", "land": "ЧИСТАЯ ПОСАДКА", "ring": "В КОЛЬЦО",
	"cyl_clear": "НАД БАЛЛОНОМ", "bus_clear": "НАД МАРШРУТКОЙ", "trash_clear": "НАД МУСОРОМ",
	"geyser": "НА СТРУЕ", "steam": "НА ПАРУ", "ramp": "ТРАМПЛИН",
	"roof": "С КРЫШИ", "roof_land": "НА КРЫШУ V-CLASS", "roof_jump": "ПРЫЖОК С КРЫШИ",
}
## Очки после чистой посадки без игрового источника полёта. Индекс совпадает с видом трюка.
const FLAT_TRICK_POINTS := [0.0, 25.0, 35.0, 35.0, 45.0, 45.0]

## Разнообразие и повторы
const VARIETY := 0.15            # + за каждое ДРУГОЕ действие в текущем комбо (комбо ×4 — очки ×1.45)
const VARIETY_CAP := 1.9
const REPEAT_K := 0.45           # повтор того же действия: свежесть ×0.45
const FRESH_MIN := 0.08
const FRESH_RECOVER := 0.06      # свежесть возвращается, в секунду (спам раз в 3 с даёт около трети очков)

## Таяние
const GRACE := 3.0               # после стильного действия шкала стоит, с (окно комбо — 3 с, ранг живёт дольше)
const FREEZE_IN_AIR := true      # во время трюка и полёта со стильного источника шкала не тает

## Серьёзное происшествие расходует шанс; последний шанс понижает ранг на одну ступень.
const SERIOUS_FAULTS := ["trick_fail", "bad_landing", "hard_hit", "fall", "respawn"]
const CHANCES := 3
const DOWNGRADE_PROGRESS := 0.12
const RECOVERY_TIME := 0.8       # секунд на дороге без контакта для отделения следующего происшествия
const SYNC_INTERVAL := 0.25      # шаг подтверждения очков при естественном таянии
const HARD_HIT := 7.5            # м/с сближения — «сильное столкновение» (то же, что RaceData.AIR.hard_hit)
const LIGHT_HIT_K := 0.25        # лёгкое касание стены или соперника: минус доля очков (× сила касания 0..1)
const LIGHT_HIT_MIN := 30.0      # но не меньше стольких очков
const ITEM_HIT_K := 0.35         # попал под предмет соперника

## Награда за длинное комбо: комбо закончилось чисто (окно 3 с истекло), действий ≥ COMBO_MIN и очков стиля
## за комбо ≥ COMBO_PTS — турбо-импульс: ускорение (boost_t, тот же канал, что у заноса и трюка — FOV и пламя)
## и заряд турбо. Один раз за комбо.
const COMBO_MIN := 4
const COMBO_PTS := 250.0
const COMBO_BOOST := [0.0, 0.0, 0.0, 0.0, 0.7, 0.9, 1.1, 1.3]    # с по размеру комбо (последнее — для больших)
const COMBO_CHARGE := [0.0, 0.0, 0.0, 0.0, 18.0, 24.0, 30.0, 36.0]

## Вид индикатора (race_style_hud.gd)
const FONT := "res://assets/fonts/GrenzeGotisch-VF.ttf"
const FONT_WEIGHT := 880         # вариативный шрифт: насыщенность букв ранга
const NAME_WEIGHT := 650

## Музыка по рангу (race_style_music.gd). Ключ — гонщик (RaceVisual.RIDERS); пустой словарь — у гонщика своей
## темы пока нет, играет общая музыка трассы как раньше. Пример записи (когда появятся дорожки):
## "pahan": {"cue": "style_pahan", "bpm": 140.0, "quantize": 4,
##     "layers": [[1, 0, 0], [1, 0.4, 0], [1, 1, 0], [1, 1, 0.5], [1, 1, 1]],   # по ступеням ниже
##     "lowpass": [1800.0, 4000.0, 9000.0, 20000.0, 20000.0]}                    # для песни без дорожек
## Ступени: 0 — нет ранга / D–C (приглушённо), 1 — B–A (ударные, бас), 2 — S (основная тема), 3 — SS, 4 — SSS.
const MUSIC := {}
const MUSIC_TIER := [0, 0, 0, 1, 1, 2, 3, 4]   # ранг −1 (нет), D, C, B, A, S, SS, SSS → ступень музыки
const MUSIC_FADE := 1.6          # переход между слоями, с (вниз — вдвое медленнее)

static func rank_of(pts: float) -> int:
	var r := -1
	for i in RANKS.size():
		if pts >= float(RANKS[i]["at"]):
			r = i
	return r

static func rank_info(r: int) -> Dictionary:
	return RANKS[clampi(r, 0, RANKS.size() - 1)]

## доля шкалы внутри ранга (0..1) — тонкая полоска под названием
static func progress(pts: float) -> float:
	var r := rank_of(pts)
	var lo := 0.0 if r < 0 else float(RANKS[r]["at"])
	var hi := MAX_PTS if r >= RANKS.size() - 1 else float(RANKS[r + 1]["at"])
	return clampf((pts - lo) / maxf(1.0, hi - lo), 0.0, 1.0)

static func accel_bonus(r: int) -> float:
	return 0.0 if r < 0 else float(rank_info(r)["accel"])

static func turbo_bonus(r: int) -> float:
	return 0.0 if r < 0 else float(rank_info(r)["turbo"])
