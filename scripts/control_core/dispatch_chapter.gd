extends "res://scripts/control_core/dispatch_gallery.gd"

const Localizer := preload("res://scripts/localization/station_localization.gd")
const Program := preload("res://scripts/program/module_bay_program.gd")
const Trace := preload("res://scripts/intervention/cascade_telemetry.gd")
const HUB := "res://scenes/main/power_coupling_cascade.tscn"

var program: Program
var localization: Localizer
var telemetry: Trace
var scanner_line: Label
var scan_timeout: Timer
var help_plate: Label3D
var replay_plate: Label3D
var cc02_entry_plate: Label3D
var gate_blade: MeshInstance3D
var throughput: Array[MeshInstance3D] = []
var scan_cache := {}
var evidence := {}
var help_tier := 0
var leaving := false
var previous_quit := true

func _ready() -> void:
	program = get_node_or_null("/root/ModuleBayProgram")
	if program == null:
		program = Program.new()
		program.configure()
		program.name = "ModuleBayProgram"
		get_tree().root.add_child.call_deferred(program)
	if not program.control_core_available():
		get_tree().change_scene_to_file.call_deferred(HUB)
		return
	localization = Localizer.new()
	add_child(localization)
	if not program.locale.is_empty():
		localization.set_locale(program.locale)
	program.remember_locale(localization.locale)
	localization.locale_changed.connect(_locale_changed)
	var cursor := program.control_core_cursor
	var replay := program.control_core_completed or program.entry_source == "CC01"
	super._ready()
	telemetry = Trace.new()
	telemetry.content_id = program.control_core.chapter.mission_id
	telemetry.game_version = program.control_core.chapter.version
	telemetry.base_url = "http://127.0.0.1:1/api/v2/research-station"
	telemetry.context_provider = _context
	get_tree().root.add_child.call_deferred(telemetry)
	if program.entry_source != "CC01":
		telemetry.record("module_entered", {"source_slot": program.entry_source})
	telemetry.record("chapter_entered", {"source_slot": program.entry_source, "replay": replay,
		"cursor_before": cursor, "cursor_after": program.control_core_cursor})
	if replay:
		telemetry.record("chapter_replayed")
	for entry in model.events:
		_forward(entry)
	model.raw_event.connect(_forward)
	previous_quit = get_tree().auto_accept_quit
	get_tree().auto_accept_quit = false

func _select_layout() -> void:
	var layouts: Array = program.control_core.chapter.layouts
	layout = layouts[program.control_core_cursor % layouts.size()]
	program.control_core_cursor += 1
	program.save_development_state()

func _context() -> Dictionary:
	return {"program_slot": "CC01", "program_id": "CONTROL_CORE", "locale": localization.locale,
		"configuration_id": layout, "layout_id": layout, "layout_cursor": program.control_core_cursor - 1,
		"run_id": model.run_id, "authority": model.authority, "previous_authority": model.previous_authority,
		"policy_revision": model.revision}

func _forward(entry: Dictionary) -> void:
	var metadata: Dictionary = entry.data.duplicate(true)
	metadata["model_event_index"] = entry.event_index
	metadata["policy_revision"] = entry.policy_revision
	telemetry.record(entry.event_type, metadata)

func _process(delta: float) -> void:
	if player != null:
		super._process(delta)

func words(key: String) -> String:
	if key.ends_with("_banner") or key.ends_with("_tag"):
		return words(key.rsplit("_", true, 1)[0])
	if localization != null and localization.messages[localization.locale].has("cc01." + key):
		return localization.text("cc01." + key)
	return super.words(key)

func _locale_changed(code: String) -> void:
	program.remember_locale(code)
	for parent in [self, carrier, prompt_label.get_parent()]:
		for node in parent.get_children():
			if node.has_meta("caption_key"):
				caption(node, node.get_meta("caption_key"), node.get_meta("caption_values"))
	_refresh_cc02_entry()
	telemetry.record("chapter_locale_changed", {"locale": code})

func _unhandled_input(event: InputEvent) -> void:
	if player == null or leaving or not event is InputEventKey or not event.pressed or event.echo:
		return
	if event.physical_keycode == KEY_L:
		localization.set_locale("en" if localization.locale == "tr" else "tr")
	if event.physical_keycode == KEY_E and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var target = player.target()
		if target is Fixture:
			scan(target.identity)

func _build_palette() -> void:
	super._build_palette()
	var colors := {"floor": "1d283d", "wall": "203351", "desk": "314f72", "trim": "a0b7d2",
			"carrier": "c7d7ed", "dark": "162235", "transit": "65d9f1", "online": "6de2bf",
			"returning": "f2bc70"}
	for skin in colors:
		palette[skin].albedo_color = Color(colors[skin])
		if palette[skin].emission_enabled:
			palette[skin].emission = palette[skin].albedo_color

func _build_room() -> void:
	super._build_room()
	for z in [-4.05, -1.65, 1.0, 3.95]:
		_box(Vector3(0, 2.86, z), Vector3(7.22, .17, .22), "trim")
		for side in [-1, 1]:
			_box(Vector3(side * 3.49, 1.44, z), Vector3(.16, 2.86, .22), "desk")
			_box(Vector3(side * 2.45, 2.76, z), Vector3(1.58, .035, .08), "transit")
	for x in [-1.72, 1.72]:
		_box(Vector3(x, .75, -3.37), Vector3(.76, .49, .09), "dark")
		for side in [-1, 1]:
			_box(Vector3(x + side * .43, .91, -3.30), Vector3(.10, .47, .15), "trim")
	_box(Vector3(0, 2.31, -3.97), Vector3(1.32, .46, .13), "dark")
	_box(Vector3(0, 2.30, -3.81), Vector3(.13, .13, .10), "trim")
	_label("THROUGHPUT", Vector3(0, 1.69, -3.80), .0032)
	for i in range(6):
		throughput.append(_box(Vector3(-.35 + i * .14, 1.49, -3.77), Vector3(.10, .10, .07), "dark"))
	_box(Vector3(0, .66, -.18), Vector3(.84, .17, .54), "desk")
	_label("INSPECTION CRADLE", Vector3(0, .66, .12), .00245)
	gate_blade = _box(JUNCTION + Vector3(0, -.10, .19), Vector3(.075, .10, .42), "transit")
	gate_blade.rotation.y = .58
	_box(Vector3(0, .015, .205), Vector3(.61, .26, .016), "dark", carrier)
	carrier_tag.position.z = .219
	carrier_tag.pixel_size = .00228
	for tag in [receipt_panels.current, receipt_panels.history]:
		tag.pixel_size = .0027
	var help_position := Vector3(-2.38, 1.35, 2.05)
	_box(help_position - Vector3(0, .18, .08), Vector3(1.64, 1.08, .14), "dark")
	help_plate = _label("AI HELP", help_position, .00265)
	help_plate.width = 530
	help_plate.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_fixture("help", "AI HELP", help_position + Vector3(0, 0, .07), Vector3(1.60, .71, .16))
	var exit_position := Vector3(2.38, 1.35, 2.05)
	_box(exit_position - Vector3(0, .18, .08), Vector3(1.64, 1.08, .14), "dark")
	_label("RETURN TO MODULE BAY", exit_position, .0030)
	_fixture("return", "RETURN TO MODULE BAY", exit_position + Vector3(0, 0, .07), Vector3(1.6, .25, .16))
	replay_plate = _label("REPLAY CC01", exit_position - Vector3(0, .43, 0), .0030)
	_fixture("replay", "REPLAY CC01", replay_plate.position + Vector3(0, 0, .07), Vector3(1.6, .22, .16))
	fixtures.replay.collision_layer = 0
	replay_plate.hide()
	var entry_position := Vector3(0, 1.40, 4.47)
	_box(entry_position + Vector3(0, 0, .068), Vector3(2.18, .51, .10), "dark")
	cc02_entry_plate = _label("", entry_position, .0032)
	cc02_entry_plate.rotation.y = PI
	_fixture("cc02_entry", "", entry_position - Vector3(0, 0, .10), Vector3(2.1, .48, .18))
	_refresh_cc02_entry()

func _build_hud() -> void:
	super._build_hud()
	var hud := prompt_label.get_parent()
	completion.offset_top = 72
	for row in range(4):
		var line := Label.new()
		line.position = Vector2(18, [14, 42, 104, 132][row])
		line.add_theme_font_size_override("font_size", 22 if row == 0 else 16)
		line.add_theme_constant_override("outline_size", 6)
		hud.add_child(line)
		match row:
			0: caption(line, "TITLE")
			1: caption(line, "CONTROLS")
			2:
				if program.entry_source != "CC01":
					caption(line, "TRANSITION")
					get_tree().create_timer(8).timeout.connect(line.hide)
			3: scanner_line = line
	scan_timeout = Timer.new()
	scan_timeout.one_shot = true
	scan_timeout.wait_time = 5.0
	scan_timeout.timeout.connect(scanner_line.hide)
	add_child(scan_timeout)

func _present_carrier() -> void:
	super._present_carrier()
	if model.phase != "complete" or leaving:
		return
	program.control_core_completed = true
	program.save_development_state()
	for lamp in throughput:
		lamp.material_override = palette.online
	for lane in route_lights:
		route_lights[lane].material_override = palette.online
	handover_cue.pitch_scale = 1.32
	handover_cue.play()
	telemetry.record("chapter_completed", model.state())
	replay_plate.show()
	fixtures.replay.collision_layer = 2
	_refresh_cc02_entry()

func _refresh_cc02_entry() -> void:
	var key := "cc02.entry" if program.cc02_available() else "cc02.entry_locked"
	cc02_entry_plate.text = localization.text(key)
	fixtures.cc02_entry.caption = cc02_entry_plate.text

func _present_refusal(receipt: Dictionary) -> void:
	caption(result_label, "RETURN CHECK", [receipt.evaluated_attribute])

func operate(id: String) -> void:
	if leaving:
		return
	match id:
		"help": request_help()
		"replay":
			if model.phase == "complete":
				_leave(true)
		"return": _leave(false)
		"cc02_entry":
			if program.cc02_available() and model.phase in ["dispatch", "complete"]:
				_leave_to("CC02", program.control_core.receiver_reassignment.scene)
		_:
			if id == "receipt" and not displayed_history.is_empty():
				_inspect_receipt(displayed_history)
			super.operate(id)
			if id in ["left", "right"]:
				gate_blade.rotation.y = .58 if model.diverter == "left" else -.58

func _receipt_at(id: String) -> Dictionary:
	if model.receipts.is_empty():
		return {}
	return displayed_history if id == "receipt" else model.receipts.back()

func _inspect_receipt(receipt: Dictionary) -> void:
	super._inspect_receipt(receipt)
	_observe(receipt)

func _observe(receipt: Dictionary) -> void:
	if not receipt.is_empty():
		evidence[receipt.attempt_id] = receipt

func scan(id: String) -> void:
	if leaving:
		return
	var payload := {}
	var key := ""
	var values := []
	match id:
		"carrier":
			payload = model.carrier()
			if not payload.is_empty() and carrier.visible and model.phase == "dispatch":
				key = "SCAN CARRIER"
				values = [payload.origin, payload.service_class]
		"authority":
			payload = {"authority": model.authority, "revision": model.revision}
			key = "SCAN AUTHORITY"
			values = [model.authority]
		"receiver_left", "receiver_right":
			var condition: String = Dispatch.MAPPINGS[model.authority][id.trim_prefix("receiver_")]
			payload = {"evaluated_attribute": model.authority, "receiver_condition": condition}
			key = "SCAN RECEIVER"
			values = [model.authority, condition]
		"receipt", "latest_receipt":
			payload = _receipt_at(id)
			if not payload.is_empty():
				_observe(payload)
				key = "SCAN RECEIPT"
				values = [payload.revision, payload.evaluated_attribute, payload.outcome]
	if key.is_empty():
		return
	var unchanged: bool = scan_cache.get(id) == payload
	scan_cache[id] = payload.duplicate(true)
	caption(scanner_line, "SCAN UNCHANGED" if unchanged else key, [] if unchanged else values)
	scanner_line.show()
	scan_timeout.start()
	telemetry.record("scanner_used", {"cue_id": id, "unchanged": unchanged, "evidence": payload})

func request_help() -> void:
	if leaving:
		return
	help_tier = 1
	for current in evidence.values():
		if current.revision != model.revision:
			continue
		for earlier in evidence.values():
			if earlier.revision >= current.revision:
				continue
			help_tier = maxi(2, help_tier)
			if earlier.carrier.origin == current.carrier.origin and earlier.carrier.service_class == current.carrier.service_class:
				help_tier = 3
	telemetry.record("ai_help_requested", {"evidence_ids": evidence.keys()})
	caption(help_plate, "HELP %d" % help_tier)
	telemetry.record("ai_help_delivered", {"tier": help_tier, "evidence_ids": evidence.keys()})

func _leave(replay: bool) -> void:
	_leave_to("CC01" if replay else "MB01", program.control_core.chapter.scene if replay else HUB)

func _leave_to(destination: String, scene: String) -> void:
	leaving = true
	telemetry.record("chapter_return", {"destination_slot": destination, "completed": model.phase == "complete"})
	telemetry.record("chapter_exited", {"destination_slot": destination, "completed": model.phase == "complete",
		"phase": model.phase, "attempt_in_flight": model.active.get("attempt_id", "")})
	telemetry.finished = true
	telemetry.detach_for_transition()
	program.entry_source = "CC01"
	get_tree().change_scene_to_file.call_deferred(scene)

func _notification(what: int) -> void:
	super._notification(what)
	if what == NOTIFICATION_WM_CLOSE_REQUEST and telemetry != null and not leaving:
		leaving = true
		telemetry.record("chapter_exited", {"completed": model.phase == "complete", "phase": model.phase,
			"attempt_in_flight": model.active.get("attempt_id", "")})
		telemetry.finished = true
		var deadline := Time.get_ticks_msec() + 3000
		while not telemetry.session_closed and Time.get_ticks_msec() < deadline:
			await get_tree().process_frame
		get_tree().quit()

func _exit_tree() -> void:
	if is_instance_valid(telemetry):
		if not telemetry.detached:
			telemetry.queue_free()
		get_tree().auto_accept_quit = previous_quit
