## Локальный индикатор стиля. Маски глифов отрисовываются один раз, фаски и переходы считает шейдер.
class_name RaceStyleHud
extends Control

const GLYPH_SHADER := preload("res://scripts/race_style_glyph.gdshader")
const GLYPH_SIZE := Vector2(320, 170)
const CENTER := Vector2(177, 83)
const TRACK := Rect2(36, 185, 282, 11)
const INK := Color("#12131b")
const DAMAGE := Color("#ff936c")
var D := RaceStyleData

var rider: RaceRider
var calm := false
var _face_font: FontVariation
var _title_font: FontVariation
var _ui_font: Font
var _haze: GradientTexture2D
var _masks: Array[ViewportTexture] = []
var _face: TextureRect
var _pieces: Array[TextureRect] = []

var _rank := -1
var _previous := -1
var _up := 1.0
var _down := 1.0
var _hit := 1.0
var _point_flash := 0.0
var _latest := ""
var _seen_gain := 0
var _seen_loss := 0
var _spent := -1
var _refilling := false
var _chances := D.CHANCES
var _bar := 0.0
var _time := 0.0

func _ready() -> void:
	size = Vector2(352, 255)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_face_font = _font(D.FONT_WEIGHT, 0)
	_title_font = _font(D.NAME_WEIGHT, 1)
	_ui_font = preload("res://assets/fonts/RussoOne-Regular.ttf")
	_haze = GradientTexture2D.new()
	_haze.width = 128
	_haze.height = 128
	_haze.fill = GradientTexture2D.FILL_RADIAL
	_haze.fill_from = Vector2(0.5, 0.5)
	_haze.fill_to = Vector2(1.0, 0.5)
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.45, 0.72, 1.0])
	gradient.colors = PackedColorArray([Color.WHITE, Color(1, 1, 1, 0.74), Color(1, 1, 1, 0.25), Color(1, 1, 1, 0.0)])
	_haze.gradient = gradient
	for i in D.RANKS.size():
		_masks.append(_glyph_mask(i))
	_pieces = [_glyph_layer(-1.0), _glyph_layer(1.0)]
	_face = _glyph_layer(0.0)
	queue_redraw()

func _font(weight: int, spacing: int) -> FontVariation:
	var font := FontVariation.new()
	font.base_font = load(D.FONT)
	font.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("weight"): weight}
	font.spacing_glyph = spacing
	return font

func _glyph_mask(rank: int) -> ViewportTexture:
	var target := SubViewport.new()
	target.size = Vector2i(GLYPH_SIZE * 2.0)
	target.transparent_bg = true
	target.disable_3d = true
	target.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(target)
	var letters := Node2D.new()
	target.add_child(letters)
	letters.draw.connect(_draw_mask.bind(letters, rank))
	return target.get_texture()

func _draw_mask(letters: Node2D, rank: int) -> void:
	var id := String(D.RANKS[rank]["id"])
	var count := id.length()
	var steps := [0.0] if count == 1 else ([-49.0, 48.0] if count == 2 else [-85.0, 0.0, 85.0])
	for i in count:
		var main := count == 1 or (count == 3 and i == 1)
		var font_size := 432 if main else (388 if count == 2 else 328)
		var letter := id.substr(i, 1)
		var width := _face_font.get_string_size(letter, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		var anchor := Vector2(GLYPH_SIZE.x + 2.0 * float(steps[i]), 291.0 if main else 277.0)
		var slope := -0.075 if main else (-0.14 if i == 0 else 0.01)
		letters.draw_set_transform_matrix(Transform2D(Vector2(1, 0).rotated(slope), Vector2(-0.15, 1).rotated(slope), anchor))
		letters.draw_string(_face_font, Vector2(-width * 0.5, 0.0), letter, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)

func _glyph_layer(fragment_side: float) -> TextureRect:
	var rect := TextureRect.new()
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.size = GLYPH_SIZE
	rect.pivot_offset = GLYPH_SIZE * 0.5
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	rect.material = ShaderMaterial.new()
	(rect.material as ShaderMaterial).shader = GLYPH_SHADER
	(rect.material as ShaderMaterial).set_shader_parameter("fragment_side", fragment_side)
	rect.hide()
	add_child(rect)
	return rect

func _process(dt: float) -> void:
	calm = bool(Opts.v("less_flash"))
	_time += dt
	var style: RaceStyle = rider.style if is_instance_valid(rider) else null
	var next := -1
	var progress := 0.0
	if style != null:
		next = style.rank
		progress = D.progress(style.pts)
		_chances = style.chances
		if _seen_gain != style.last_serial:
			_seen_gain = style.last_serial
			var action := String(D.ACTION_NAMES.get(style.last_action, style.last_action))
			_latest = action + ("  +%d" % roundi(style.last_gain) if style.last_gain >= 1.0 else "")
			_point_flash = 1.0
		if _seen_loss != style.lost_serial:
			_seen_loss = style.lost_serial
			_spent = style.spent_chance
			_refilling = _spent == 0 and _chances == D.CHANCES
			_hit = 0.0
	if next != _rank:
		if next > _rank:
			_up = 0.0
			_down = 1.0
		else:
			_up = 1.0
			_down = 0.0
			_previous = _rank
		_rank = next
	_up = minf(1.0, _up + dt / 0.66)
	_down = minf(1.0, _down + dt / 0.68)
	_hit = minf(1.0, _hit + dt / 0.52)
	_point_flash = maxf(0.0, _point_flash - dt * 2.6)
	_bar = lerpf(_bar, progress, 1.0 - exp(-10.0 * dt))
	visible = _rank >= 0 or _down < 1.0 or (_bar > 0.01 and is_instance_valid(rider) and rider.style.pts > 0.0)
	if not visible:
		return
	_update_glyphs()
	queue_redraw()

func _update_glyphs() -> void:
	var strength := 0.35 if calm else 1.0
	var g := smoothstep(0.0, 0.72, _up)
	var settle := smoothstep(0.18, 0.77, _down)
	var shift := Vector2(0.0, (1.0 - g) * 14.0 - (1.0 - settle) * 9.0) * strength
	var zoom := 1.0 + strength * (0.17 * sin(g * PI) - 0.11 * (1.0 - settle))
	var sweep := lerpf(0.19, 1.29, _up) if not calm and _up < 1.0 else -1.0
	_place_glyph(_face, _rank, shift, zoom, g * settle, sweep)
	for i in _pieces.size():
		var side := -1.0 if i == 0 else 1.0
		var split := Vector2(side * 28.0 * _down, 14.0 * _down * _down - side * 4.0 * _down) * strength
		_place_glyph(_pieces[i], _previous, split, 1.0, 0.92 * pow(1.0 - _down, 1.2))
		_pieces[i].rotation = side * 0.11 * _down * strength

func _place_glyph(rect: TextureRect, rank: int, offset: Vector2, zoom: float, opacity: float, sweep := -1.0) -> void:
	rect.visible = rank >= 0 and opacity > 0.002
	if not rect.visible:
		return
	if rect.texture != _masks[rank]:
		rect.texture = _masks[rank]
		var material := rect.material as ShaderMaterial
		var info: Dictionary = D.RANKS[rank]
		material.set_shader_parameter("metal", info["metal"])
		material.set_shader_parameter("rim", info["rim"])
		material.set_shader_parameter("aura", info["glow"])
	rect.position = CENTER - GLYPH_SIZE * 0.5 + offset
	rect.scale = Vector2.ONE * zoom
	var material := rect.material as ShaderMaterial
	material.set_shader_parameter("opacity", opacity)
	material.set_shader_parameter("sweep", sweep)
	var level := float(D.RANKS[rank]["fx"])
	var pulse := sin(_up * PI) * exp(-2.1 * _up) if rect == _face and not calm else 0.0
	material.set_shader_parameter("glow_strength", 0.60 + 0.16 * level + pulse * (0.85 + 0.16 * level))

func _draw() -> void:
	if _rank >= 0:
		var info: Dictionary = D.RANKS[_rank]
		var glow: Color = info["glow"]
		var breath := 1.0 if calm else 0.94 + 0.06 * sin(_time * 2.0)
		var emphasis := float(info["fx"])
		draw_texture_rect(_haze, Rect2(7, -16, 340, 210), false, Color(0.018, 0.021, 0.034, 0.82))
		draw_texture_rect(_haze, Rect2(52, 4, 250, 158), false, Color(glow, (0.21 + 0.075 * emphasis) * breath))
		draw_texture_rect(_haze, Rect2(6, 135, 340, 122), false, Color(0.015, 0.018, 0.027, 0.82))
		_blades(glow, emphasis)
		_details(info, glow)
	elif _bar > 0.01 and is_instance_valid(rider) and rider.style.pts > 0.0:
		_details(D.RANKS[0], D.RANKS[0]["glow"])
	if _down < 0.84 and not calm:
		_fragments()

func _blades(glow: Color, level: float) -> void:
	var pale: Color = D.RANKS[_rank]["rim"]
	var swell := sin(_up * PI) * (0.0 if calm else 1.0)
	for side in [-1.0, 1.0]:
		var origin := CENTER + Vector2(side * (51.0 + (47.0 if _rank >= 5 else 0.0)), 4.0)
		var span := 63.0 - (16.0 if _rank >= 5 else 0.0)
		var tail := origin + Vector2(side * span, 27.0)
		var p := origin + Vector2(side * span * 0.49, 18.0)
		var poly := PackedVector2Array([origin + Vector2(0, -26), p + Vector2(0, -5), tail, p + Vector2(0, 2), origin + Vector2(0, 12)])
		draw_colored_polygon(poly, Color(INK.lerp(glow, 0.10), 0.64))
		draw_polyline(PackedVector2Array([origin + Vector2(0,-26), p + Vector2(0,-5), tail]), Color(pale, 0.28 + swell * 0.25 + 0.10 * level), 1.1, true)
		_diamond(tail, Vector2(3.0, 2.0), Color(pale, 0.67))
		for j in int(level):
			var root := origin + Vector2(side * (2.0 + j * 7.0), -11.0 - j * 17.0)
			var tip := root + Vector2(side * (span + 4.0 - j * 3.0), -23.0 + j * 14.0)
			var notch := root.lerp(tip, 0.62) + Vector2(0, -10.0)
			draw_colored_polygon(PackedVector2Array([root, notch, tip, root.lerp(tip, 0.57)]), Color(glow, 0.14 + 0.08 * j))
			draw_polyline(PackedVector2Array([root, notch, tip]), Color(pale, 0.60 - 0.10 * j + swell * 0.16), 1.2, true)
	if level >= 2.0:
		var crown := Vector2(CENTER.x, 11)
		draw_polyline(PackedVector2Array([crown + Vector2(-29, 13), crown + Vector2(-11, 6), crown, crown + Vector2(11, 6), crown + Vector2(29, 13)]), Color(pale, 0.64), 1.2, true)
		_diamond(crown, Vector2(4, 5), pale)
	if level >= 3.0:
		for i in (0 if calm else 8):
			var phase := fposmod(_time * (0.32 + 0.03 * i) + 0.31 * i, 1.0)
			var side := 1.0 if i % 2 == 0 else -1.0
			var spark := CENTER + Vector2(side * (88.0 + 8.0 * (i % 3) + phase * 35.0), 50.0 - phase * 125.0)
			_diamond(spark, Vector2(1.5, 3.0), Color(glow.lerp(pale, 0.72), sin(PI * phase) * 0.78))

func _details(info: Dictionary, glow: Color) -> void:
	var title := String(info["name"])
	var title_col: Color = info["name_col"]
	if _rank >= 0:
		_centered(_title_font, title, 174, 28 if title.length() < 15 else 25, title_col.lightened(0.18))
	var frame := PackedVector2Array([TRACK.position + Vector2(-9, 5.5), TRACK.position + Vector2(-3, -2), TRACK.position + Vector2(TRACK.size.x + 3, -2), TRACK.end + Vector2(9, -5.5), TRACK.end + Vector2(3, 2), TRACK.position + Vector2(-3, 13)])
	draw_colored_polygon(frame, Color(INK, 0.94))
	frame.append(frame[0])
	draw_polyline(frame, Color(glow.lightened(0.45), 0.77), 1.1, true)
	draw_rect(TRACK, Color(glow.darkened(0.78), 0.67))
	var fill := TRACK.size.x * _bar
	if fill > 0.1:
		var head := glow.lerp(DAMAGE, (1.0 - _hit) * 0.75)
		draw_rect(Rect2(TRACK.position, Vector2(fill, 11)), head.darkened(0.45))
		draw_rect(Rect2(TRACK.position + Vector2(0, 2), Vector2(fill, 6)), head.lerp(Color.WHITE, 0.16 + 0.24 * _point_flash))
		draw_rect(Rect2(TRACK.position + Vector2(maxf(0, fill - 3.5), 1), Vector2(minf(fill, 3.5), 8)), head.lightened(0.76))
	for i in range(1, 12):
		var x := TRACK.position.x + float(i) * TRACK.size.x / 12.0
		draw_line(Vector2(x - 1, 194), Vector2(x + 2, 187), Color(INK, 0.59 if i % 3 == 0 else 0.29), 1.0, true)
	if is_instance_valid(rider) and rider.combo >= 2:
		var ratio := clampf(rider.combo_t / float(RaceData.AIR.combo_window), 0.0, 1.0)
		draw_line(Vector2(36, 200), Vector2(36 + 282 * ratio, 200), Color(glow.lightened(0.4), 0.68), 1.0)
	if _rank >= 0:
		for i in D.CHANCES:
			_chance(i, glow)
		var buff := "РАЗГОН +%d%%    ТУРБО +%d%%" % [roundi(float(info["accel"]) * 100.0), roundi(float(info["turbo"]) * 100.0)]
		_caption(_ui_font, buff, Vector2(119, 222), 12, title_col.lerp(Color.WHITE, 0.26))
	if not _latest.is_empty():
		var combo := "×%d  ·  " % rider.combo if is_instance_valid(rider) and rider.combo >= 2 else ""
		_centered(_ui_font, combo + _latest, 246, 14, Color("#f3f0ef").lerp(title_col, 0.74 * _point_flash))

func _chance(index: int, glow: Color) -> void:
	var center := Vector2(41 + 24 * index, 217)
	var reacted := index == _spent and _hit < 1.0
	var active := index < _chances and (not _refilling or _hit > 0.73)
	var remaining := _chances == 1 and active
	var pulse := 0.0 if calm else 0.5 + 0.5 * sin(_time * 4.1)
	var edge := DAMAGE.lerp(Color("#ffdca1"), pulse * 0.64) if remaining else glow.lightened(0.53)
	_diamond(center, Vector2(9, 10), Color(INK, 0.94))
	_diamond(center, Vector2(7, 8), Color(edge, 0.93 if active else 0.40))
	_diamond(center, Vector2(5.5, 6.5), edge.darkened(0.42) if active else INK)
	if active:
		draw_colored_polygon(PackedVector2Array([center + Vector2(0, -6.5), center, center + Vector2(-5.5, 0)]), edge.lightened(0.62))
		draw_colored_polygon(PackedVector2Array([center, center + Vector2(5.5, 0), center + Vector2(0, 6.5)]), edge)
	if reacted:
		var spread := 0.0 if calm else 12.0 * _hit
		for side in [-1.0, 1.0]:
			var p := center + Vector2(spread * side, -5.0 * _hit)
			draw_colored_polygon(PackedVector2Array([p, p + Vector2(0, -7.0 * side), p + Vector2(side * 5.0, 0)]), Color(DAMAGE.lightened(0.38), (1.0 - _hit) * (0.50 if calm else 0.93)))

func _fragments() -> void:
	for i in 8:
		var side := -1.0 if i % 2 == 0 else 1.0
		var p := CENTER + Vector2(side * (17.0 + 47.0 * _down + i * 2.0), float(i - 4) * 10.0 + _down * 27.0)
		draw_colored_polygon(PackedVector2Array([p, p + Vector2(side * 4.0, 4.0), p + Vector2(0, 8.0)]), Color(D.RANKS[_previous]["rim"], 0.75 * (1.0 - _down)))

func _diamond(center: Vector2, radius: Vector2, color: Color) -> void:
	draw_colored_polygon(PackedVector2Array([center - Vector2(0, radius.y), center + Vector2(radius.x, 0), center + Vector2(0, radius.y), center - Vector2(radius.x, 0)]), color)

func _centered(font: Font, value: String, y: float, font_size: int, color: Color) -> void:
	var width := font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	_caption(font, value, Vector2(CENTER.x - width * 0.5, y), font_size, color)

func _caption(font: Font, value: String, at: Vector2, font_size: int, color: Color) -> void:
	draw_string_outline(font, at + Vector2(0, 1), value, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, 2, Color(0.035, 0.038, 0.052, 0.88))
	draw_string(font, at, value, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)