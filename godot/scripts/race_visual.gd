## Гонщик на пылесосе ТЯГА-812 — только вид: персонаж игры (Пахан, madk1d, клиппер, хейтер, бот, Дрей) верхом
## на модели tyaga812.glb, позы езды — те же клипы, что у Пахана в кампании (TyagaClips: RideSit, RideBoost,
## RideDrift, RideJump…). Физики и ввода здесь нет: их ведёт гоночный участник (race_rider.gd) или экран меню.
## Вперёд — +Z, как у героя в игре. Пылесос стоит там же, где в кампании верхом (TyagaClips.V_RIDE).
class_name RaceVisual
extends Node3D

const HEIGHT := 1.85          # все гонщики одного роста: рука на трубе, таз на сиденье (клипы посчитаны под Пахана)
const VAC_LEN := 1.6          # длина пылесоса соперника из своего файла, м
## Кто ездит: модель, имя на табло, сторона оружия рига, цвет корпуса пылесоса (у Пахана — родной)
const RIDERS := {
	"pahan": {"model": "pahan", "name": "ПАХАН", "wsign": -1.0, "tint": Color(1, 1, 1), "own": true},
	"madk1d": {"model": "madk1d", "name": "MADK1D", "wsign": 1.0, "tint": Color(0.55, 0.75, 1.0)},
	"clipper": {"model": "clipper", "name": "КЛИППЕР", "wsign": 1.0, "tint": Color(0.95, 0.4, 0.35)},
	"hater": {"model": "hater", "name": "ХЕЙТЕР", "wsign": 1.0, "tint": Color(0.7, 0.5, 1.0)},
	"bot": {"model": "bot", "name": "БОТ-812", "wsign": 1.0, "tint": Color(0.55, 0.95, 0.55)},
	"drey": {"model": "drey", "name": "ДРЕЙ", "wsign": 1.0, "tint": Color(1.0, 0.82, 0.35)},
}

var id := "pahan"
var rig: Rig
var unit: Node3D              # пылесос (под героем)
var rock: Node3D              # корпус: дрожь мотора и покачивание
var rock_t := 0.0
var power := 0.4              # 0..1: насколько сильно трясёт мотор
var squash := 0.0             # >0 — присел (приземление), <0 — вытянулся (прыжок)
## Инерция гонщика относительно пылесоса (только вид): поворот тела вокруг таза (рад, оси пылесоса) — в раскрутке
## трюка тело отстаёт, в торможении вращения уходит дальше; tuck — группировка в сальто (0..1), recoil — отдача
## посадки (вниз и вперёд). Задаёт race_rider._process, здесь только плавно применяется.
var lag := Vector3.ZERO
var tuck := 0.0
var recoil := 0.0
const LAG_HIP := Vector3(0.0, 0.78, -0.05)

## Клипы езды для любого скелета Mixamo: базовые позы Пахана + все клипы ТЯГИ-812
static func clips() -> Dictionary:
	var A := Poses.pahan()
	TyagaClips.add_to(A)
	return A

func setup(rider: String, shadows := true) -> void:
	id = rider if RIDERS.has(rider) else "pahan"
	var cfg: Dictionary = RIDERS[id]
	rig = Rig.new()
	add_child(rig)
	rig.setup("res://assets/models/%s.glb" % String(cfg["model"]), HEIGHT, clips(), shadows, float(cfg["wsign"]), "race_" + id)
	unit = Node3D.new()
	unit.position = TyagaClips.V_RIDE
	add_child(unit)
	rock = Node3D.new()
	unit.add_child(rock)
	# у соперника может быть свой пылесос: godot/assets/racing/vac_<гонщик>.glb (промпты — TRIPO_PROMPTS_GAMEPLAY.md).
	# Модели с сайта Tripo смотрят вперёд по +Z; вписываем по длине в габарит ТЯГИ-812. Нет файла — ТЯГА-812 в своём цвете.
	var own_file := "res://assets/racing/vac_%s.glb" % id
	var custom: bool = not bool(cfg.get("own", false)) and ResourceLoader.exists(own_file)
	var m: Node3D = (load(own_file if custom else Tyaga.MODEL) as PackedScene).instantiate()
	if custom:
		var bb := RaceItems._aabb(m)
		var k: float = VAC_LEN / maxf(0.1, maxf(bb.size.x, bb.size.z))
		m.scale = Vector3.ONE * k
		m.position = Vector3(-bb.get_center().x * k, -bb.position.y * k - TyagaClips.V_RIDE.y, -bb.get_center().z * k)
	else:
		m.rotation.y = PI * 0.5
		m.scale = Vector3.ONE * TyagaClips.K
	rock.add_child(m)
	for mi in m.find_children("*", "MeshInstance3D", true, false):
		var g := mi as MeshInstance3D
		g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if not cfg.get("own", false) and not custom and g.mesh != null:
			for si in g.mesh.get_surface_count():
				var src := g.mesh.surface_get_material(si)
				if src is StandardMaterial3D:
					var mat: StandardMaterial3D = src.duplicate()
					mat.albedo_color = mat.albedo_color * (cfg["tint"] as Color)
					g.set_surface_override_material(si, mat)
	rig.play("RideSit", 0.0)

## Vehicle rigs can supply a centre for the full-body rotation and use a
## distinct rider clip for any air-trick mode. The shared pose is the fallback.
func trick_center() -> Vector3:
	return RIDERS[id].get("trick_center", Vector3.UP * 0.8)

func trick_clip(mode: int) -> String:
	return String(RIDERS[id].get("trick_clips", {}).get(mode, "RideJump"))

static func rider_name(rider: String) -> String:
	return String((RIDERS.get(rider, RIDERS["pahan"]) as Dictionary)["name"])

## Корпус живёт: дрожь мотора (три несовпадающие частоты), покачивание на ходу, приседание
func _process(dt: float) -> void:
	if rock == null:
		return
	rock_t += dt
	squash = lerpf(squash, 0.0, 1.0 - exp(-9.0 * dt))
	var jx: float = sin(rock_t * 61.0) * 0.004 * power
	var jy: float = abs(sin(rock_t * 47.0 + 0.7)) * 0.005 * power
	var roll: float = sin(rock_t * 7.0 + 0.4) * 0.025 * power + sin(rock_t * 71.0) * 0.006 * power
	rock.position = Vector3(jx, jy, 0.0)
	rock.rotation = Vector3(sin(rock_t * 9.0) * 0.012 * power, 0.0, roll)
	rock.scale = Vector3(1.0 + 0.1 * squash, 1.0 - 0.16 * squash, 1.0 + 0.1 * squash)
	if rig != null:
		var b := Basis.from_euler(lag + Vector3(0.22 * tuck + 0.16 * recoil, 0.0, 0.0))
		rig.transform = Transform3D(b, LAG_HIP - b * LAG_HIP + Vector3(0.0, -0.09 * tuck - 0.11 * recoil, 0.04 * tuck))
