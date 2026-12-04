## Event props use the authored glTF axes (+Z nose, +Y up) in metres.
class_name RaceVehicleLook

const EVENT_ASSETS := "res://assets/racing/irkutsky/events/"
static var models := {}
static var vclass_black: StandardMaterial3D

static func instance(path: String) -> Node3D:
	if not models.has(path):
		if not ResourceLoader.exists(path):
			return Node3D.new()
		models[path] = load(path) as PackedScene
	return (models[path] as PackedScene).instantiate() as Node3D

static func spawn(cfg: Dictionary, parent: Node3D) -> Node3D:
	var holder := instance("res://assets/racing/%s.glb" % cfg["model"])
	parent.add_child(holder)
	if cfg["model"] == "mercedes_v_class":
		_apply_vclass_paint(holder)
	return holder

static func _apply_vclass_paint(holder: Node3D) -> void:
	for body: MeshInstance3D in holder.find_children("*", "MeshInstance3D", true, false):
		for surface in body.mesh.get_surface_count():
			var original := body.mesh.surface_get_material(surface) as StandardMaterial3D
			if original == null or original.resource_name != "Petrol blue metallic":
				continue
			if vclass_black == null:
				vclass_black = original.duplicate() as StandardMaterial3D
				vclass_black.albedo_color = Color("#181c22")
				vclass_black.metallic = 0.41
				vclass_black.roughness = 0.24
				vclass_black.clearcoat_enabled = true
				vclass_black.clearcoat = 0.40
				vclass_black.clearcoat_roughness = 0.22
			body.set_surface_override_material(surface, vclass_black)

static func wheels(holder: Node3D) -> Array[Node]:
	return holder.find_children("Wheel_*", "Node3D", true, false)

static func spin(rollers: Array[Node], distance: float, radius: float) -> void:
	for roller: Node3D in rollers:
		roller.rotation.x = fposmod(distance / radius, TAU)
