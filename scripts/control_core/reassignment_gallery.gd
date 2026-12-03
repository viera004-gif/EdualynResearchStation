extends Node3D

const Model := preload("res://scripts/control_core/reassignment_model.gd")
const Walker := preload("res://scripts/player/first_person.gd")
const STAGING := Vector3(0, .97, -.50)
const FORK := Vector3(0, .97, -1.65)
const LANES := {"left": -2.0, "right": 2.0}

class Fixture extends Area3D:
	var gallery: Node
	var identity: String
	var caption: String

	func prompt() -> String:
		return gallery.word(caption)

	func interact(_player: Node) -> void:
		gallery.operate(identity)

@export_enum("relay_a", "relay_b", "relay_c", "relay_d") var layout := "relay_a"
var model: Model
var player: CharacterBody3D
var fixtures := {}
var palette := {}
var docks := {}
var assignments := {}
var cards := {}
var health := {}
var routes := {}
var queue_slots: Array[MeshInstance3D] = []
var carrier: Node3D
var carrier_tag: Label3D
var carrier_mark: MeshInstance3D
var authority_label: Label3D
var queue_label: Label3D
var result_label: Label3D
var receipt_now: Label3D
var receipt_previous: Label3D
var prompt_label: Label
var objective: Label
var lever: MeshInstance3D
var gate: MeshInstance3D
var signal_player: AudioStreamPlayer3D
var current_index := -1
var previous_index := -1
var trace_path := ""

var text_labels := {}
var english := {}

func _select_layout() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--cc02-layout=") and Model.LAYOUTS.has(arg.get_slice("=", 1)):
			layout = arg.get_slice("=", 1)

func _ready() -> void:
	english = JSON.parse_string(FileAccess.get_file_as_string("res://localization/cc02/en.json"))
	_select_layout()
	model = Model.new(layout, Crypto.new().generate_random_bytes(12).hex_encode())
	if "--cc02-record-trace" in OS.get_cmdline_user_args():
		var folder := "res://.cache/cc02_phase1"
		if DirAccess.make_dir_recursive_absolute(folder) == OK:
			trace_path = "%s/manual_%s_%s.json" % [folder, layout, model.run_id]
	_build_input()
	_build_palette()
	_build_sector()
	_build_hud()
	_build_signal()
	player = Walker.new()
	player.position = Vector3(0, .05, 3.75)
	add_child(player)
	model.record("cue_presented", {"cue_id": "criterion", "displayed_text": authority_label.text})
	_present_assignments()
	_present_carrier()

func _process(_delta: float) -> void:
	var target = player.target()
	prompt_label.text = word("look") if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED else (
		"F  " + target.prompt() if target != null else "")

func operate(id: String) -> void:
	match id:
		"left", "right":
			if model.phase == "complete":
				return
			model.choose(id)
			lever.rotation.z = .62 if id == "left" else -.62
			gate.rotation.y = .58 if id == "left" else -.58
		"release": _dispatch()
		"receipt_current": _browse_receipt(false)
		"receipt_previous": _browse_receipt(true)
		"criterion":
			model.record("cue_inspected", {"cue_id": id, "displayed_text": authority_label.text})
		"carrier":
			model.record("cue_inspected", {"cue_id": id, "carrier": model.carrier(), "displayed_text": carrier_tag.text})
		"receiver_left", "receiver_right":
			var lane := id.trim_prefix("receiver_")
			model.record("cue_inspected", {"cue_id": id, "lane": lane, "receiver_online": true,
				"assignment_latched": model.phase != "reassignment",
				"receiver_assignment": model.mapping()[lane], "displayed_text": assignments[lane].text})

func _dispatch() -> void:
	var launch := model.release()
	if launch.is_empty():
		return
	fixtures.carrier.collision_layer = 0
	var lane: String = launch.lane
	var dock: Vector3 = docks[lane]
	var outer := signf(dock.x) * 3.08
	paint(result_label, "transit", [lane])
	routes[lane].material_override = palette.signal
	await _move_carrier([FORK, Vector3(dock.x, dock.y, -2.80), dock], [.26, .40, .40])
	var receipt := model.arrive()
	current_index = model.receipts.size() - 1
	_show_receipts()
	if receipt.outcome == "returned":
		paint(result_label, "refusal", [lane, receipt.receiver_assignment])
		routes[lane].material_override = palette.return
		await get_tree().create_timer(.45).timeout
		await _move_carrier([Vector3(outer, dock.y, dock.z), Vector3(outer, dock.y, STAGING.z), STAGING],
			[.32, .78, .45])
		model.finish_return()
		routes[lane].material_override = palette.rail
		paint(result_label, "back")
	else:
		paint(result_label, "delivery", [lane, receipt.carrier.id])
		routes[lane].material_override = palette.online
		carrier.hide()
		if model.phase == "reassignment":
			await _swap_assignments()
	_present_carrier()

func _swap_assignments() -> void:
	paint(queue_label, "held")
	for slot in queue_slots:
		slot.hide()
	paint(result_label, "reassignment")
	model.record("cue_presented", {"cue_id": "reassignment_notice", "release_held": true})
	fixtures.receiver_left.collision_layer = 0
	fixtures.receiver_right.collision_layer = 0
	var sweep := create_tween().set_parallel()
	for lane in LANES:
		var card: Node3D = cards[lane]
		var from := card.position
		var to := Vector3(-from.x, from.y, from.z)
		sweep.tween_method(_move_card.bind(card, from, to), 0.0, 1.0, 1.12)
	await sweep.finished
	var changed := model.reassign()
	assert(changed)
	var left: Node3D = cards.left
	cards.left = cards.right
	cards.right = left
	for lane in LANES:
		fixtures["receiver_" + lane].collision_layer = 2
		routes[lane].material_override = palette.rail
	previous_index = _last_previous_index()
	var staged_class: String = model.carrier().service_class
	for i in range(previous_index, -1, -1):
		if model.receipts[i].outcome == "accepted" and model.receipts[i].evaluated_value == staged_class:
			previous_index = i
			break
	current_index = -1
	_present_assignments()
	_show_receipts()
	paint(result_label, "latched")
	signal_player.play()
	model.record("cue_presented", {"cue_id": "reassignment_tone"})

func _move_card(t: float, card: Node3D, from: Vector3, to: Vector3) -> void:
	card.position = from.lerp(to, smoothstep(0.0, 1.0, t))
	card.position.y += signf(from.x) * .23 * sin(PI * t)

func _present_assignments() -> void:
	for lane in LANES:
		assignments[lane] = cards[lane].get_node("Assignment")
		model.record("cue_presented", {"cue_id": "receiver_" + lane, "lane": lane,
			"receiver_online": true, "receiver_assignment": model.mapping()[lane],
			"displayed_text": assignments[lane].text})

func _present_carrier() -> void:
	var state := model.state()
	paint(queue_label, "manifest", ["A" if state.manifest == 1 else "B", state.remaining])
	for i in range(queue_slots.size()):
		queue_slots[i].visible = i < state.remaining
	carrier.visible = not state.carrier.is_empty()
	fixtures.carrier.collision_layer = 2 if carrier.visible else 0
	if state.completed:
		paint(result_label, "flow")
		paint(objective, "complete")
		_flush_trace()
		return
	var item: Dictionary = state.carrier
	carrier.position = STAGING
	paint(carrier_tag, "carrier", [item.id, item.service_class])
	carrier_mark.material_override = palette[item.service_class]
	carrier_mark.rotation.z = .0 if item.service_class == "distribution" else PI / 4
	model.record("carrier_presented", state)
	model.record("cue_presented", {"cue_id": "carrier", "carrier": item, "displayed_text": carrier_tag.text})

func _browse_receipt(previous: bool) -> void:
	var selected := previous_index if previous else current_index
	if selected < 0:
		return
	var receipt := model.receipts[selected]
	model.record("receipt_inspected", {"cue_id": "receipt_previous" if previous else "receipt_current",
		"attempt_id": receipt.attempt_id, "receipt_revision": receipt.revision})
	if previous:
		previous_index = selected - 1 if selected > 0 else _last_previous_index()
	else:
		var next := selected - 1
		current_index = next if next >= 0 and model.receipts[next].revision == model.revision else model.receipts.size() - 1
	_show_receipts()

func _last_previous_index() -> int:
	for i in range(model.receipts.size() - 1, -1, -1):
		if model.receipts[i].revision < model.revision:
			return i
	return -1

func _show_receipts() -> void:
	var current := _receipt(current_index)
	var previous := _receipt(previous_index)
	_paint_receipt(receipt_now, "current", current)
	_paint_receipt(receipt_previous, "previous", previous)
	for row in [["receipt_current", current], ["receipt_previous", previous]]:
		model.record("cue_presented", {"cue_id": row[0], "attempt_id": row[1].get("attempt_id", ""),
			"receipt_revision": row[1].get("revision", 0)})

func _receipt(index: int) -> Dictionary:
	return {} if index < 0 else model.receipts[index]

func _paint_receipt(label: Label3D, title: String, receipt: Dictionary) -> void:
	if receipt.is_empty():
		paint(label, "no_" + title)
		return
	paint(label, "receipt", [title, receipt.revision, receipt.carrier.id, receipt.lane, receipt.outcome,
		receipt.evaluated_value + "_label", receipt.receiver_assignment + "_label",
		receipt.attempt_id.get_slice(":", 1),
		"-" if receipt.previous_attempt_id.is_empty() else receipt.previous_attempt_id.get_slice(":", 1)])

func word(key: String) -> String:
	return english.get("cc02." + key, key)

func paint(label: Node, key: String, values: Array = []) -> void:
	text_labels[label] = [key, values]
	label.text = word(key) if values.is_empty() else word(key) % values.map(
		func(value): return word(value) if value is String else value)

func _move_carrier(points: Array, durations: Array) -> void:
	var motion := create_tween()
	for i in range(points.size()):
		motion.tween_property(carrier, "position", points[i], durations[i])
	await motion.finished

func _build_palette() -> void:
	var colors := {"deck": "202a2b", "frame": "4c6362", "desk": "536c68", "dark": "152524",
		"rail": "8baba8", "signal": "f1daa3", "online": "6ed2ae", "return": "d6a05c",
		"distribution": "478b81", "monitoring": "846492", "shell": "d9e3d5"}
	for key in colors:
		var material := StandardMaterial3D.new()
		material.albedo_color = Color(colors[key])
		if key in ["signal", "online", "return"]:
			material.emission_enabled = true
			material.emission = material.albedo_color
			material.emission_energy_multiplier = .21
		palette[key] = material

func _build_sector() -> void:
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.background_mode = Environment.BG_COLOR
	environment.environment.background_color = Color("243936")
	environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.environment.ambient_light_color = Color("ebf3e8")
	environment.environment.ambient_light_energy = .88
	add_child(environment)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-40, -25, 0)
	light.light_energy = .65
	add_child(light)
	_solid(Vector3(0, -.11, 0), Vector3(8.6, .22, 10.2), "deck")
	for side in [-1, 1]:
		_solid(Vector3(side * 4.24, 1.45, 0), Vector3(.16, 2.9, 10.2), "frame")
		_solid(Vector3(0, 1.45, side * 5.04), Vector3(8.6, 2.9, .16), "frame")
		for z in [-3.9, -.5, 3.0]:
			_box(Vector3(side * 3.92, 1.45, z), Vector3(.21, 2.90, .32), "dark")
			_box(Vector3(side * 3.76, 2.70, z), Vector3(.065, .065, 1.88), "signal")
	_box(Vector3(0, 2.96, -4.08), Vector3(8.18, .23, .37), "desk")
	_box(Vector3(0, 2.56, -4.39), Vector3(7.24, .16, .16), "rail")
	_box(Vector3(0, 2.71, -4.43), Vector3(3.65, .49, .10), "dark")
	authority_label = _label("criterion_sign", Vector3(0, 2.80, -4.36), .00505)
	result_label = _label("ready", Vector3(0, 1.53, -4.01), .00445)
	_fixture("criterion", "criterion_prompt", Vector3(0, 2.78, -4.29), Vector3(3.0, .24, .13))
	_build_controls()
	for lane in LANES:
		_build_receiver(lane)
	_build_receipts()

func _build_controls() -> void:
	_solid(Vector3(0, .39, .29), Vector3(2.52, .78, .82), "desk")
	queue_label = _label("", Vector3(0, .43, .72), .00355)
	for i in range(6):
		queue_slots.append(_box(Vector3(-.48 + .192 * i, .25, .72), Vector3(.13, .11, .05), "shell"))
	_label("diverter", Vector3(-.74, 1.04, .67), .0029)
	for row in [["left", -1.08], ["right", -.40]]:
		var x: float = row[1]
		_box(Vector3(x, .86, .62), Vector3(.22, .14, .12), "rail")
		_label(row[0], Vector3(x, .72, .78), .00275)
		_fixture(row[0], row[0] + "_prompt", Vector3(x, .86, .72), Vector3(.30, .26, .17))
	lever = _box(Vector3(-.74, .88, .63), Vector3(.08, .25, .13), "signal")
	lever.rotation.z = .62
	_box(Vector3(.79, .92, .59), Vector3(.33, .15, .14), "signal")
	_label("release", Vector3(.79, .72, .78), .0030)
	_fixture("release", "release_prompt", Vector3(.79, .92, .69), Vector3(.39, .25, .18))
	_box(STAGING - Vector3(0, .25, 0), Vector3(.85, .26, .66), "frame")
	_track(STAGING, FORK, "rail")
	gate = _box(FORK + Vector3(0, -.12, .22), Vector3(.083, .10, .43), "signal")
	gate.rotation.y = .58
	carrier = Node3D.new()
	add_child(carrier)
	_box(Vector3.ZERO, Vector3(.86, .31, .44), "shell", carrier)
	_box(Vector3(0, 0, .224), Vector3(.84, .29, .025), "dark", carrier)
	carrier_tag = _label("", Vector3(0, .005, .24), .00255, carrier)
	carrier_mark = _box(Vector3(0, .17, .04), Vector3(.14, .042, .14), "distribution", carrier)
	_fixture("carrier", "carrier_prompt", STAGING + Vector3(0, .11, .22), Vector3(.78, .28, .19))

func _build_receiver(lane: String) -> void:
	var x: float = LANES[lane]
	var dock := Vector3(x, STAGING.y, -3.72)
	var turnout := Vector3(x, STAGING.y, -2.80)
	var outer := signf(x) * 3.08
	docks[lane] = dock
	routes[lane] = _track(FORK, turnout, "rail")
	_track(turnout, dock, "rail")
	_track(dock, Vector3(outer, dock.y, dock.z), "return")
	_track(Vector3(outer, dock.y, dock.z), Vector3(outer, dock.y, STAGING.z), "return")
	_track(Vector3(outer, dock.y, STAGING.z), STAGING, "return")
	_label("return_belt", Vector3(outer + signf(outer) * .18, .84, -.37), .0029)
	_solid(Vector3(x, .56, -4.22), Vector3(1.78, 1.12, .62), "dark")
	for side in [-1, 1]:
		_box(Vector3(x + side * .63, .95, -3.94), Vector3(.19, .91, .36), "frame")
	_box(Vector3(x, 1.34, -4.00), Vector3(1.43, .18, .25), "frame")
	_label(lane + "_receiver", Vector3(x, 1.73, -4.03), .0037)
	health[lane] = _box(Vector3(x, 1.49, -3.92), Vector3(.24, .065, .09), "online")
	var card := Node3D.new()
	card.position = Vector3(x, 2.22, -4.20)
	add_child(card)
	cards[lane] = card
	var class_id: String = Model.MAPPING_A[lane]
	_box(Vector3.ZERO, Vector3(1.56, .34, .12), class_id, card)
	var inscription := _label(class_id, Vector3(0, 0, .067), .00465, card)
	inscription.name = "Assignment"
	_fixture("receiver_" + lane, lane + "_receiver_prompt", card.position + Vector3(0, 0, .10),
		Vector3(1.56, .35, .16))

func _build_receipts() -> void:
	for x in [-2.23, 2.23]:
		_box(Vector3(x, .54, .30), Vector3(.12, 1.08, .17), "frame")
		_box(Vector3(x, 1.42, .39), Vector3(1.79, .71, .10), "dark")
	receipt_now = _label("no_current", Vector3(-2.23, 1.42, .449), .00295)
	receipt_previous = _label("no_previous", Vector3(2.23, 1.42, .449), .00295)
	_fixture("receipt_current", "current_prompt", Vector3(-2.23, 1.42, .50), Vector3(1.75, .68, .16))
	_fixture("receipt_previous", "previous_prompt", Vector3(2.23, 1.42, .50), Vector3(1.75, .68, .16))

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
	for slot in [VERTICAL_ALIGNMENT_TOP, VERTICAL_ALIGNMENT_CENTER, VERTICAL_ALIGNMENT_BOTTOM]:
		var line := Label.new()
		line.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		line.vertical_alignment = slot
		line.add_theme_constant_override("outline_size", 6)
		line.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hud.add_child(line)
		match slot:
			VERTICAL_ALIGNMENT_TOP:
				objective = line
				line.offset_top = 17
				paint(line, "objective")
			VERTICAL_ALIGNMENT_CENTER: line.text = "+"
			VERTICAL_ALIGNMENT_BOTTOM:
				prompt_label = line
				line.offset_bottom = -20

func _build_signal() -> void:
	signal_player = AudioStreamPlayer3D.new()
	signal_player.position = Vector3(0, 2.22, -4.2)
	signal_player.unit_size = 5
	var signal_stream := AudioStreamWAV.new()
	signal_stream.format = AudioStreamWAV.FORMAT_16_BITS
	signal_stream.mix_rate = 24000
	var pcm := PackedByteArray()
	pcm.resize(16000)
	for i in range(8000):
		var t := float(i) / 8000.0
		var envelope := minf(t * 18.0, 1.0) * pow(1.0 - t, 2)
		var frequency := 523.25 if i < 3500 else 659.25
		pcm.encode_s16(i * 2, roundi(sin(TAU * frequency * i / signal_stream.mix_rate) * envelope * 9500))
	signal_stream.data = pcm
	signal_player.stream = signal_stream
	add_child(signal_player)

func _fixture(id: String, caption: String, at: Vector3, size: Vector3) -> void:
	var fixture := Fixture.new()
	fixture.gallery = self
	fixture.identity = id
	fixture.caption = caption
	fixture.position = at
	fixture.collision_layer = 2
	fixture.collision_mask = 0
	_add_shape(fixture, size)
	add_child(fixture)
	fixtures[id] = fixture

func _add_shape(body: CollisionObject3D, size: Vector3) -> void:
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = size
	body.add_child(shape)

func _track(from: Vector3, to: Vector3, skin: String) -> MeshInstance3D:
	var offset := Vector3.DOWN * .19
	var rail := _box((from + to) * .5 + offset, Vector3(.22, .075, from.distance_to(to)), skin)
	rail.look_at(to + offset, Vector3.UP)
	return rail

func _label(value: String, at: Vector3, pixel: float, parent: Node3D = self) -> Label3D:
	var label := Label3D.new()
	paint(label, value)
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
	_add_shape(body, size)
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
		push_warning("Could not export CC02 dispatch trace")
