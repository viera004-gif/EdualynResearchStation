extends Node3D

const Dispatch := preload("res://scripts/control_core/dispatch_model.gd")
const Walker := preload("res://scripts/player/first_person.gd")
const STAGING := Vector3(0, .92, -.16)
const JUNCTION := Vector3(0, .92, -1.22)
const LANES := {"left": -1.72, "right": 1.72}
const NAMES := {"origin": "Origin", "service_class": "Service class", "north": "North", "south": "South",
	"distribution": "Distribution", "monitoring": "Monitoring"}

class Fixture extends Area3D:
	var floor_scene: Node
	var identity: String
	var caption: String

	func prompt() -> String:
		return floor_scene.words(caption)

	func interact(_player: Node) -> void:
		floor_scene.operate(identity)

@export_enum("deck_a", "deck_b", "deck_c", "deck_d") var layout := "deck_a"
var model: Dispatch
var player: CharacterBody3D
var fixtures := {}
var palette := {}
var plates := {}
var health := {}
var receipt_panels := {}
var queue_slots: Array[MeshInstance3D] = []
var route_lights := {}
var origin_stamp: MeshInstance3D
var service_stamp: MeshInstance3D
var carrier: Node3D
var carrier_tag: Label3D
var queue_label: Label3D
var authority_label: Label3D
var vane: MeshInstance3D
var handle: MeshInstance3D
var result_label: Label3D
var handover_cue: AudioStreamPlayer3D
var prompt_label: Label
var completion: Label
var retained_offset := 0
var displayed_history: Dictionary = {}
var trace_path := ""

func _select_layout() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--cc01-layout=") and Dispatch.LAYOUTS.has(arg.get_slice("=", 1)):
			layout = arg.get_slice("=", 1)

func _ready() -> void:
	_select_layout()
	model = Dispatch.new(layout, Crypto.new().generate_random_bytes(12).hex_encode())
	if "--cc01-record-trace" in OS.get_cmdline_user_args():
		var folder := "res://.cache/cc01_phase1"
		if DirAccess.make_dir_recursive_absolute(folder) == OK:
			trace_path = "%s/manual_%s_%s.json" % [folder, layout, model.run_id]
	_build_palette()
	_build_room()
	_build_input()
	_build_hud()
	_build_audio()
	player = Walker.new()
	player.position = Vector3(0, .05, 3.65)
	add_child(player)
	_present_authority()
	_present_carrier()

func _process(_delta: float) -> void:
	var target = player.target()
	var caption := words("Click to look") if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED else ""
	if caption.is_empty() and target != null:
		caption = "F  " + target.prompt()
	if prompt_label.text != caption:
		prompt_label.text = caption

func operate(id: String) -> void:
	match id:
		"left", "right":
			model.choose(id)
			handle.rotation.z = .52 if model.diverter == "left" else -.52
		"release":
			_dispatch()
		"receipt":
			if model.receipts.size() > 1:
				retained_offset = retained_offset % (model.receipts.size() - 1) + 1
				_show_receipts()
				_inspect_receipt(_history_receipt())
		"latest_receipt":
			if not model.receipts.is_empty():
				_inspect_receipt(model.receipts.back())
		_:
			var evidence := model.state()
			var displayed: String = authority_label.text if id == "authority" else carrier_tag.text if id == "carrier" else plates[id.trim_prefix("receiver_")].text
			model.record("cue_inspected", {"cue_id": id, "authority": evidence.authority,
				"carrier": evidence.carrier, "mapping": evidence.mapping, "displayed_text": displayed,
				"vane_angle": vane.rotation.z, "phase": evidence.phase})

func _dispatch() -> void:
	var frozen := model.release()
	if frozen.is_empty():
		return
	fixtures.carrier.collision_layer = 0
	var lane: String = frozen.lane
	var x: float = LANES[lane]
	var receiver := Vector3(x, STAGING.y, -3.29)
	var turnout := Vector3(x, STAGING.y, -2.08)
	var outer := signf(x) * 2.69
	caption(result_label, "IN TRANSIT")
	route_lights[lane].material_override = palette.transit
	await _move([JUNCTION, turnout, receiver], [.32, .48, .36])
	var receipt := model.arrive()
	retained_offset = 0
	_show_receipts()
	if receipt.outcome == "returned":
		_present_refusal(receipt)
		route_lights[lane].material_override = palette.returning
		await get_tree().create_timer(.42).timeout
		await _move([Vector3(outer, STAGING.y, -3.29), Vector3(outer, STAGING.y, STAGING.z), STAGING],
			[.34, .82, .46])
		model.finish_return()
		caption(result_label, "READY FOR RETRY")
	else:
		caption(result_label, "%s RECEIVED %s", [lane, frozen.carrier.id])
		route_lights[lane].material_override = palette.online
		carrier.hide()
		if model.phase == "handover":
			await _handover()
	_present_carrier()

func _present_refusal(_receipt: Dictionary) -> void:
	caption(result_label, "RETURNING TO STAGING")

func _handover() -> void:
	for slot in queue_slots:
		slot.hide()
	caption(result_label, "RELEASE HELD")
	caption(authority_label, "HANDOVER  /  ORIGIN → SERVICE CLASS")
	model.record("cue_presented", {"cue_id": "handover_notice", "release_held": true})
	var sweep := create_tween()
	sweep.tween_property(vane, "rotation:z", -.55, .76)
	await sweep.finished
	model.handover()
	_present_authority()
	_show_receipts()
	handover_cue.play()
	model.record("cue_presented", {"cue_id": "handover_chime"})
	caption(result_label, "HANDOVER COMPLETE")

func _present_authority() -> void:
	caption(authority_label, "AUTHORITY  /  %s", [model.authority + "_banner"])
	for lane in LANES:
		var condition: String = Dispatch.MAPPINGS[model.authority][lane]
		caption(plates[lane], "%s  /  ONLINE\n%s: %s", ["receiver_" + lane, model.authority, condition])
		model.record("cue_presented", {"cue_id": "receiver_" + lane, "authority": model.authority,
			"condition": condition, "receiver_online": true})
	model.record("cue_presented", {"cue_id": "authority", "authority": model.authority, "vane_angle": vane.rotation.z})

func _present_carrier() -> void:
	var state := model.state()
	caption(queue_label, "MANIFEST %d  /  %d REMAINING", [state.manifest, state.remaining])
	for i in range(queue_slots.size()):
		queue_slots[i].visible = i < state.remaining
	carrier.visible = not state.carrier.is_empty()
	fixtures.carrier.collision_layer = 2 if carrier.visible else 0
	if state.completed:
		caption(completion, "HANDOVER BACKLOG CLEARED  ·  BOTH RECEIVERS IN SERVICE")
		_flush_trace()
		return
	var item: Dictionary = state.carrier
	if item.is_empty():
		return
	carrier.position = STAGING
	caption(carrier_tag, "%s\n%s\n%s", [item.id, item.origin + "_tag", item.service_class + "_tag"])
	origin_stamp.rotation.z = .0 if item.origin == "north" else PI / 4
	service_stamp.scale.y = .55 if item.service_class == "distribution" else 1.3
	model.record("carrier_presented", {"carrier": item, "authority": state.authority,
		"remaining": state.remaining, "manifest": state.manifest})
	model.record("cue_presented", {"cue_id": "carrier", "carrier": item,
		"origin_stamp": item.origin, "class_stamp": item.service_class})

func _inspect_receipt(receipt: Dictionary) -> void:
	model.record("receipt_inspected", {"attempt_id": receipt.attempt_id, "receipt_revision": receipt.revision})

func _history_receipt() -> Dictionary:
	return model.receipts[model.receipts.size() - 1 - retained_offset]

func _show_receipts() -> void:
	var latest: Dictionary = model.receipts.back()
	_receipt_text(receipt_panels.current, "LATEST ATTEMPT", latest)
	var history := {}
	if retained_offset > 0:
		history = _history_receipt()
	else:
		var tags: Dictionary = latest.carrier if latest.revision == model.revision else model.carrier()
		for i in range(model.receipts.size() - 1, -1, -1):
			var earlier: Dictionary = model.receipts[i]
			if earlier.revision >= model.revision:
				continue
			if history.is_empty():
				history = earlier
			if (earlier.outcome == "accepted" and earlier.carrier.origin == tags.get("origin")
				and earlier.carrier.service_class == tags.get("service_class")):
				history = earlier
				break
	displayed_history = history
	if history.is_empty():
		caption(receipt_panels.history, "RETAINED RECORD\nAwaiting earlier attempts" if model.receipts.size() < 2 else "RETAINED RECORD\nF to browse attempts")
	else:
		_receipt_text(receipt_panels.history, "RETAINED RECORD", history)
	model.record("cue_presented", {"cue_id": "receipts", "latest_attempt_id": latest.attempt_id,
		"retained_attempt_id": history.get("attempt_id", "")})

func _receipt_text(panel: Label3D, title: String, receipt: Dictionary) -> void:
	caption(panel, "%s  ·  %s\n%s  /  %s  /  REV %d\nAuthority: %s\nChecked %s: %s\nReceiver accepts %s", [
		title, receipt.carrier.id, receipt.lane, receipt.outcome, receipt.revision, receipt.authority,
		receipt.evaluated_attribute, receipt.evaluated_value, receipt.receiver_condition])

func words(key: String) -> String:
	if key.ends_with("_banner") or key.ends_with("_tag"):
		return words(key.rsplit("_", true, 1)[0]).to_upper()
	return NAMES.get(key, {"receiver_left": "LEFT", "receiver_right": "RIGHT",
		"left": "LEFT", "right": "RIGHT", "accepted": "ACCEPTED", "returned": "RETURNED"}.get(key, key))

func caption(label: Node, key: String, values: Array = []) -> void:
	label.set_meta("caption_key", key)
	label.set_meta("caption_values", values)
	label.text = words(key) if values.is_empty() else words(key) % values.map(
		func(value): return words(value) if value is String else value)

func _move(points: Array, durations: Array) -> void:
	var motion := create_tween()
	for i in range(points.size()):
		motion.tween_property(carrier, "position", points[i], durations[i])
	await motion.finished

func _build_palette() -> void:
	for entry in [["floor", "26343d"], ["wall", "35444e"], ["desk", "414f58"], ["trim", "727e84"],
			["carrier", "9cacae"], ["dark", "17242f"], ["transit", "8cd9ef"],
			["online", "77bc9c"], ["returning", "e1b878"]]:
		var material := StandardMaterial3D.new()
		material.albedo_color = Color(entry[1])
		if entry[0] in ["transit", "online", "returning"]:
			material.emission_enabled = true
			material.emission = material.albedo_color
			material.emission_energy_multiplier = .32
		palette[entry[0]] = material

func _build_room() -> void:
	_solid(Vector3(0, -.11, 0), Vector3(7.4, .22, 9.4), "floor")
	for side in [-1, 1]:
		_solid(Vector3(side * 3.67, 1.47, 0), Vector3(.20, 2.94, 9.4), "wall")
		_solid(Vector3(0, 1.47, side * 4.63), Vector3(7.4, 2.94, .20), "wall")
	var world := WorldEnvironment.new()
	world.environment = Environment.new()
	world.environment.background_mode = Environment.BG_COLOR
	world.environment.background_color = Color("17232d")
	world.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	world.environment.ambient_light_color = Color("eff5fa")
	world.environment.ambient_light_energy = .84
	add_child(world)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-48, -20, 0)
	light.light_energy = .62
	add_child(light)
	_solid(Vector3(0, .39, .28), Vector3(2.20, .78, .68), "desk")
	queue_label = _label("", Vector3(0, .57, .65), .0034)
	_label("INPUT QUEUE", Vector3(0, .24, .65), .00255)
	for i in range(4):
		queue_slots.append(_box(Vector3(-.30 + .20 * i, .39, .65), Vector3(.11, .09, .035), "carrier"))
	_label("DIVERTER", Vector3(-.70, .98, .57), .003)
	handle = _box(Vector3(-.70, .84, .58), Vector3(.085, .23, .13), "transit")
	handle.rotation.z = .52
	_fixture("left", "Select left lane", Vector3(-1.0, .85, .68), Vector3(.28, .29, .17))
	_fixture("right", "Select right lane", Vector3(-.40, .85, .68), Vector3(.28, .29, .17))
	_label("LEFT", Vector3(-1.0, .72, .78), .00265)
	_label("RIGHT", Vector3(-.40, .72, .78), .00265)
	for x in [-1.0, -.40]:
		_box(Vector3(x, .85, .65), Vector3(.17, .12, .11), "trim")
	_box(Vector3(.71, .91, .59), Vector3(.29, .13, .13), "returning")
	_fixture("release", "Release carrier", Vector3(.71, .91, .69), Vector3(.37, .29, .18))
	_label("RELEASE", Vector3(.71, .73, .77), .0031)
	_track(STAGING, JUNCTION, "trim")
	for lane in LANES:
		_build_receiver(lane)
	vane = _box(Vector3(0, 2.30, -3.88), Vector3(.70, .13, .11), "transit")
	vane.rotation.z = .55
	authority_label = _label("", Vector3(0, 2.65, -3.86), .0047)
	_fixture("authority", "Inspect the authority vane", Vector3(0, 2.47, -3.75), Vector3(1.30, .48, .20))
	result_label = _label("DISPATCH READY", Vector3(0, 2.05, -3.82), .0038)
	receipt_panels.current = _label("LATEST ATTEMPT", Vector3(-2.01, 1.40, .28), .00305)
	receipt_panels.history = _label("RETAINED RECORD", Vector3(2.01, 1.40, .28), .00305)
	for x in [-2.01, 2.01]:
		_box(Vector3(x, 1.40, .20), Vector3(1.65, .78, .08), "dark")
	_fixture("receipt", "Browse retained receipts", Vector3(2.01, 1.39, .33), Vector3(1.55, .65, .12))
	_fixture("latest_receipt", "Inspect latest receipt", Vector3(-2.01, 1.39, .33), Vector3(1.55, .65, .12))
	carrier = Node3D.new()
	add_child(carrier)
	_box(Vector3.ZERO, Vector3(.62, .32, .41), "carrier", carrier)
	carrier_tag = _label("", Vector3(0, .03, .214), .0029, carrier)
	origin_stamp = _box(Vector3(-.19, .18, .08), Vector3(.10, .049, .10), "dark", carrier)
	service_stamp = _box(Vector3(.19, .19, .08), Vector3(.13, .07, .09), "returning", carrier)
	_fixture("carrier", "Inspect both carrier tags", STAGING + Vector3(0, .27, .13), Vector3(.53, .22, .24))
	_label("RETURN TRACK", Vector3(2.73, .88, .06), .003)
	_label("RETURN TRACK", Vector3(-2.73, .88, .06), .003)

func _build_receiver(lane: String) -> void:
	var x: float = LANES[lane]
	var receiver := Vector3(x, STAGING.y, -3.29)
	var turnout := Vector3(x, STAGING.y, -2.08)
	var outer := signf(x) * 2.69
	route_lights[lane] = _track(JUNCTION, turnout, "trim")
	_track(turnout, receiver, "trim")
	_track(receiver, Vector3(outer, STAGING.y, -3.29), "returning")
	_track(Vector3(outer, STAGING.y, -3.29), Vector3(outer, STAGING.y, STAGING.z), "returning")
	_track(Vector3(outer, STAGING.y, STAGING.z), STAGING, "returning")
	_solid(Vector3(x, 1.15, -3.67), Vector3(1.56, 2.30, .48), "desk")
	plates[lane] = _label("", Vector3(x, 1.87, -3.41), .0047)
	health[lane] = _box(Vector3(x, 1.40, -3.36), Vector3(.30, .08, .09), "online")
	_fixture("receiver_" + lane, "Inspect " + lane + " receiver plate",
		Vector3(x, 1.88, -3.34), Vector3(1.49, .40, .14))

func _track(from: Vector3, to: Vector3, skin: String) -> MeshInstance3D:
	var midpoint := (from + to) * .5 - Vector3.UP * .20
	var segment := _box(midpoint, Vector3(.25, .085, from.distance_to(to)), skin)
	segment.look_at(to - Vector3.UP * .20, Vector3.UP)
	return segment

func _fixture(id: String, caption: String, at: Vector3, size: Vector3) -> void:
	var fixture := Fixture.new()
	fixture.floor_scene = self
	fixture.identity = id
	fixture.caption = caption
	fixture.collision_layer = 2
	fixture.collision_mask = 0
	fixture.position = at
	var collision := CollisionShape3D.new()
	collision.shape = BoxShape3D.new()
	collision.shape.size = size
	fixture.add_child(collision)
	add_child(fixture)
	fixtures[id] = fixture

func _label(value: String, at: Vector3, pixel: float, parent: Node3D = self) -> Label3D:
	var label := Label3D.new()
	caption(label, value)
	label.position = at
	label.font_size = 32
	label.pixel_size = pixel
	label.outline_size = 5
	parent.add_child(label)
	return label

func _solid(at: Vector3, size: Vector3, skin: String) -> void:
	_box(at, size, skin)
	var body := StaticBody3D.new()
	body.position = at
	var collision := CollisionShape3D.new()
	collision.shape = BoxShape3D.new()
	collision.shape.size = size
	body.add_child(collision)
	add_child(body)

func _box(at: Vector3, size: Vector3, skin: String, parent: Node3D = self) -> MeshInstance3D:
	var box := MeshInstance3D.new()
	box.mesh = BoxMesh.new()
	box.mesh.size = size
	box.position = at
	box.material_override = palette[skin]
	box.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(box)
	return box

func _build_input() -> void:
	for pair in [["move_forward", KEY_W], ["move_back", KEY_S], ["move_left", KEY_A],
			["move_right", KEY_D], ["release_mouse", KEY_ESCAPE], ["interact", KEY_F]]:
		if not InputMap.has_action(pair[0]):
			InputMap.add_action(pair[0])
			var key := InputEventKey.new()
			key.physical_keycode = pair[1]
			InputMap.action_add_event(pair[0], key)
	for action in ["rotate_left", "rotate_right", "place"]:
		if not InputMap.has_action(action):
			InputMap.add_action(action)

func _build_hud() -> void:
	var hud := CanvasLayer.new()
	add_child(hud)
	for row in range(3):
		var label := Label.new()
		label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = [VERTICAL_ALIGNMENT_CENTER, VERTICAL_ALIGNMENT_BOTTOM, VERTICAL_ALIGNMENT_TOP][row]
		label.offset_bottom = -22 if row == 1 else 0
		label.offset_top = 19 if row == 2 else 0
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label.add_theme_constant_override("outline_size", 6)
		hud.add_child(label)
		match row:
			0: label.text = "+"
			1: prompt_label = label
			2:
				completion = label
				caption(completion, "CLEAR THE HANDOVER BACKLOG  ·  RESTORE BOTH RECEIVERS")

func _build_audio() -> void:
	handover_cue = AudioStreamPlayer3D.new()
	handover_cue.position = Vector3(0, 2.25, -3.85)
	handover_cue.unit_size = 4
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = 22050
	var frames := 8000
	var pcm := PackedByteArray()
	pcm.resize(frames * 2)
	for i in range(frames):
		var time := float(i) / stream.mix_rate
		var envelope := minf(time * 80, 1.0) * pow(1.0 - float(i) / frames, 2)
		var tone := .58 * sin(TAU * 392 * time) + .42 * sin(TAU * 587.33 * time)
		pcm.encode_s16(i * 2, roundi(tone * envelope * 12000))
	stream.data = pcm
	handover_cue.stream = stream
	add_child(handover_cue)

func export_trace(path: String) -> Error:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(JSON.stringify(model.events, "\t"))
	return OK

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_flush_trace()

func _flush_trace() -> void:
	if not trace_path.is_empty() and export_trace(trace_path) != OK:
		push_warning("Could not export the CC01 dispatch trace")
