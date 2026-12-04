## Local world-space prompt. The centerline determines where it can be drawn,
## and the direction follows the legal branch to the next required gate.
extends MeshInstance3D

var race: Race
var opacity := 0.0
var finish := StandardMaterial3D.new()
var initialized := false
var shown_branch := false

func setup(session: Race) -> void:
	race = session
	name = "TrackRecoveryArrow"
	finish.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	finish.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	finish.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	finish.cull_mode = BaseMaterial3D.CULL_DISABLED
	material_override = finish
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var pen := SurfaceTool.new()
	pen.begin(Mesh.PRIMITIVE_TRIANGLES)
	for p in [Vector2(-0.49,-1.70),Vector2(-0.49,0.12),Vector2(0.49,0.12),
			Vector2(-0.49,-1.70),Vector2(0.49,0.12),Vector2(0.49,-1.70),
			Vector2(-1.28,-0.05),Vector2(0,1.66),Vector2(1.28,-0.05)]:
		pen.add_vertex(Vector3(p.x,0.0,p.y))
	mesh = pen.commit()
	visible = false

func missed_gate(rider: RaceRider) -> bool:
	if not rider.get_meta("armed",false) or rider.next_gate==0 or rider.on_short:
		return false
	var track := race.track
	var gate_s := float(track.gates[rider.next_gate]["s"])
	var behind := fposmod(rider.s-gate_s,track.L)
	return behind>8.0 and behind<minf(125.0,track.L*0.25)

func _physics_process(dt: float) -> void:
	var me := race.local
	if me==null or me.finished or race.paused or race.state!="race" or not me.proj.has("distance"):
		visible = false
		opacity = 0.0
		initialized = false
		return
	var track := race.track
	var off := float(me.proj["distance"]) > me.half+RaceTrack.SHOULDER+1.35
	var wrong := me.wrong_t > 0.62
	var missed := missed_gate(me)
	# обрушение главной дороги (race_event_collapse.gd): в тупике — стрелка назад к развилке, на подъезде — на въезд в срезку
	var ev = race.track_events
	var dead: bool = ev != null and ev.dead_end(me)
	var cue: Array = ev.fork_cue(me) if ev != null else []
	missed = missed or dead
	opacity = move_toward(opacity,0.86 if wrong or off or missed or not cue.is_empty() else 0.0,dt*3.4)
	visible = opacity>0.015
	if not visible:
		initialized = false
		return
	var motion := me.get_real_velocity()
	var current: Vector3 = me.proj["tan"]
	var ahead := -8.7 if motion.dot(current)<-2.0 else 8.3
	var location: Vector3
	var tangent: Vector3
	var half: float
	if not cue.is_empty():
		location = cue[0]
		tangent = cue[1]
		half = track.short_w*0.5
	elif me.on_short:
		var j := track.short_point(clampf(float(me.proj["ss"])+ahead,2.0,track.SL-2.0))
		location = track.SP[j]
		tangent = track.ST[j]
		half = track.short_w*0.5
	else:
		var j := track.at_s(me.s+ahead)
		location = track.P[j]
		tangent = (track.P[(j+1)%track.P.size()]-track.P[posmod(j-1,track.P.size())]).normalized()
		half = track.W[j]*0.5
	# Offset within the driveable lane to keep the cue clear of the rider in chase view.
	location += tangent.cross(Vector3.UP).normalized()*minf(2.15,half*0.44)
	var ray := PhysicsRayQueryParameters3D.create(location+Vector3.UP*5.5,location-Vector3.UP*2.7,1)
	var floor_hit := get_world_3d().direct_space_state.intersect_ray(ray)
	if floor_hit.is_empty() or (floor_hit["normal"] as Vector3).y<0.7:
		visible = false
		return
	var normal: Vector3 = floor_hit["normal"]
	var forward := tangent.slide(normal).normalized()
	if missed:
		forward = -forward
	var right := normal.cross(forward).normalized()
	var desired := Basis(right,normal,forward)
	var next: Vector3 = (floor_hit["position"] as Vector3)+normal*0.077
	if not initialized or shown_branch!=me.on_short or position.distance_squared_to(next)>105.0 or not cue.is_empty():
		transform = Transform3D(desired,next)
		initialized = true
	else:
		var weight := 1.0-exp(-dt*12.0)
		basis = basis.slerp(desired,weight).orthonormalized()
		position = position.lerp(next,weight)
	shown_branch = me.on_short
	finish.albedo_color = Color(0.40,0.97,0.88,opacity*(0.89+0.11*sin(float(Time.get_ticks_msec())*0.008)))
	finish.emission_enabled = true
	finish.emission = Color(0.31,0.76,0.67)
	finish.emission_energy_multiplier = 0.44
