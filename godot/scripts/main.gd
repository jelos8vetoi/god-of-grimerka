## Точка входа: управление, меню, запуск боя, звук. Ключ --autotest=папка — прогон без игрока со скриншотами.
extends Node

const ACTIONS := {
	"up": [KEY_W], "down": [KEY_S], "left": [KEY_A], "right": [KEY_D],
	"jump": [KEY_SPACE], "roll": [KEY_SHIFT], "block": [KEY_C], "sprint": [KEY_CTRL], "adlib": [KEY_Q], "rage": [KEY_R], "heat": [KEY_E],
	"ipod": [KEY_UP],
	"throw": [KEY_F],
	"tag": [KEY_TAB], "assist": [KEY_T], "overdrive": [KEY_G],
	"style1": [KEY_1], "style2": [KEY_2], "style3": [KEY_3],
	"pause": [KEY_ESCAPE], "fullscreen": [KEY_F11], "tut_skip": [KEY_BACKSPACE], "train_panel": [KEY_F1],
}

var game: Node
var menu: Control
var music: AudioStreamPlayer      # заглавный трек: проигрыватель принадлежит MusicDirector (только чтение)
var audio                 # менеджер звука (audio.gd)
var musiclog := false      # --musiclog: журнал решений режиссёра музыки (MUSICDIR …)
var musiccheck := ""       # --musiccheck=<папка>: музыкальный режиссёр (scripts/musiccheck.gd)
var audiolog := false     # --audiolog: печатать состояние музыки раз в секунду (и не глушить её в проверках)
var ipodcheck := ""        # --ipodcheck=<папка>: автопроверка iPod по кадрам (scripts/ipodcheck.gd)
var transcheck := ""        # --transcheck=<папка>: проверка переходов из меню в игру и паузы (scripts/transcheck.gd)
var deathcheck := ""        # --deathcheck=<папка>: проверка сцены гибели (scripts/deathcheck.gd)
var uiqa := ""              # --uiqa=<папка>: сквозная проверка всего интерфейса (scripts/uiqa.gd)
var soundcheck := ""        # --soundcheck=<папка>: звук как у игрока — меню, кампания, арена (scripts/soundcheck.gd)
var trainingcheck := ""     # --trainingcheck=<папка>: тренировочная арена из меню (scripts/trainingcheck.gd)
var golda67check := ""      # --golda67check=<папка>: приквел «ГОЛДА 67» из меню (scripts/golda67/golda67check.gd)
var modecheck := ""         # --modecheck=<папка>: главное меню и экран выбора режима (scripts/modecheck.gd)
var racecheck := ""         # --racecheck=<папка>: гонки на пылесосах из меню (scripts/racecheck.gd)
var racenet := ""           # --race-netcheck=<папка> (хост) / --race-netclient=<папка> (клиент): сетевая гонка (scripts/racenetcheck.gd)
var weathercheck := ""      # --weathercheck=<папка>: погода и случайные ситуации гонок (scripts/weathercheck.gd)
var raceeventcheck := ""    # --raceeventcheck=<папка>: динамические события трассы гонок (scripts/race_eventcheck.gd)
var race: Node              # идущая гонка (race.gd) или null
var minigame: Node          # мини-игра со своей сценой (ПАХАН НАБРАЛ МИКРОЗАЙМОВ, 5 НОЧЕЙ С ПАХАНОМ) или null
var microloanscheck := ""   # --microloanscheck=<папка>: мини-игра «микрозаймы» (scripts/microloans/microloanscheck.gd)
var trailermodes := ""      # --trailermodes=<папка>: кадры трейлера режимов (scripts/trailermodes.gd, tools/trailer/compose-modes.html)
var playtest := ""          # --playtest-race|ml|fn=<папка>: плейтест режима настоящим вводом (scripts/playtest_*.gd); здесь — какой режим
var playtest_out := ""
var trailermini := ""       # --trailermini=<папка>: кадры трейлера мини-игр (scripts/trailermini.gd, tools/trailer/compose-mini.html)
var uicheck := ""           # --uicheck=<папка>: вёрстка интерфейсов мини-игр во всех размерах окна (scripts/mg_uicheck.gd)
var fivenightscheck := ""   # --fivenightscheck=<папка>: мини-игра «5 ночей» (scripts/five_nights/fivenightscheck.gd)
var race_net: Node          # сетевая гонка (race_net.gd, /root/Main/RaceNet) или null — тогда игра офлайн
var net_msg := ""           # почему закончилась сетевая сессия (покажет экран ONLINE RACE)
var onechapter := false     # --onechapter: и в проверках только доступные игроку главы (проверка концовки первой главы)
var launcher := ""          # --launcher=<путь>: игру запустил лаунчер, обновление — через него
var ipodpause := false      # вместе с --ipodcheck: меню паузы и режим наушников (--pause)
var ipodbuds := false       # вместе с --ipodcheck: только наушники EarPods (--buds)
var ipodhand := false       # вместе с --ipodcheck: только проверка руки и позы (--hand)
var voicecheck := false   # --voicecheck: пройти диалог главы и напечатать, какие реплики заиграли
var sfx_pool: Array[AudioStreamPlayer] = []
var ui_sfx: MenuSfx
var sfx_cache := {}
var autotest := ""
var smoke := ""
var trailer := ""
var hudcheck := ""        # --hudcheck=<папка>: боевой HUD в игре (scripts/hudcheck.gd)
var execcheck := ""       # --execcheck=<папка>: реакции врагов и добивания (scripts/execcheck.gd)
var tagcheck := ""        # --tagcheck=<папка>: Tag Team (scripts/tagcheck.gd)
var flowcheck := ""       # --flowcheck=<папка>: смена стилей в бою (scripts/flowcheck.gd)
var hypecheck := ""       # --hypecheck=<папка>: Team Hype и Overdrive (scripts/hypecheck.gd)
var basecheck := ""       # --basecheck=<папка>: основа боевых анимаций (scripts/basecheck.gd)
var bottlecheck := ""     # --bottlecheck=<папка>: стиль «Водяра» (scripts/bottlecheck.gd)
var tyagacheck := ""      # --tyagacheck=<папка>: стиль «ТЯГА-812» (scripts/tyagacheck.gd)
var madkcheck := ""       # --madkcheck=<папка>: оружие madk1d — доска за спиной, гитара в двух руках (scripts/madkcheck.gd)
var duocheck := ""        # --duocheck=<папка>: дуэт-атака на [T] (scripts/duocheck.gd)
var lockcheck := ""       # --lockcheck=<папка>: захват цели (scripts/lockcheck.gd)
var movementcheck := ""   # --movementcheck=<папка>: рывок в воздухе и движение (scripts/movementcheck.gd)
var damagecheck := ""     # --damagecheck=<папка>: баланс урона (scripts/damagecheck.gd)
var balance_lab := ""
var balance_lab_baseline := ""
var balance_lab_current := ""
var balance_lab_scenario := ""
var aicheck := ""         # --aicheck=<папка>: ИИ врагов и боссов (scripts/aicheck.gd)
var vfxcheck := ""        # --vfxcheck=<папка>: эффекты боя по профилям атак (scripts/vfxcheck.gd)
var tutorialcheck := ""   # --tutorialcheck=<папка>: боевое обучение (scripts/tutorialcheck.gd)
var combatcheck := ""     # --combatcheck=<папка>: ядро боя в игре (scripts/combatcheck.gd)
var animlab := ""          # --animlab=<папка>: анимации в игре — сцены, листы кадров, замеры стоп (scripts/animlab.gd)
var start_ch := -1
var auto_len := 45.0
var font: Font

## ускоренная проверка: сколько игрового времени прошло (tools/checks.cjs сравнивает с настоящим)
func _exit_tree() -> void:
	if GameClock.fast():
		print("GAMECLOCK игра %.1f с, кадров %d" % [GameClock.ms() / 1000.0, Engine.get_process_frames()])

func _ready() -> void:
	for a in ACTIONS:
		if not InputMap.has_action(a):
			InputMap.add_action(a)
		for k in ACTIONS[a]:
			var e := InputEventKey.new()
			e.physical_keycode = k
			InputMap.action_add_event(a, e)
	# захват цели (lockon.gd): СКМ — взять / отпустить, колесо — следующая / предыдущая цель
	for a in [["attack", MOUSE_BUTTON_LEFT], ["heavy", MOUSE_BUTTON_RIGHT], ["lock", MOUSE_BUTTON_MIDDLE], ["lock_next", MOUSE_BUTTON_WHEEL_DOWN], ["lock_prev", MOUSE_BUTTON_WHEEL_UP]]:
		InputMap.add_action(a[0])
		var m := InputEventMouseButton.new()
		m.button_index = a[1]
		InputMap.action_add_event(a[0], m)
	# геймпад в меню: в Godot 4.7 у ui_accept / ui_cancel нет кнопок геймпада — A выбирает, B — назад
	for ui_n in [["ui_accept", JOY_BUTTON_A], ["ui_cancel", JOY_BUTTON_B]]:
		if not InputMap.action_get_events(ui_n[0]).any(func(ev): return ev is InputEventJoypadButton):
			var jb := InputEventJoypadButton.new()
			jb.button_index = ui_n[1]
			InputMap.action_add_event(ui_n[0], jb)
	var js := InputEventJoypadButton.new()
	js.button_index = JOY_BUTTON_RIGHT_STICK            # геймпад: нажатие правого стика — захват
	InputMap.action_add_event("lock", js)
	# геймпад в игре: левый стик — движение, правый — камера (game._pad_look), A прыжок, B уклонение, X удар, Y тяжёлый,
	# LB блок, RB взаимодействие и приём стиля, LT бросок, RT ПЕРЕГРУЗ, L3 бег, Back смена героя, Start пауза.
	# События клавиатуры в действиях остаются первыми: подсказки клавиш и переназначение не меняются.
	for ax in [["left", JOY_AXIS_LEFT_X, -1.0], ["right", JOY_AXIS_LEFT_X, 1.0], ["up", JOY_AXIS_LEFT_Y, -1.0], ["down", JOY_AXIS_LEFT_Y, 1.0],
			["throw", JOY_AXIS_TRIGGER_LEFT, 1.0], ["rage", JOY_AXIS_TRIGGER_RIGHT, 1.0]]:
		var jm := InputEventJoypadMotion.new()
		jm.axis = ax[1]
		jm.axis_value = ax[2]
		InputMap.action_add_event(ax[0], jm)
		InputMap.action_set_deadzone(ax[0], 0.3)
	for bt in [["jump", JOY_BUTTON_A], ["roll", JOY_BUTTON_B], ["attack", JOY_BUTTON_X], ["heavy", JOY_BUTTON_Y], ["block", JOY_BUTTON_LEFT_SHOULDER],
			["heat", JOY_BUTTON_RIGHT_SHOULDER], ["sprint", JOY_BUTTON_LEFT_STICK], ["tag", JOY_BUTTON_BACK], ["pause", JOY_BUTTON_START]]:
		var jb2 := InputEventJoypadButton.new()
		jb2.button_index = bt[1]
		InputMap.action_add_event(bt[0], jb2)
	RaceSave.setup_actions()           # гоночные действия race_* — свои, кампанию не трогают
	font = load("res://assets/fonts/RussoOne-Regular.ttf")
	Opts.apply(get_window())
	if "--balance-lab" in OS.get_cmdline_user_args():
		add_child(preload("res://scripts/balance_panel.gd").new())
		return
	# отдельная шина для голосов: их громкость не зависит от музыки и эффектов, и её можно измерить в --voicecheck
	if AudioServer.get_bus_index("Voice") < 0:
		AudioServer.add_bus()
		AudioServer.set_bus_name(AudioServer.bus_count - 1, "Voice")
	for i in 16:
		var p := AudioStreamPlayer.new()
		add_child(p)
		sfx_pool.append(p)
	ui_sfx = MenuSfx.new()               # звуки главного меню (синтез при запуске, menu_sfx.gd)
	add_child(ui_sfx)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--autotest="):
			autotest = arg.substr(11)
		elif arg.begins_with("--smoke="):
			smoke = arg.substr(8)
		elif arg.begins_with("--hudcheck="):
			hudcheck = arg.substr(11)
		elif arg.begins_with("--execcheck="):
			execcheck = arg.substr(12)
		elif arg.begins_with("--tagcheck="):
			tagcheck = arg.substr(11)
		elif arg.begins_with("--flowcheck="):
			flowcheck = arg.substr(12)
		elif arg.begins_with("--hypecheck="):
			hypecheck = arg.substr(12)
		elif arg.begins_with("--basecheck="):
			basecheck = arg.substr(12)
		elif arg.begins_with("--bottlecheck="):
			bottlecheck = arg.substr(14)
		elif arg.begins_with("--tyagacheck="):
			tyagacheck = arg.substr(13)
		elif arg.begins_with("--madkcheck="):
			madkcheck = arg.substr(12)
		elif arg.begins_with("--duocheck="):
			duocheck = arg.substr(11)
		elif arg.begins_with("--combatcheck="):
			combatcheck = arg.substr(14)
		elif arg.begins_with("--animlab="):
			animlab = arg.substr(10)
		elif arg.begins_with("--trailer="):
			trailer = arg.substr(10)
		elif arg.begins_with("--chapter="):
			start_ch = int(arg.substr(10)) - 1
		elif arg.begins_with("--ipodcheck="):
			ipodcheck = arg.substr(12)
			start_ch = max(start_ch, 0)
		elif arg.begins_with("--launcher="):
			launcher = arg.substr(11)
		elif arg.begins_with("--transcheck="):
			transcheck = arg.substr(13)
		elif arg.begins_with("--lockcheck="):
			lockcheck = arg.substr(12)
		elif arg.begins_with("--movementcheck="):
			movementcheck = arg.substr(16)
		elif arg.begins_with("--damagecheck="):
			damagecheck = arg.substr(14)
		elif arg.begins_with("--balance-lab-check="):
			balance_lab = arg.trim_prefix("--balance-lab-check=")
		elif arg.begins_with("--balance-lab-baseline="):
			balance_lab_baseline = arg.trim_prefix("--balance-lab-baseline=")
		elif arg.begins_with("--balance-lab-current="):
			balance_lab_current = arg.trim_prefix("--balance-lab-current=")
		elif arg.begins_with("--balance-lab-scenario="):
			balance_lab_scenario = arg.trim_prefix("--balance-lab-scenario=")
		elif arg.begins_with("--aicheck="):
			aicheck = arg.substr(10)
		elif arg.begins_with("--vfxcheck="):
			vfxcheck = arg.substr(11)
		elif arg.begins_with("--tutorialcheck="):
			tutorialcheck = arg.substr(16)
		elif arg.begins_with("--deathcheck="):
			deathcheck = arg.substr(13)
		elif arg.begins_with("--uiqa="):
			uiqa = arg.substr(7)
		elif arg.begins_with("--soundcheck="):
			soundcheck = arg.substr(13)
		elif arg.begins_with("--trainingcheck="):
			trainingcheck = arg.substr(16)
		elif arg.begins_with("--golda67check="):
			golda67check = arg.substr(15)
		elif arg.begins_with("--modecheck="):
			modecheck = arg.substr(12)
		elif arg.begins_with("--racecheck="):
			racecheck = arg.substr(12)
		elif arg.begins_with("--microloanscheck="):
			microloanscheck = arg.substr(18)
		elif arg.begins_with("--fivenightscheck="):
			fivenightscheck = arg.substr(18)
		elif arg.begins_with("--uicheck="):
			uicheck = arg.substr(10)
		elif arg.begins_with("--playtest-"):
			playtest = arg.substr(11, arg.find("=") - 11)
			playtest_out = arg.substr(arg.find("=") + 1)
		elif arg.begins_with("--trailermini="):
			trailermini = arg.substr(14)
		elif arg.begins_with("--trailermodes="):
			trailermodes = arg.substr(15)
		elif arg.begins_with("--race-netcheck="):
			racenet = arg.substr(16)
		elif arg.begins_with("--race-netclient="):
			racenet = arg.substr(17)
		elif arg.begins_with("--raceeventcheck="):
			raceeventcheck = arg.substr(17)
		elif arg.begins_with("--weathercheck="):
			weathercheck = arg.substr(15)
		elif arg == "--onechapter":
			onechapter = true
		elif arg == "--pause":
			ipodpause = true
		elif arg == "--buds":
			ipodbuds = true
		elif arg == "--hand":
			ipodhand = true
		elif arg == "--audiolog":
			audiolog = true
		elif arg == "--musiclog":
			musiclog = true
		elif arg.begins_with("--musiccheck="):
			musiccheck = arg.substr(13)
		elif arg == "--voicecheck":
			voicecheck = true
			audiolog = true
			start_ch = max(start_ch, 0)
		elif arg.begins_with("--seconds="):
			auto_len = float(arg.substr(10))
	audio = preload("res://scripts/audio.gd").new()
	audio.main = self
	add_child(audio)
	# автопроверки и прогоны (любые ключи, кроме запуска лаунчером) — тихо: окно без фокуса в углу, мышь не захватывается
	if Array(OS.get_cmdline_user_args()).any(func(x): return not String(x).begins_with("--launcher")):
		MouseMode.make_quiet(get_window())
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--posesheet="):
			var ps = preload("res://scripts/posesheet.gd").new()
			var v := arg.substr(12).split(",")
			ps.out = v[0]
			ps.who = v[1] if v.size() > 1 else ""
			ps.seq = Array(v.slice(2))
			add_child(ps)
			return
		if arg.begins_with("--dvor2check="):     # новый ДВОР в настоящем забеге: территории, три ступени боя, отступление, сумки, Миша
			var dc = preload("res://scripts/golda67/dvor2check.gd").new()
			dc.out = arg.substr(13)
			dc.main = self
			add_child(dc)
		if arg.begins_with("--dvor2view="):      # новый ДВОР (редизайн): кадры, кадр/с, проход по маршрутам, решётка арки
			var dv = preload("res://scripts/golda67/dvor2view.gd").new()
			dv.out = arg.substr(12)
			add_child(dv)
			return
		if arg.begins_with("--propsheet="):
			var pr = preload("res://scripts/propsheet.gd").new()
			pr.out = arg.substr(12)
			add_child(pr)
			return
		if arg.begins_with("--animcheck="):
			var ac = preload("res://scripts/animcheck.gd").new()
			ac.out = arg.substr(12)
			add_child(ac)
			return
	if balance_lab != "":
		var lab = preload("res://scripts/balance_lab.gd").new()
		lab.main = self
		add_child(lab)
		return
	if testing() != "":
		start_game(false, max(start_ch, 0))
	elif start_ch >= 0:
		start_game(false, start_ch)
	else:
		show_menu()
		if transcheck != "":
			var tq = preload("res://scripts/transcheck.gd").new()
			tq.main = self
			tq.out = transcheck
			add_child(tq)
		if deathcheck != "":
			var dq = preload("res://scripts/deathcheck.gd").new()
			dq.main = self
			dq.out = deathcheck
			add_child(dq)
		if uiqa != "":
			var q = preload("res://scripts/uiqa.gd").new()
			q.main = self
			q.out = uiqa
			add_child(q)
		if soundcheck != "":
			var snd = preload("res://scripts/soundcheck.gd").new()
			snd.main = self
			snd.out = soundcheck
			add_child(snd)
		if musiccheck != "":
			var mcc = preload("res://scripts/musiccheck.gd").new()
			mcc.main = self
			mcc.out = musiccheck
			add_child(mcc)
		if golda67check != "":
			var g67c = preload("res://scripts/golda67/golda67check.gd").new()
			g67c.main = self
			g67c.out = golda67check
			add_child(g67c)
		if trainingcheck != "":
			var trc = preload("res://scripts/trainingcheck.gd").new()
			trc.main = self
			trc.out = trainingcheck
			add_child(trc)
		if modecheck != "":
			var mdc = preload("res://scripts/modecheck.gd").new()
			mdc.main = self
			mdc.out = modecheck
			add_child(mdc)
		if microloanscheck != "":
			var mlc = load("res://scripts/microloans/microloanscheck.gd").new()
			mlc.main = self
			mlc.out = microloanscheck
			add_child(mlc)
		if trailermodes != "":
			var tmc = load("res://scripts/trailermodes.gd").new()
			tmc.main = self
			tmc.out = trailermodes
			add_child(tmc)
		if fivenightscheck != "":
			var fnc = load("res://scripts/five_nights/fivenightscheck.gd").new()
			fnc.main = self
			fnc.out = fivenightscheck
			add_child(fnc)
		if uicheck != "":
			var uic = load("res://scripts/mg_uicheck.gd").new()
			uic.main = self
			uic.out = uicheck
			add_child(uic)
		if playtest != "":
			var ptn = load("res://scripts/playtest_%s.gd" % playtest).new()
			ptn.main = self
			ptn.out = playtest_out
			add_child(ptn)
		if trailermini != "":
			var tmi = load("res://scripts/trailermini.gd").new()
			tmi.main = self
			tmi.out = trailermini
			add_child(tmi)
		if racecheck != "":
			var rcc = preload("res://scripts/racecheck.gd").new()
			rcc.main = self
			rcc.out = racecheck
			add_child(rcc)
		if racenet != "":
			var rnc = preload("res://scripts/racenetcheck.gd").new()
			rnc.main = self
			rnc.out = racenet
			add_child(rnc)
		if raceeventcheck != "":
			var rec = preload("res://scripts/race_eventcheck.gd").new()
			rec.main = self
			rec.out = raceeventcheck
			add_child(rec)
		if weathercheck != "":
			var wc = preload("res://scripts/weathercheck.gd").new()
			wc.main = self
			wc.out = weathercheck
			add_child(wc)

## звук меню: hover, move, confirm, back, open, close, card, value, deny, launch (menu_sfx.gd)
func ui(kind: String, pitch := 1.0) -> void:
	if ui_sfx != null:
		ui_sfx.play(kind, pitch)

func sfx(nm: String, vol := 0.0, pitch := 1.0) -> void:
	if not sfx_cache.has(nm):
		sfx_cache[nm] = load("res://assets/audio/" + nm + ".wav")
	for p in sfx_pool:
		if not p.playing:
			p.stream = sfx_cache[nm]
			p.volume_db = vol
			p.pitch_scale = pitch * randf_range(0.95, 1.05)
			p.play()
			return

func _unhandled_input(e: InputEvent) -> void:
	if e.is_action_pressed("fullscreen"):
		Opts.put("fullscreen", not bool(Opts.v("fullscreen")), get_window())   # та же настройка, что в меню

func show_menu() -> void:
	if game:
		game.queue_free()
		game = null
	if race:
		race.queue_free()
		race = null
	if minigame:
		minigame.queue_free()
		minigame = null
	MouseMode.set_to(Input.MOUSE_MODE_VISIBLE)
	# меню целиком — scripts/menu.gd (композиция, герои, экраны загрузки, настроек и дополнительного)
	var m := Menu.new()
	m.main = self
	menu = m
	add_child(m)

func label(t: String, size: int, col: Color) -> Label:
	var l := Label.new()
	l.text = t
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_override("font", font)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	return l

func button(t: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = t
	b.custom_minimum_size = Vector2(420, 64)
	b.add_theme_font_override("font", font)
	b.add_theme_font_size_override("font_size", 26)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.03, 0.03, 0.035, 0.9)
	sb.border_color = Color(0.95, 0.96, 0.97)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(4)
	var hv := sb.duplicate()
	hv.bg_color = Color(0.95, 0.96, 0.97)
	b.add_theme_color_override("font_hover_color", Color(0.03, 0.03, 0.035))
	b.add_theme_color_override("font_pressed_color", Color(0.03, 0.03, 0.035))
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_stylebox_override("normal", sb)
	b.add_theme_stylebox_override("hover", hv)
	b.add_theme_stylebox_override("pressed", hv)
	b.add_theme_stylebox_override("focus", sb)
	b.pressed.connect(func(): sfx("sfx_ui"); cb.call())
	b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	return b

## Проверка обновления: сборка знает свой коммит (data/build.json), а в описании релиза godot-build записан коммит свежей.
## Если они разные — в меню появляется кнопка, которая открывает страницу с новой версией. Без сети просто ничего не происходит.
const RELEASE_API := "https://api.github.com/repos/jelos8vetoi/god-of-grimerka/releases/tags/godot-build"
const RELEASE_URL := "https://github.com/jelos8vetoi/god-of-grimerka/releases/tag/godot-build"
## on_update получает действие «обновить»: через лаунчер, если игра запущена из него, иначе — открыть страницу релиза.
func _check_update(on_update: Callable) -> void:
	if testing() != "" or menu == null or not FileAccess.file_exists("res://data/build.json"):
		return
	var mine = JSON.parse_string(FileAccess.get_file_as_string("res://data/build.json"))
	if not (mine is Dictionary):
		return
	var http := HTTPRequest.new()
	menu.add_child(http)
	http.request_completed.connect(func(_result: int, code: int, _headers: PackedStringArray, body: PackedByteArray):
		if code != 200 or not is_instance_valid(menu):
			return
		var d = JSON.parse_string(body.get_string_from_utf8())
		if d is Dictionary and String(d.get("body", "")).find("`%s`" % String(mine.get("sha", ""))) < 0:
			if launcher != "" and FileAccess.file_exists(launcher):
				# лаунчер сам скачает новую сборку и снова запустит игру
				on_update.call(func():
					OS.create_process(launcher, PackedStringArray())
					get_tree().quit())
			else:
				on_update.call(func(): OS.shell_open(RELEASE_URL)))
	http.request(RELEASE_API, PackedStringArray(["User-Agent: god-of-grimerka-game"]))

func testing() -> String:
	return autotest + smoke + trailer + animlab + combatcheck + hudcheck + execcheck + tagcheck + flowcheck + hypecheck + basecheck + bottlecheck + tyagacheck + madkcheck + duocheck + tutorialcheck + vfxcheck + aicheck + damagecheck + movementcheck + lockcheck + balance_lab

## Боевое обучение: в обычной игре и в его проверке; в остальных проверках и прогонах карточки бой не прерывают
## Играет человек, а не проверка: только тогда игра пишет его настройки iPod и прочее «на выходе»
func user_play() -> bool:
	return testing() == "" and ipodcheck == "" and transcheck == "" and deathcheck == "" and uiqa == "" and trainingcheck == "" and golda67check == "" and soundcheck == "" and modecheck == "" and racecheck == "" and racenet == "" and weathercheck == "" and raceeventcheck == "" and microloanscheck == "" and fivenightscheck == "" and uicheck == "" and trailermini == "" and (playtest == "" or playtest == "golda67") and trailermodes == "" and not voicecheck

func tutorial_on() -> bool:
	if tutorialcheck != "":
		return true
	return testing() == "" and ipodcheck == "" and transcheck == "" and deathcheck == "" and uiqa == "" and trainingcheck == "" and golda67check == "" and modecheck == "" and soundcheck == "" and racecheck == "" and racenet == "" and weathercheck == "" and raceeventcheck == "" and microloanscheck == "" and fivenightscheck == "" and uicheck == "" and trailermini == "" and playtest == "" and trailermodes == "" and not voicecheck

## Кинематографичный запуск из меню (NEW GAME, CONTINUE, LOAD GAME): шторка → игра создаётся за ней → мир проявляется,
## камера облетает Пахана, HUD появляется по очереди, потом управление и сюжет. Повторный вызов во время перехода игнорируется.
var intro_fx: IntroFX
var starting := false       # запуск из меню уже идёт: второй вызов ничего не делает
## Шторка прошлого перехода ещё открывается (вышли в меню сразу после запуска) — новый запуск ждёт её, а не теряется
func _intro_ready() -> bool:
	if intro_fx == null:
		intro_fx = IntroFX.new()
		add_child(intro_fx)
	if starting or game != null:
		return false
	starting = true
	while intro_fx.busy:
		await get_tree().process_frame
	return true

func cinematic_start(from_save: bool, chapter := -1, line := "") -> void:
	if not await _intro_ready():
		return
	await intro_fx.cover("WELCOME BACK" if from_save else "ENTERING THE CLOUD", line)
	if from_save:
		var d = JSON.parse_string(FileAccess.get_file_as_string("user://grimerka_save.json")) if FileAccess.file_exists("user://grimerka_save.json") else null
		if not (d is Dictionary):
			starting = false
			await intro_fx.fail("Сохранение не читается — начни новую игру.", show_menu)
			return
	start_game(from_save, chapter, true)
	starting = false
	for i in 3:
		await get_tree().process_frame
	intro_fx.reveal()

## Тренировочная арена из меню: та же шторка, что у NEW GAME, но без сюжета и без сюжетного сохранения
func cinematic_training(hero: String, style: String) -> void:
	if not await _intro_ready():
		return
	await intro_fx.cover("TRAINING ARENA", "Тренировка · без сюжета и сохранения")
	await start_training(hero, style)
	starting = false
	for i in 3:
		await get_tree().process_frame
	intro_fx.reveal()

## «ГОЛДА 67» из меню: та же шторка; игра создаётся как у арены, сюжет кампании не идёт, её сохранение не пишется
func cinematic_golda67() -> void:
	if not await _intro_ready():
		return
	await intro_fx.cover("ГОЛДА 67", "сюжетный приквел · подъезд")
	await start_golda67()
	starting = false
	for i in 3:
		await get_tree().process_frame
	intro_fx.reveal()

func start_golda67() -> void:
	if menu:
		menu.queue_free()
		menu = null
	if game:
		game.queue_free()
	game = preload("res://scripts/game.gd").new()
	game.main = self
	add_child(game)
	var uargs: Array = Array(OS.get_cmdline_user_args())
	G67Turf.no_extras = uargs.any(func(a): return String(a).begins_with("--dvor2check"))
	G67DvorEvents.all_for_check = uargs.any(func(a): return String(a).begins_with("--dvor2check"))      # проверка ставит все пять событий двора
	Golda67.old_yard = not uargs.is_empty() and not uargs.any(func(a): return String(a).begins_with("--dvor2check") or String(a).begins_with("--launcher") or String(a).begins_with("--playtest-golda67") or String(a).begins_with("--pt-"))
	var g67 := Golda67.new()
	game.golda = g67
	game.add_child(g67)
	g67.setup(game)
	g67.auto_clips = (golda67check == "" and not uargs.any(func(a2): return String(a2).begins_with("--dvor2check"))) or OS.get_cmdline_user_args().has("--g67-real")      # проверка показывает ролики в своём разделе; --g67-real — как у игрока
	game._apply_upgrades()
	await g67.begin()

## конец «ГОЛДА 67»: меню → выбор режима на её карточке
func end_golda67() -> void:
	show_menu()
	if menu != null:
		menu.open_modes(ModeSelect.index_of("golda67"))

## Гонка на пылесосах из меню: та же шторка; сюжет, опыт и сохранение кампании не участвуют
func cinematic_race(cfg: Dictionary) -> void:
	if not await _intro_ready():
		return
	var mode := String(cfg.get("mode", "single"))
	await intro_fx.cover("VACUUM RACING", String(RaceData.track(String(cfg.get("track", "")))["name"]) + " · " + {"single": "одиночная гонка", "time": "заезд на время", "online": "сетевая гонка"}.get(mode, ""))
	start_race(cfg)
	starting = false
	for i in 3:
		await get_tree().process_frame
	intro_fx.reveal()

## Мини-игра со своей сценой (MINIGAMES): та же шторка, что у режимов; основная игра и гонка не создаются.
const MINIGAMES := {
	"microloans": {"scene": "res://scenes/microloans/microloans.tscn", "title": "ПАХАН НАБРАЛ МИКРОЗАЙМОВ", "sub": "неделя долгов · 7 дней · 5 концовок"},
	"five_nights": {"scene": "res://scenes/five_nights/five_nights.tscn", "title": "5 НОЧЕЙ С ПАХАНОМ", "sub": "«ты просто хотел спокойно отработать смену»"},
}

func cinematic_minigame(id: String, opt := {}) -> void:
	if not MINIGAMES.has(id) or not await _intro_ready():
		return
	await intro_fx.cover(String(MINIGAMES[id]["title"]), String(MINIGAMES[id]["sub"]))
	start_minigame(id, opt)
	starting = false
	for i in 3:
		await get_tree().process_frame
	intro_fx.reveal()

func start_minigame(id: String, opt := {}) -> void:
	if menu:
		menu.queue_free()
		menu = null
	if game:
		game.queue_free()
		game = null
	if race:
		race.queue_free()
		race = null
	if minigame:
		minigame.queue_free()
		minigame = null
	var ps := load(String(MINIGAMES[id]["scene"])) as PackedScene
	var mg := ps.instantiate()
	mg.set("main", self)
	minigame = mg
	add_child(mg)
	if mg.has_method("begin"):
		mg.begin(bool(opt.get("continue", false)))

## конец мини-игры: меню → выбор режима на её карточке
func end_minigame(mode_idx: int) -> void:
	show_menu()
	if menu != null:
		menu.open_modes(mode_idx)

func start_race(cfg: Dictionary) -> void:
	if menu:
		menu.queue_free()
		menu = null
	if game:
		game.queue_free()
		game = null
	if race:
		race.queue_free()
		race = null
	MouseMode.set_to(Input.MOUSE_MODE_HIDDEN)
	var r := Race.new()
	race = r
	add_child(r)
	r.setup(self, cfg)

## сетевая гонка: хост начал — строим трассу (у всех одинаково)
func start_online_race(cfg: Dictionary) -> void:
	if race != null:
		return
	if intro_fx == null:
		intro_fx = IntroFX.new()
		add_child(intro_fx)
	start_race(cfg)
	if menu:
		menu.queue_free()
		menu = null

## конец сетевой гонки или сессии: меню → ONLINE RACE (лобби, если соединение живо; иначе стартовый экран с причиной)
func end_race_online(reason: String) -> void:
	net_msg = reason
	show_menu()
	if menu != null:
		menu.open_modes(ModeSelect.index_of("race"))
		menu.open_online()

## конец гонки: в главное меню или сразу в меню гонок
func end_race(to_race_menu: bool) -> void:
	show_menu()
	if to_race_menu and menu != null:
		menu.open_modes(ModeSelect.index_of("race"))
		menu.open_race()

func start_training(hero: String, style: String) -> void:
	if menu:
		menu.queue_free()
		menu = null
	if game:
		game.queue_free()
	game = preload("res://scripts/game.gd").new()
	game.main = self
	add_child(game)
	var arena := Training.new()
	game.training = arena
	game.add_child(arena)
	arena.setup(game)
	game._apply_upgrades()
	await arena.begin(hero, style)

func start_survival() -> void:
	if menu == null or not await _intro_ready():
		return
	menu.launching = true
	await intro_fx.cover("ENDLESS SURVIVAL", "Снежная арена")
	start_game(false, -1, true, &"survival")
	starting = false
	for i in 3:
		await get_tree().process_frame
	intro_fx.reveal()

func restart_survival(previous: Node) -> void:
	if not is_instance_valid(previous) or game != previous or not game.is_survival():
		return
	get_tree().paused = false
	Engine.time_scale = 1.0
	start_game(false, -1, false, &"survival")

func start_game(from_save := false, chapter := -1, cinematic := false, run_type := &"campaign") -> void:
	if menu:
		menu.queue_free()
		menu = null
	if game:
		game.process_mode = Node.PROCESS_MODE_DISABLED
		game.queue_free()
	game = preload("res://scripts/game.gd").new()
	game.main = self
	game.run_type = run_type
	game.intro_on = cinematic
	add_child(game)
	if run_type == &"survival":
		game.begin_survival()
		return
	if run_type == &"balance_lab":
		game._load_arena("snow")
		game.mode = "fight"
		game.tag.auto_assist = false
		return
	if ipodcheck != "":
		var chk = preload("res://scripts/ipodcheck.gd").new()
		chk.game = game
		chk.out = ipodcheck
		chk.hand_only = ipodhand
		chk.buds_only = ipodbuds
		chk.pause_only = ipodpause
		chk.as_madk = OS.get_cmdline_user_args().has("--madk")
		add_child(chk)
	if smoke != "":
		game.auto_kill = 1.6
	game.auto_len = auto_len
	if hudcheck != "":
		var hc = preload("res://scripts/hudcheck.gd").new()
		hc.game = game
		hc.out = hudcheck
		game.director = hc
		game.add_child(hc)
	if execcheck != "":
		var ec = preload("res://scripts/execcheck.gd").new()
		ec.game = game
		ec.out = execcheck
		game.director = ec
		game.add_child(ec)
	if tagcheck != "":
		var tc = preload("res://scripts/tagcheck.gd").new()
		tc.game = game
		tc.out = tagcheck
		game.director = tc
		game.add_child(tc)
	if flowcheck != "":
		var fc = preload("res://scripts/flowcheck.gd").new()
		fc.game = game
		fc.out = flowcheck
		game.director = fc
		game.add_child(fc)
	if hypecheck != "":
		var hc2 = preload("res://scripts/hypecheck.gd").new()
		hc2.game = game
		hc2.out = hypecheck
		game.director = hc2
		game.add_child(hc2)
	if basecheck != "":
		var bc = preload("res://scripts/basecheck.gd").new()
		bc.game = game
		bc.out = basecheck
		game.director = bc
		game.add_child(bc)
	if bottlecheck != "":
		var btc = preload("res://scripts/bottlecheck.gd").new()
		btc.game = game
		btc.out = bottlecheck
		game.director = btc
		game.add_child(btc)
	if tyagacheck != "":
		var tgc = preload("res://scripts/tyagacheck.gd").new()
		tgc.game = game
		tgc.out = tyagacheck
		game.director = tgc
		game.add_child(tgc)
	if lockcheck != "":
		var lkc = preload("res://scripts/lockcheck.gd").new()
		lkc.game = game
		lkc.out = lockcheck
		game.director = lkc
		game.add_child(lkc)
	if movementcheck != "":
		var mvc = preload("res://scripts/movementcheck.gd").new()
		mvc.game = game
		mvc.out = movementcheck
		game.director = mvc
		game.add_child(mvc)
	if damagecheck != "":
		var dmc = preload("res://scripts/damagecheck.gd").new()
		dmc.game = game
		dmc.out = damagecheck
		game.director = dmc
		game.add_child(dmc)
	if aicheck != "":
		var aic = preload("res://scripts/aicheck.gd").new()
		aic.game = game
		aic.out = aicheck
		game.director = aic
		game.add_child(aic)
	if vfxcheck != "":
		var vxc = preload("res://scripts/vfxcheck.gd").new()
		vxc.game = game
		vxc.out = vfxcheck
		game.director = vxc
		game.add_child(vxc)
	if tutorialcheck != "":
		var tuc = preload("res://scripts/tutorialcheck.gd").new()
		tuc.game = game
		tuc.out = tutorialcheck
		game.director = tuc
		game.add_child(tuc)
	if madkcheck != "":
		var mkc = preload("res://scripts/madkcheck.gd").new()
		mkc.game = game
		mkc.out = madkcheck
		game.director = mkc
		game.add_child(mkc)
	if duocheck != "":
		var dc = preload("res://scripts/duocheck.gd").new()
		dc.game = game
		dc.out = duocheck
		game.director = dc
		game.add_child(dc)
	if combatcheck != "":
		var cc = preload("res://scripts/combatcheck.gd").new()
		cc.game = game
		cc.out = combatcheck
		game.director = cc
		game.add_child(cc)
	if animlab != "":
		var lab = preload("res://scripts/animlab.gd").new()
		lab.game = game
		lab.out = animlab
		game.director = lab
		game.add_child(lab)
	if trailer != "":
		var d = preload("res://scripts/director.gd").new()
		d.game = game
		d.out = trailer
		game.director = d
		game.add_child(d)
	game.begin(from_save, chapter)
