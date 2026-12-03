extends "res://scripts/control_core/reassignment_gallery.gd"

const Localizer := preload("res://scripts/localization/station_localization.gd")
const Program := preload("res://scripts/program/module_bay_program.gd")
const Trace := preload("res://scripts/intervention/cascade_telemetry.gd")
const HUB := "res://scenes/main/power_coupling_cascade.tscn"

var program: Program
var localization: Localizer
var telemetry: Trace
var scan_line: Label
var scan_timeout: Timer
var help_plate: Label3D
var replay_plate: Label3D
var throughput: Array[MeshInstance3D] = []
var return_belt: Array[MeshInstance3D] = []
var scan_cache := {}
var evidence := {}
var help_tier := 1
var assigned_cursor := 0
var replay_run := false
var leaving := false
var previous_quit := true

func _ready() -> void:
	program = get_node_or_null("/root/ModuleBayProgram")
	if program == null:
		program = Program.new()
		program.configure()
		program.name = "ModuleBayProgram"
		get_tree().root.add_child.call_deferred(program)
	if not program.cc02_available():
		var destination: String = program.control_core.chapter.scene if program.control_core_available() else HUB
		get_tree().change_scene_to_file.call_deferred(destination)
		return
	localization = Localizer.new()
	add_child(localization)
	if not program.locale.is_empty():
		localization.set_locale(program.locale)
	replay_run = program.cc02_completed or program.entry_source == "CC02"
	super._ready()
	telemetry = Trace.new()
	telemetry.content_id = program.control_core.receiver_reassignment.mission_id
	telemetry.game_version = program.control_core.receiver_reassignment.version
	telemetry.base_url = "http://127.0.0.1:1/api/v2/research-station"
	telemetry.context_provider = _context
	get_tree().root.add_child.call_deferred(telemetry)
	telemetry.record("chapter_entered", {"source_slot": program.entry_source,
		"cursor_before": assigned_cursor, "cursor_after": program.cc02_cursor})
	if replay_run:
		telemetry.record("chapter_replayed")
	for event in model.events:
		_forward(event)
	model.raw_event.connect(_forward)
	localization.locale_changed.connect(_locale_changed)
	previous_quit = get_tree().auto_accept_quit
	get_tree().auto_accept_quit = false

func _select_layout() -> void:
	var ids: Array = program.control_core.receiver_reassignment.layouts
	assigned_cursor = program.cc02_cursor
	layout = ids[assigned_cursor % ids.size()]
	program.cc02_cursor += 1
	program.cc02_last_entry_replay = replay_run
	program.remember_locale(localization.locale)

func _context() -> Dictionary:
	return {"program_id": "CONTROL_CORE", "program_slot": "CC02", "locale": localization.locale,
		"layout_id": layout, "configuration_id": layout, "layout_cursor": assigned_cursor, "replay": replay_run,
		"run_id": model.run_id, "criterion": Model.CRITERION, "mapping_revision": model.revision,
		"current_mapping": model.mapping(), "previous_mapping": model.state().previous_mapping}

func _forward(event: Dictionary) -> void:
	var data: Dictionary = event.data.duplicate(true)
	data["model_event_index"] = event.event_index
	data["mapping_revision"] = event.mapping_revision
	telemetry.record(event.event_type, data)
	if event.event_type == "receipt_inspected":
		for receipt in model.receipts:
			if receipt.attempt_id == data.attempt_id:
				_observe(receipt)
				break

func word(key: String) -> String:
	if localization != null and english.has("cc02." + key):
		return localization.text("cc02." + key)
	return super.word(key)

func _locale_changed(code: String) -> void:
	program.remember_locale(code)
	for label in text_labels.keys():
		var binding: Array = text_labels[label]
		paint(label, binding[0], binding[1])
	telemetry.record("chapter_locale_changed", {"locale": code})

func _process(delta: float) -> void:
	if player != null and not leaving:
		super._process(delta)

func _unhandled_input(event: InputEvent) -> void:
	if player == null or leaving or not event is InputEventKey or not event.pressed or event.echo:
		return
	match event.physical_keycode:
		KEY_L:
			localization.set_locale("en" if localization.locale == "tr" else "tr")
		KEY_E:
			if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
				var target = player.target()
				if target is Fixture:
					scan(target.identity)

func _build_palette() -> void:
	super._build_palette()
	var colors := {"deck": "233440", "frame": "3d5865", "desk": "43637a", "dark": "172732",
		"rail": "91bdc7", "signal": "a7e5ed", "online": "6ed2ae", "return": "e1ad72",
		"distribution": "427e7a", "monitoring": "756292", "shell": "dce8ea"}
	for skin in colors:
		palette[skin].albedo_color = Color(colors[skin])
		if palette[skin].emission_enabled:
			palette[skin].emission = palette[skin].albedo_color

func _build_sector() -> void:
	super._build_sector()
	for z in [-3.70, -1.45, 1.42]:
		_box(Vector3(0, 2.94, z), Vector3(8.08, .17, .21), "rail")
		for side in [-1, 1]:
			_box(Vector3(3.60 * side, 2.76, z), Vector3(.62, .07, .12), "signal")
	for x in [-2.0, 2.0]:
		_box(Vector3(x, 2.56, -4.23), Vector3(.19, .16, .24), "dark")
	_label("throughput", Vector3(0, 1.24, -4.0), .0034)
	for i in range(6):
		throughput.append(_box(Vector3(-.4 + i * .16, 1.05, -3.98), Vector3(.12, .095, .075), "dark"))
	var help_at := Vector3(-2.48, 1.35, 2.12)
	_box(help_at - Vector3(0, .20, .07), Vector3(1.74, 1.08, .10), "dark")
	help_plate = _label("ai", help_at, .00275)
	help_plate.width = 540
	help_plate.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_fixture("help", "ai", help_at + Vector3(0, 0, .08), Vector3(1.70, .65, .18))
	var exit_at := Vector3(2.48, 1.38, 2.12)
	_box(exit_at - Vector3(0, .19, .07), Vector3(1.82, 1.08, .10), "dark")
	_label("return", exit_at, .0029)
	_fixture("return", "return", exit_at + Vector3(0, 0, .07), Vector3(1.74, .27, .17))
	replay_plate = _label("replay", exit_at - Vector3(0, .40, 0), .0029)
	_fixture("replay", "replay", replay_plate.position + Vector3(0, 0, .07), Vector3(1.74, .26, .17))
	replay_plate.hide()
	fixtures.replay.collision_layer = 0

func _track(from: Vector3, to: Vector3, skin: String) -> MeshInstance3D:
	var rail := super._track(from, to, skin)
	if skin == "return":
		return_belt.append(rail)
	return rail

func _build_hud() -> void:
	super._build_hud()
	objective.offset_top = 76
	var hud := prompt_label.get_parent()
	for row in range(4):
		var line := Label.new()
		line.position = Vector2(18, [14, 44, 104, 132][row])
		line.add_theme_font_size_override("font_size", 22 if row == 0 else 16)
		line.add_theme_constant_override("outline_size", 6)
		hud.add_child(line)
		match row:
			0: paint(line, "title")
			1: paint(line, "controls")
			2:
				if program.entry_source == "CC01":
					paint(line, "transition")
					get_tree().create_timer(8).timeout.connect(line.hide)
			3: scan_line = line
	scan_timeout = Timer.new()
	scan_timeout.one_shot = true
	scan_timeout.wait_time = 5.0
	scan_timeout.timeout.connect(scan_line.hide)
	add_child(scan_timeout)

func _present_carrier() -> void:
	super._present_carrier()
	if model.phase != "complete" or leaving:
		return
	program.cc02_completed = true
	program.save_development_state()
	for path in routes.values():
		path.material_override = palette.online
	for path in return_belt:
		path.material_override = palette.rail
	var rise := create_tween()
	for lamp in throughput:
		rise.tween_callback(lamp.set_material_override.bind(palette.online)).set_delay(.07)
	signal_player.pitch_scale = 1.24
	signal_player.play()
	telemetry.record("chapter_completed", model.state())
	replay_plate.show()
	fixtures.replay.collision_layer = 2

func operate(id: String) -> void:
	if leaving:
		return
	match id:
		"help": request_help()
		"return": _leave(false)
		"replay":
			if model.phase == "complete":
				_leave(true)
		_: super.operate(id)

func scan(id: String) -> void:
	if leaving:
		return
	var witness := {}
	var key := ""
	var values := []
	match id:
		"carrier":
			if model.phase == "dispatch":
				witness = model.carrier()
				key = "scan_carrier"
				values = [witness.service_class + "_label"]
		"criterion":
			witness = {"criterion": Model.CRITERION}
			key = "scan_criterion"
			values = [Model.CRITERION]
		"receiver_left", "receiver_right":
			if model.phase != "reassignment":
				var assignment: String = model.mapping()[id.trim_prefix("receiver_")]
				witness = {"criterion": Model.CRITERION, "receiver_assignment": assignment, "revision": model.revision}
				key = "scan_receiver"
				values = [assignment + "_label"]
		"receipt_current", "receipt_previous":
			witness = _receipt(current_index if id == "receipt_current" else previous_index)
			if not witness.is_empty():
				_observe(witness)
				key = "scan_receipt"
				values = [witness.revision, witness.evaluated_attribute, witness.receiver_assignment + "_label", witness.outcome]
	if key.is_empty():
		return
	var unchanged: bool = scan_cache.get(id) == witness
	scan_cache[id] = witness.duplicate(true)
	paint(scan_line, "scan_repeat" if unchanged else key, [] if unchanged else values)
	scan_line.show()
	scan_timeout.start()
	telemetry.record("scanner_used", {"cue_id": id, "unchanged": unchanged, "evidence": witness})

func _observe(receipt: Dictionary) -> void:
	evidence[receipt.attempt_id] = receipt

func request_help() -> void:
	if leaving:
		return
	help_tier = 1
	for current in evidence.values():
		if current.revision != model.revision:
			continue
		help_tier = maxi(help_tier, 2)
		for earlier in evidence.values():
			if earlier.revision < current.revision and earlier.outcome == "accepted" and current.outcome == "accepted" \
					and earlier.evaluated_value == current.evaluated_value and earlier.lane != current.lane:
				help_tier = 3
	telemetry.record("ai_help_requested", {"evidence_ids": evidence.keys()})
	paint(help_plate, "help_%d" % help_tier)
	telemetry.record("ai_help_delivered", {"tier": help_tier, "evidence_ids": evidence.keys()})

func _leave(replay: bool) -> void:
	leaving = true
	var destination := "CC02" if replay else "MB01"
	telemetry.record("chapter_return", {"destination_slot": destination, "completed": model.phase == "complete"})
	_record_exit({"destination_slot": destination})
	telemetry.detach_for_transition()
	program.entry_source = "CC02"
	get_tree().change_scene_to_file.call_deferred(program.control_core.receiver_reassignment.scene if replay else HUB)

func _record_exit(extra: Dictionary = {}) -> void:
	var state := model.state()
	telemetry.record("chapter_exited", extra.merged({"completed": state.completed, "phase": state.phase,
		"attempt_in_flight": state.active_attempt_id}))
	telemetry.finished = true

func _notification(what: int) -> void:
	super._notification(what)
	if what == NOTIFICATION_WM_CLOSE_REQUEST and telemetry != null and not leaving:
		leaving = true
		_record_exit()
		var deadline := Time.get_ticks_msec() + 3000
		while not telemetry.session_closed and Time.get_ticks_msec() < deadline:
			await get_tree().process_frame
		get_tree().quit()

func _exit_tree() -> void:
	if is_instance_valid(telemetry):
		if not telemetry.detached:
			telemetry.queue_free()
		get_tree().auto_accept_quit = previous_quit
