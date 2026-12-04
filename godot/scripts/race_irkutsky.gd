## Roadside detail for the Irkutsky Trakt course. The race spline and collision
## building remain in RaceTrack. Landmark scenery contains meshes only.
extends Node3D

const DISTRICT := "res://assets/racing/irkutsky/district.glb"
const SKYLINE_SECTION := [Vector2(414,-285), Vector2(785,-468)]

var track: RaceTrack
var steel := StandardMaterial3D.new()
var paint := StandardMaterial3D.new()
var lamp := StandardMaterial3D.new()
var board := StandardMaterial3D.new()
var asphalt := StandardMaterial3D.new()
var cells := {}

func build(course: RaceTrack) -> void:
	track = course
	name = "IrkutskyTrakt"
	var scenery := (load(DISTRICT) as PackedScene).instantiate()
	add_child(scenery)
	var aircraft := scenery.find_child("L410_RA67305",true,false) as Node3D
	if aircraft != null:
		_aircraft_registration(aircraft)
	steel.albedo_color = Color("#67737a")
	steel.metallic = 0.55
	steel.roughness = 0.46
	paint.albedo_color = Color("#e6dfc7")
	paint.roughness = 0.84
	lamp.albedo_color = Color("#fff1c1")
	lamp.emission_enabled = true
	lamp.emission = lamp.albedo_color
	lamp.emission_energy_multiplier = 0.65
	board.albedo_color = Color("#15588b")
	board.roughness = 0.58
	asphalt.albedo_color = Color("#777777")
	asphalt.roughness = 0.92
	var first := track.S[track.nearest_main(_v(SKYLINE_SECTION[0]))]
	var last := track.S[track.nearest_main(_v(SKYLINE_SECTION[1]))]
	_contact_network(first - 55, last + 35)
	_monument()
	_paths_and_planting(first,last)
	_streets()
	_forest_course()
	_service_lane()
	_courtyard_details()
	_drift_course()
	_flush_plants()
	_flush()

static func _v(p: Vector2, height := 0.0) -> Vector3:
	return Vector3(p.x,height,p.y)

func _piece(position: Vector3, basis: Basis, size: Vector3, mat: Material) -> void:
	var cell := Vector2i(floori(position.x/110),floori(position.z/110))
	if not cells.has(cell):
		cells[cell] = {}
	var by_material: Dictionary = cells[cell]
	if not by_material.has(mat):
		by_material[mat] = []
	by_material[mat].append(Transform3D(basis.scaled_local(size),position))

func _line(a: Vector3, b: Vector3, width: float, thickness: float, mat: Material) -> void:
	var dir := b-a
	if dir.length_squared() < 0.0001:
		return
	var xf := Basis(Quaternion(Vector3.UP,dir.normalized()))
	_piece((a+b)*0.5,xf,Vector3(width,dir.length(),thickness),mat)

func _contact_network(first: float, last: float) -> void:
	var previous := PackedVector3Array()
	var offset := 0
	for s in range(roundi(first),roundi(last),29):
		var i := track.at_s(float(s))
		var pos := track.P[i]
		var side := track.T[i].cross(Vector3.UP)
		var heading := Basis(Vector3.UP,atan2(track.T[i].x,track.T[i].z))
		var terminals := PackedVector3Array()
		for sign_value: float in [-1.0,1.0]:
			var foot := pos+side*sign_value*(track.W[i]*0.5+3.0)
			var head := foot+Vector3.UP*7.7
			var light_head := head+side*(-sign_value)*2.12
			_line(foot,head,0.18,0.18,steel)
			_piece(foot+Vector3.UP*0.36,heading,Vector3(0.31,0.72,0.31),steel)
			_line(head-Vector3.UP*0.68,light_head,0.084,0.084,steel)
			_piece(light_head,heading,Vector3(0.82,0.13,0.38),steel)
			_piece(light_head-Vector3.UP*0.079,heading,Vector3(0.62,0.037,0.27),lamp)
			if offset%2==0:
				track.street_light_origins.append(light_head-Vector3.UP*0.15)
			for spread: float in [-0.29,0.29]:
				terminals.append(pos+side*(sign_value*7.55+spread)+Vector3.UP*5.82)
		var anchor := track.W[i]*0.5+3.0
		var hanging := pos+Vector3.UP*6.92
		_line(pos-side*anchor+Vector3.UP*7.36,hanging,0.022,0.022,steel)
		_line(hanging,pos+side*anchor+Vector3.UP*7.36,0.022,0.022,steel)
		for j in terminals.size():
			_line(terminals[j],terminals[j]+Vector3.UP*1.23,0.025,0.025,steel)
			if not previous.is_empty():
				var mid := (terminals[j]+previous[j])*0.5-Vector3.UP*0.16
				_line(terminals[j],mid,0.023,0.023,steel)
				_line(mid,previous[j],0.023,0.023,steel)
		previous = terminals
		offset += 1

func _sign(words: String, p: Vector3, facing: Vector3, size: Vector2) -> void:
	var yaw := atan2(facing.x,facing.z)
	var frame := Basis(Vector3.UP,yaw)
	_piece(p,frame,Vector3(size.x,size.y,0.19),board)
	for x in [-0.34,0.34]:
		var foot: Vector3 = p+frame.x*size.x*x
		_line(Vector3(foot.x,0,foot.z),foot,0.105,0.105,steel)
	var label := Label3D.new()
	label.text = words
	label.font_size = 100
	var font: Font = label.font if label.font != null else ThemeDB.fallback_font
	var rows := words.split("\n")
	var widest := 1.0
	for row in rows:
		widest = maxf(widest, font.get_string_size(row, HORIZONTAL_ALIGNMENT_LEFT, -1.0, label.font_size).x)
	var height := rows.size() * font.get_height(label.font_size)
	label.pixel_size = minf(size.x * 0.88 / widest, size.y * 0.76 / height)
	label.outline_size = 0
	label.double_sided = false
	label.modulate = Color("#faf4de")
	label.position = p+facing*0.106
	label.rotation.y = yaw
	add_child(label)

func _monument() -> void:
	var plane := Vector3(466.56,0,-347.11)
	var i := track.nearest_main(plane)
	var side := track.T[i].cross(Vector3.UP)
	var outward := side*signf((plane-track.P[i]).dot(side))
	var yaw := atan2(track.T[i].x,track.T[i].z)
	var base := Basis(Vector3.UP,yaw)
	_piece(plane-Vector3.UP*0.12,base,Vector3(23,0.24,21),asphalt)
	var plaque := plane-outward*9.5+Vector3.UP*1.1-track.T[i]*7.0
	var face := (-outward-track.T[i]*0.55).normalized()
	_sign("Л-410\nТУРБОЛЁТ",plaque,face,Vector2(2.6,1.03))
	for p in [plane-track.T[i]*11,plane+track.T[i]*11]:
		_piece(p+Vector3.UP*0.059,base,Vector3(20,0.12,0.18),paint)
	for z: float in [-6.0,6.0]:
		var edge := plane+track.T[i]*z+outward*11.4
		var stone: Material = track.mats["barrier"]
		_piece(edge+Vector3.UP*0.24,base,Vector3(0.52,0.48,4.6),stone)
		_piece(edge+Vector3.UP*0.50,base,Vector3(0.58,0.13,4.78),steel)
		_piece(edge+outward*1.35+Vector3.UP*0.16,base,Vector3(0.53,0.34,0.53),steel)
	_road_sign(Vector2(650,-407),1.0,"ИРКУТСКИЙ ТРАКТ  ↑\nБОР  ↗",Vector2(4.7,1.52))

func _aircraft_registration(aircraft: Node3D) -> void:
	for side: float in [-1.0,1.0]:
		var label := Label3D.new()
		label.text = "RA-67305"
		label.font_size = 100
		label.pixel_size = 0.0039
		label.outline_size = 0
		label.modulate = Color("#693b3f")
		label.shaded = true
		label.double_sided = false
		label.position = Vector3(3.43,1.52,side*1.04)
		label.rotation.y = 0.0 if side>0.0 else PI
		aircraft.add_child(label)

func _paths_and_planting(first: float, last: float) -> void:
	var concrete := track.mats["barrier"].duplicate() as StandardMaterial3D
	concrete.albedo_color = Color("#a8a9a0")
	concrete.uv1_world_triplanar = true
	var rng := RandomNumberGenerator.new()
	rng.seed = 194216
	for side: float in [-1.0,1.0]:
		for s in range(roundi(first),roundi(last),8):
			var i := track.at_s(float(s))
			var right := track.T[i].cross(Vector3.UP)*side
			var foot := track.P[i]+right*(track.W[i]*0.5+4.0)
			var xf := Basis(Vector3.UP,atan2(track.T[i].x,track.T[i].z))
			_piece(foot+Vector3.UP*0.012,xf,Vector3(2.45,0.14,7.99),concrete)
			if s%24<8:
				_piece(foot-right*2.02+Vector3.UP*0.39,xf,Vector3(0.13,0.8,0.18),steel)
		for s in range(roundi(first),roundi(last)+385,6):
			var i := track.at_s(float(s))
			var right := track.T[i].cross(Vector3.UP)*side
			for k in 3:
				var p := track.P[i]+right*(track.W[i]*0.5+rng.randf_range(6.6,15.2))
				p += track.T[i]*rng.randf_range(-2.2,2.2)
				if p.distance_to(Vector3(466.56,0,-347.11)) < 14.5 or not _off_course(p,1.8):
					continue
				var bush := k==0 and s%18<6
				var mesh_key := "shrub" if bush else "grass"
				var region := Vector2i(floori(p.x/74),floori(p.z/74))
				if not planting.has(region):
					planting[region] = {"grass": [],"shrub":[]}
				var basis := Basis(Vector3.UP,rng.randf()*TAU)
				var size := rng.randf_range(1.6,3.8) if bush else rng.randf_range(1.4,2.8)
				planting[region][mesh_key].append(Transform3D(basis.scaled_local(Vector3.ONE*size),p))

var planting := {}

func _flush_plants() -> void:
	for kind in ["grass","shrub"]:
		var mesh := load("res://assets/racing/depot/%s.obj" % kind) as Mesh
		var material := StandardMaterial3D.new()
		material.albedo_texture = load("res://assets/racing/depot/" + ("grass_medium_01.webp" if kind=="grass" else "shrub_02.webp"))
		material.albedo_color = Color("#cbd0a1")
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		material.alpha_scissor_threshold = 0.35
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
		for row: Dictionary in planting.values():
			var parts: Array = row[kind]
			if parts.is_empty():
				continue
			var batch := MultiMesh.new()
			batch.transform_format = MultiMesh.TRANSFORM_3D
			batch.mesh = mesh
			batch.instance_count = parts.size()
			for i in parts.size():
				batch.set_instance_transform(i,parts[i])
			var item := MultiMeshInstance3D.new()
			item.multimesh = batch
			item.material_override = material
			item.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			item.visibility_range_end = 105.0
			add_child(item)
	planting.clear()

func _off_course(p: Vector3, margin: float) -> bool:
	var i := track.nearest_main(p)
	if Vector2(p.x-track.P[i].x,p.z-track.P[i].z).length() < track.W[i]*0.5+RaceTrack.SHOULDER+margin:
		return false
	var j := track.nearest_short(p)
	return Vector2(p.x-track.SP[j].x,p.z-track.SP[j].z).length() > track.short_w*0.5+RaceTrack.SHOULDER+margin

func _roadside(at: Vector2, side: float, setback: float) -> Transform3D:
	var i := track.nearest_main(_v(at))
	var heading := track.T[i]
	var out := heading.cross(Vector3.UP)*side
	var point := track.P[i]+out*(track.W[i]*0.5+RaceTrack.SHOULDER+setback)
	return Transform3D(Basis(Vector3.UP,atan2(-out.x,-out.z)),point)

func _road_sign(at: Vector2, side: float, words: String, size: Vector2) -> void:
	var local := _roadside(at,side,size.x*0.42+1.0)
	var i := track.nearest_main(_v(at))
	_sign(words,local.origin+Vector3.UP*(2.5+size.y*0.26),-track.T[i],size)

func _streets() -> void:
	var concrete := track.mats["barrier"].duplicate() as StandardMaterial3D
	concrete.albedo_color = Color("#b2b4a9")
	concrete.uv1_world_triplanar = true
	var timber := StandardMaterial3D.new()
	timber.albedo_color = Color("#966343")
	var shelter_glass := StandardMaterial3D.new()
	shelter_glass.albedo_color = Color("#739a9f")
	shelter_glass.roughness = 0.30
	shelter_glass.metallic = 0.40
	for location in [Vector2(504,-335),Vector2(748,-455),Vector2(528,-253)]:
		var frame := _roadside(location,1.0,4.6)
		var b := frame.basis
		_piece(frame*Vector3(0,0.07,0.05),b,Vector3(8.7,0.16,4.2),concrete)
		_piece(frame*Vector3(0,2.77,-0.01),b,Vector3(6.6,0.18,2.03),board)
		_piece(frame*Vector3(0,2.64,0.78),b,Vector3(6.6,0.15,0.18),paint)
		for x: float in [-3.02,0.0,3.02]:
			_piece(frame*Vector3(x,1.29,-0.84),b,Vector3(0.13,2.59,0.14),steel)
		for x: float in [-1.52,1.52]:
			_piece(frame*Vector3(x,1.58,-0.84),b,Vector3(2.94,1.81,0.075),shelter_glass)
		_piece(frame*Vector3(-0.88,0.58,-0.41),b,Vector3(3.42,0.13,0.63),timber)
		_piece(frame*Vector3(-0.88,1.02,-0.64),b,Vector3(3.42,0.29,0.09),timber)
		for x: float in [-2.26,0.45]:
			_piece(frame*Vector3(x,0.25,-0.45),b,Vector3(0.14,0.49,0.48),steel)
		_piece(frame*Vector3(3.83,0.40,0.22),b,Vector3(0.61,0.80,0.65),steel)
		_label_at("ИРКУТСКИЙ ТРАКТ",frame*Vector3(0,2.67,0.90),b.z,0.35)
	# Courtyard frontage. The signs use the project's established parody names.
	for row in [[Vector2(568,-260),-1.0,"ПЫЛЬЧЕ!",Color("#dba83b")],
				[Vector2(492,-227),1.0,"ПЫЛЁРОЧКА",Color("#a63b45")],
				[Vector2(363,-194),-1.0,"ПОЧТА ПЫЛИ",Color("#1a568c")]]:
		var frame := _roadside(row[0],float(row[1]),8.0)
		var fascia := StandardMaterial3D.new()
		fascia.albedo_color = row[3]
		_piece(frame*Vector3(0,1.92,-2.4),frame.basis,Vector3(12.4,3.84,4.8),concrete)
		_piece(frame*Vector3(0,3.90,-2.4),frame.basis,Vector3(12.74,0.14,5.08),steel)
		_piece(frame*Vector3(0,3.10,0.2),frame.basis,Vector3(12.40,0.62,0.48),fascia)
		for k in range(-2,3):
			_piece(frame*Vector3(k*2.35,1.44,0.026),frame.basis,Vector3(2.01,2.14,0.12),shelter_glass)
			_piece(frame*Vector3(k*2.35,1.63,0.10),frame.basis,Vector3(2.02,0.067,0.044),steel)
		_piece(frame*Vector3(0,0.076,0.87),frame.basis,Vector3(13.2,0.16,2.21),concrete)
		_label_at(row[2],frame*Vector3(0,3.13,0.466),frame.basis.z,0.55)
		track.street_light_origins.append(frame*Vector3(0,3.53,0.58))
	for location in [Vector2(410,-203),Vector2(625,-240)]:
		var frame := _roadside(location,-1.0,6.8)
		for k in 6:
			var x := (k-2.5)*1.76
			_piece(frame*Vector3(x,0.45,0),frame.basis,Vector3(0.09,0.9,0.12),steel)
		for y: float in [0.26,0.81]:
			_piece(frame*Vector3(0,y,0),frame.basis,Vector3(10.5,0.09,0.08),steel)
	_road_sign(Vector2(545,-352),-1.0,"РЕМОНТ   ↗",Vector2(3.35,1.02))
	_road_sign(Vector2(745,-225),1.0,"ДВОРЫ   ↑",Vector2(3.4,1.02))
	_zebra(Vector2(521,-250))
	_zebra(Vector2(370,-194))

func _label_at(words: String, p: Vector3, direction: Vector3, height: float) -> void:
	var text := Label3D.new()
	text.text = words
	text.font_size = 100
	text.pixel_size = height/100.0
	text.outline_size = 0
	text.double_sided = false
	text.modulate = Color("#fcf1d4")
	text.position = p
	text.rotation.y = atan2(direction.x,direction.z)
	add_child(text)

func _zebra(location: Vector2) -> void:
	var index := track.nearest_main(_v(location))
	var tangent := track.T[index]
	var right := tangent.cross(Vector3.UP)
	var frame := Basis(Vector3.UP,atan2(tangent.x,tangent.z))
	for k in range(-4,5):
		_piece(track.P[index]+right*(float(k)*0.92)+Vector3.UP*0.022,frame,Vector3(0.61,0.014,2.16),paint)
	var traffic_light := _roadside(location,-1.0,0.96)
	_piece(traffic_light*Vector3(0,1.65,0),traffic_light.basis,Vector3(0.11,3.3,0.11),steel)
	_piece(traffic_light*Vector3(0,3.22,0),traffic_light.basis,Vector3(0.37,0.93,0.27),steel)
	var active := StandardMaterial3D.new()
	active.albedo_color = Color("#8dd6a7")
	active.emission_enabled = true
	active.emission = active.albedo_color
	active.emission_energy_multiplier = 1.45
	_piece(traffic_light*Vector3(0,2.93,0.149),traffic_light.basis,Vector3(0.21,0.19,0.015),active)
	for y in [3.23,3.49]:
		_piece(traffic_light*Vector3(0,y,0.15),traffic_light.basis,Vector3(0.21,0.20,0.03),board)

func _drift_course() -> void:
	var warm := StandardMaterial3D.new()
	warm.albedo_color = Color("#b9573e")
	warm.roughness = 0.81
	var cream := StandardMaterial3D.new()
	cream.albedo_color = Color("#e6d3ad")
	cream.roughness = 0.78
	var first := track.S[track.nearest_main(_v(Vector2(433,-214)))]
	var last := track.S[track.nearest_main(_v(Vector2(270,-240)))]
	var span := fposmod(last-first,track.L)
	# The outside of each arc is striped; the opposite side takes over at the transition.
	for step in range(0, floori(span), 2):
		var s := first+float(step)
		var i := track.at_s(s)
		var t := track.T[i]
		var previous := track.T[track.at_s(s-5.0)]
		var next := track.T[track.at_s(s+5.0)]
		var curve := previous.cross(next).y
		if absf(curve)<0.075:
			continue
		var outside := signf(curve)
		var edge := track.P[i]+t.cross(Vector3.UP)*outside*(track.W[i]*0.5+0.25)
		_piece(edge+Vector3.UP*0.042,Basis(Vector3.UP,atan2(t.x,t.z)),Vector3(0.35,0.055,1.56),
			warm if step%4==0 else cream)
	for at: Vector2 in [Vector2(420,-207),Vector2(347,-177),Vector2(270,-194)]:
		var i := track.nearest_main(_v(at))
		var t := track.T[i]
		var s := track.S[i]
		var curve := track.T[track.at_s(s-5.0)].cross(track.T[track.at_s(s+8.0)]).y
		var outer := 1.0 if curve>=0.0 else -1.0
		var arrow := "‹‹‹" if outer>0.0 else "›››"
		_road_sign(at,outer,arrow,Vector2(2.5,0.68))
	_road_sign(Vector2(451,-219),-1.0,"ДВОРОВАЯ СВЯЗКА",Vector2(4.8,0.82))
	_road_sign(Vector2(341,-250),1.0,"ТРАМПЛИН  ↑",Vector2(3.9,0.78))

func _forest_course() -> void:
	_road_sign(Vector2(890,-376),1.0,"СЕРВИСНЫЙ ПРОЕЗД  ↗\nОСНОВНОЙ МАРШРУТ  ↖",Vector2(5.9,1.75))
	_road_sign(Vector2(909,-314),-1.0,"ВИРАЖ   ↱",Vector2(3.35,1.02))
	for p in [Vector2(870,-473),Vector2(925,-282),Vector2(878,-214),Vector2(805,-252)]:
		var index := track.nearest_main(_v(p))
		for d in [0.0,5.5,11.0]:
			var i := track.at_s(track.S[index]+d)
			var tangent := track.T[i]
			var edge := track.P[i]-tangent.cross(Vector3.UP)*(track.W[i]*0.5+2.35)
			if not _off_course(edge,0.45):
				continue
			_sign("›››" if track.turn_ahead(track.S[i],14.0)>0.42 else "››",edge+Vector3.UP*0.93,-tangent,Vector2(2.28,0.62))
	_raised_verges()

func _service_lane() -> void:
	var mint := StandardMaterial3D.new()
	mint.albedo_color = Color("#58b8a5")
	mint.emission_enabled = true
	mint.emission = mint.albedo_color
	mint.emission_energy_multiplier = 0.29
	mint.roughness = 0.82
	for distance in range(8,roundi(track.SL)-7,4):
		var i := track.short_point(float(distance))
		var p := track.SP[i]
		var tangent := track.ST[i]
		var cross := tangent.cross(Vector3.UP)
		var normal := cross.cross(tangent).normalized()
		var frame := Basis(-cross,normal,tangent)
		for side: float in [-1,1]:
			var edge := p+cross*side*2.54
			_piece(edge+Vector3.UP*0.025,frame,Vector3(0.15,0.023,1.55),mint)
			if distance%12==8 and _off_course(p+cross*side*5.25,0.25):
				var post := p+cross*side*5.25
				_piece(post+Vector3.UP*0.56,frame,Vector3(0.16,1.12,0.17),steel)
				_piece(post+Vector3.UP*1.04,frame,Vector3(0.21,0.16,0.21),mint)
	for distance in [18.0,track.SL-15.0]:
		var j := track.short_point(distance)
		var p := track.SP[j]
		var f := track.ST[j]
		var cross := f.cross(Vector3.UP)
		var frame := Basis(Vector3.UP,atan2(f.x,f.z))
		for s: float in [-1,1]:
			_piece(p+cross*s*5.55+Vector3.UP*2.62,frame,Vector3(0.15,5.25,0.17),steel)
			_piece(p+cross*s*5.55+Vector3.UP*3.35,frame,Vector3(0.21,0.38,0.22),mint)
		_piece(p+Vector3.UP*5.23,frame,Vector3(11.45,0.16,0.26),steel)
		_piece(p+Vector3.UP*5.18,frame,Vector3(3.50,0.67,0.29),board)
		_label_at("СЕРВИС" if distance==18.0 else "ВЫЕЗД",p+Vector3.UP*5.17-f*0.17,-f,0.46)
		track.street_light_origins.append(p+Vector3.UP*4.68)

func _courtyard_details() -> void:
	var concrete: Material = track.mats["barrier"]
	var roof := StandardMaterial3D.new()
	roof.albedo_color=Color("#35483f")
	roof.roughness=0.76
	# Parking lines share the transforms used by the collision proxies and Blender.
	for row in track.data["parking"]:
		var x := float(row[0])
		var z := float(row[1])
		var frame := Basis(Vector3.UP,deg_to_rad(float(row[2])))
		var p := Vector3(x,-0.032,z)
		_piece(p,frame,Vector3(5.37,0.075,2.50),asphalt)
		for side: float in [-1,1]:
			_piece(p+frame.z*1.17+Vector3.UP*0.048,frame,Vector3(4.86,0.012,0.065),paint)
	# Play court between the courtyards, with an open, low boundary and two frames.
	var court := _roadside(Vector2(492,-225),-1.0,19.5)
	var frame := court.basis
	_piece(court*Vector3(0,0.015,-2.0),frame,Vector3(14.8,0.074,9.8),roof)
	for x: float in [-5.7,-1.9,1.9,5.7]:
		for z: float in [-6.6,2.6]:
			_piece(court*Vector3(x,0.64,z),frame,Vector3(0.12,1.28,0.12),steel)
	for z: float in [-6.6,2.6]:
		_piece(court*Vector3(0,1.15,z),frame,Vector3(14.74,0.072,0.11),steel)
	var play := track.mats["cone"] as StandardMaterial3D
	for x: float in [-2.7,2.7]:
		for z: float in [-1.4,1.0]:
			_line(court*Vector3(x,0,z),court*Vector3(x,3.0,-0.21),0.11,0.11,play)
	_piece(court*Vector3(0,3,-0.21),frame,Vector3(5.55,0.12,0.15),play)
	for x: float in [-1.3,1.3]:
		_line(court*Vector3(x-0.18,0.57,-0.21),court*Vector3(x-0.18,2.95,-0.21),0.026,0.026,steel)
		_line(court*Vector3(x+0.18,0.57,-0.21),court*Vector3(x+0.18,2.95,-0.21),0.026,0.026,steel)
		_piece(court*Vector3(x,0.53,-0.21),frame,Vector3(0.59,0.095,0.35),paint)
	# The repair zone gets a site cabin and stacked trays behind the safety rail.
	var works := _roadside(Vector2(577,-367),1.0,9.8)
	for x in range(-3,4):
		_piece(works*Vector3(x*1.24,0.32,-1.0),works.basis,Vector3(1.09,0.59,1.28),concrete)
	_piece(works*Vector3(-1.0,1.41,-5.7),works.basis,Vector3(7.7,2.82,3.3),roof)
	_piece(works*Vector3(-1.0,2.91,-5.7),works.basis,Vector3(7.95,0.18,3.44),steel)
	_piece(works*Vector3(1.41,1.1,-3.99),works.basis,Vector3(0.88,2.21,0.084),steel)
	_label_at("РЕМОНТ",works*Vector3(-1.87,1.89,-3.99),works.basis.z,0.58)
	_neighborhood_verges(concrete,roof)

func _neighborhood_verges(concrete: Material, roof: Material) -> void:
	var road_s := track.S[track.nearest_main(Vector3(665,0,-215))]
	var end_s := track.S[track.nearest_main(Vector3(339,0,-190))]
	var wood := StandardMaterial3D.new()
	wood.albedo_color=Color("#9a7550")
	var dark := StandardMaterial3D.new()
	dark.albedo_color=Color("#635149")
	dark.roughness=0.76
	var first_s := roundi(road_s)
	for s in range(first_s,roundi(end_s),7):
		var furniture_index := roundi((s-first_s)/7.0)
		var i := track.at_s(float(s))
		var tangent := track.T[i]
		var side := tangent.cross(Vector3.UP)
		var heading := Basis(Vector3.UP,atan2(tangent.x,tangent.z))
		for sign_value: float in [-1,1]:
			var edge := track.P[i]+side*sign_value*(track.W[i]*0.5+4.4)
			if not _off_course(edge,1.86):
				continue
			_piece(edge+Vector3.UP*0.021,heading,Vector3(2.03,0.14,6.94),concrete)
			if furniture_index%5==0:
				var seat := edge+side*sign_value*1.52
				_piece(seat+Vector3.UP*0.56,heading,Vector3(0.52,0.14,2.1),wood)
				_piece(seat+side*sign_value*0.24+Vector3.UP*0.92,heading,Vector3(0.10,0.30,2.1),wood)
				for k: float in [-0.72,0.72]:
					_piece(seat+tangent*k+Vector3.UP*0.24,heading,Vector3(0.41,0.48,0.14),steel)
			if furniture_index%4==0:
				var pole := edge+side*sign_value*1.7
				var head := pole+Vector3.UP*5.45-side*sign_value*0.95
				_line(pole,pole+Vector3.UP*5.24,0.11,0.11,steel)
				_line(pole+Vector3.UP*5.1,head,0.065,0.065,steel)
				_piece(head,heading,Vector3(0.34,0.10,0.54),lamp)
				track.street_light_origins.append(head-Vector3.UP*0.14)
			if furniture_index%4==2:
				var plant_point := edge+side*sign_value*2.7
				var region := Vector2i(floori(plant_point.x/74),floori(plant_point.z/74))
				if not planting.has(region):
					planting[region] = {"grass":[],"shrub":[]}
				planting[region]["shrub"].append(Transform3D(heading.scaled_local(Vector3.ONE*2.35),plant_point))
	for site in [Vector2(459,-223),Vector2(396,-201)]:
		var frame := _roadside(site,-1.0,12.5)
		var safe := true
		for px: float in [-9.0,9.0]:
			for pz: float in [-6.4,0.5]:
				safe = safe and _off_course(frame*Vector3(px,0,pz),1.0)
		if not safe:
			continue
		_piece(frame*Vector3(0,0.035,-2.16),frame.basis,Vector3(19.2,0.09,9.1),asphalt)
		for j in 5:
			var x := (j-2.0)*3.45
			_piece(frame*Vector3(x,1.36,-2.93),frame.basis,Vector3(3.43,2.73,5.86),concrete)
			_piece(frame*Vector3(x,2.78,-2.86),frame.basis,Vector3(3.63,0.14,6.21),roof)
			_piece(frame*Vector3(x,1.15,0.041),frame.basis,Vector3(2.72,2.30,0.11),dark)
			for k in range(-4,5):
				_piece(frame*Vector3(x+k*0.28,1.16,0.12),frame.basis,Vector3(0.026,2.17,0.05),steel)
			_piece(frame*Vector3(x+0.16,1.10,0.158),frame.basis,Vector3(0.18,0.07,0.08),paint)
		_label_at("ГАРАЖНЫЙ РЯД",frame*Vector3(0,2.53,0.07),frame.basis.z,0.32)

# Grade the shoulders down to the surrounding terrain under the banked forest road.
func _raised_verges() -> void:
	var material := track.mats["shoulder"] as StandardMaterial3D
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(track.P.size()-1):
		var a := track.P[i]
		var b := track.P[i+1]
		if maxf(a.y,b.y) < 0.065:
			continue
		for side: float in [-1.0,1.0]:
			var i_side := track.T[i].cross(Vector3.UP)*side
			var j_side := track.T[i+1].cross(Vector3.UP)*side
			var p := a+i_side*(track.W[i]*0.5+1.54)
			var q := b+j_side*(track.W[i+1]*0.5+1.54)
			var outer_a := p+i_side*(0.6+a.y*2.6)
			var outer_b := q+j_side*(0.6+b.y*2.6)
			outer_a.y = -0.07
			outer_b.y = -0.07
			var verts := [outer_a,p,outer_b,q] if side<0.0 else [p,outer_a,q,outer_b]
			for k in [0,3,1,0,2,3]:
				var v: Vector3 = verts[k]
				st.set_uv(Vector2(v.x,v.z)*0.7)
				st.add_vertex(v)
	st.generate_normals()
	st.generate_tangents()
	var mesh := MeshInstance3D.new()
	mesh.mesh = st.commit()
	mesh.material_override = material
	add_child(mesh)

func _flush() -> void:
	var cube := BoxMesh.new()
	cube.size = Vector3.ONE
	for by_material: Dictionary in cells.values():
		for mat: Material in by_material:
			var parts: Array = by_material[mat]
			var batch := MultiMesh.new()
			batch.transform_format = MultiMesh.TRANSFORM_3D
			batch.mesh = cube
			batch.instance_count = parts.size()
			for i in parts.size():
				batch.set_instance_transform(i,parts[i])
			var item := MultiMeshInstance3D.new()
			item.multimesh = batch
			item.material_override = mat
			add_child(item)
	cells.clear()
