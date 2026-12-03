extends "res://scripts/intervention/mb06/transfer_gallery.gd"

const Definition := preload("res://scripts/program/mission_definition.gd")
const Program := preload("res://scripts/program/module_bay_program.gd")
const Localizer := preload("res://scripts/localization/station_localization.gd")
const LanguageSelector := preload("res://scripts/localization/language_selector.gd")
const Trace := preload("res://scripts/intervention/cascade_telemetry.gd")
const HUB := "res://scenes/main/power_coupling_cascade.tscn"
const WITNESSES := {
	"primary": "reference", "reference": "reference", "auxiliary": "output", "start": "output",
	"support": "support", "support_setting": "support", "compatibility": "coupler", "pilot": "coupler",
	"handoff": "coupler", "continuity": "guard", "guard": "guard", "mode": "reference",
	"circulation": "loads", "diagnostics": "loads", "receipts": "receipt"
}

enum Phase { MISSION_ACTIVE, COMPLETE }

var definition := Definition.new()
var phase := Phase.MISSION_ACTIVE
var program: Program
var localization: Localizer
var telemetry: Trace
var objective: Label
var scan_line: Label
var help_screen: Label3D
var lights: Array[MeshInstance3D] = []
var station_tone: AudioStreamPlayer
var scan_signatures := {}
var observations := {}
var previous_quit := true
var owns_quit := false
var leaving := false
var scan_timeout: Timer

func _standalone() -> bool:
	return false

func _ready() -> void:
	definition.read("res://config/missions/mb06.json")
	program = get_node_or_null("/root/ModuleBayProgram")
	if program == null:
		program = Program.new()
		program.name = "ModuleBayProgram"
		program.configure()
		add_child(program)
		program.reparent.call_deferred(get_tree().root)
	if not program.available("MB06"):
		get_tree().change_scene_to_file.call_deferred(HUB)
		return
	var cursor := int(program.configuration_cursors.get("MB06", 0))
	var replay := program.module_bay_completed()
	start_family = program.next_configuration("MB06", definition.data.configuration_order)
	localization = Localizer.new()
	add_child(localization)
	if not program.locale.is_empty():
		localization.set_locale(program.locale)
	program.remember_locale(localization.locale)
	telemetry = Trace.new()
	telemetry.content_id = definition.data.mission_id
	telemetry.app_version = definition.data.app_version
	telemetry.game_version = definition.data.version
	telemetry.base_url = "http://127.0.0.1:1/api/v2/research-station"
	telemetry.context_provider = _context
	# Keep the HTTPRequest in the tree across scene return, including an in-flight batch.
	get_tree().root.add_child.call_deferred(telemetry)
	super._ready()
	_build_chapter()
	localization.locale_changed.connect(_locale_changed)
	telemetry.record("chapter_entered", {"source_slot": program.entry_source, "replay": replay,
		"cursor_before": cursor, "cursor_after": program.configuration_cursors.MB06})
	if replay:
		telemetry.record("chapter_replayed")
	for entry in model.events():
		_forward(entry)
	model.raw_event.connect(_forward)
	previous_quit = get_tree().auto_accept_quit
	get_tree().auto_accept_quit = false
	owns_quit = true

func _context() -> Dictionary:
	return {"program_slot": "MB06", "locale": localization.locale, "family_id": start_family,
		"configuration_id": start_family, "content_version": definition.data.version,
		"mission_state": Phase.keys()[phase]}

func _forward(entry: Dictionary) -> void:
	telemetry.record(entry.event_type, entry.data.merged({"model_event_index": entry.event_index,
		"run_id": entry.run_id, "control_revision": entry.revision}))

func _ui(value: String) -> String:
	if value.begins_with("cc01."):
		return localization.text(value)
	return localization.text("mb06.world." + value) if not value.is_empty() else ""

func _locale_changed(code: String) -> void:
	program.remember_locale(code)
	for child in get_children():
		if child is Label3D and child.has_meta("transfer_caption") and not child.has_meta("localization_key"):
			child.text = _ui(child.get_meta("transfer_caption"))
	_refresh()
	if running:
		_paint_machines()
	telemetry.record("chapter_locale_changed", {"locale": code})

func _process(delta: float) -> void:
	if player != null:
		super._process(delta)

func _unhandled_input(event: InputEvent) -> void:
	if player == null or leaving or Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return
	if event.is_action_pressed("mb06_scan"):
		var target = player.target()
		if target is Fixture and WITNESSES.has(target.id):
			scan(target.id)
			get_viewport().set_input_as_handled()

func _build_input() -> void:
	super._build_input()
	for mapping in [["language", KEY_L], ["mb06_scan", KEY_E]]:
		if not InputMap.has_action(mapping[0]):
			InputMap.add_action(mapping[0])
		var key := InputEventKey.new()
		key.physical_keycode = mapping[1]
		if not InputMap.action_has_event(mapping[0], key):
			InputMap.action_add_event(mapping[0], key)

func _build_chapter() -> void:
	var hud := prompt_label.get_parent()
	for i in range(4):
		var line := Label.new()
		line.position = Vector2(22, [16, 48, 74, 107][i])
		line.add_theme_font_size_override("font_size", 23 if i == 0 else 16)
		line.add_theme_color_override("font_outline_color", Color("14232a"))
		line.add_theme_constant_override("outline_size", 5)
		hud.add_child(line)
		match i:
			0: localization.bind_label(line, definition.data.title_key)
			1:
				objective = line
				localization.bind_label(line, definition.data.objective_key)
			2:
				if program.entry_source == "MB05":
					localization.bind_label(line, "mb06.transition")
					get_tree().create_timer(8.0).timeout.connect(line.hide)
			3: scan_line = line
	scan_timeout = Timer.new()
	scan_timeout.one_shot = true
	scan_timeout.wait_time = 6.0
	scan_timeout.timeout.connect(scan_line.hide)
	add_child(scan_timeout)
	var selector := LanguageSelector.new()
	selector.localization = localization
	add_child(selector)
	_solid(Vector3(-3.30, .70, 2.22), Vector3(1.36, 1.40, .35), "case")
	help_screen = _label("", Vector3(-3.30, 1.16, 2.43), .0025)
	help_screen.width = 475
	help_screen.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	localization.bind_label(help_screen, "mb06.help.idle")
	_fixture("help", "AI HELP", Vector3(-3.30, 1.16, 2.49), Vector3(1.33, .54, .18))
	_solid(Vector3(3.30, .70, 2.22), Vector3(1.36, 1.40, .35), "case")
	var return_label := _label("", Vector3(3.30, 1.13, 2.43), .0026)
	localization.bind_label(return_label, "mb06.ops.complete" if program.module_bay_completed() else "mb06.ops.return")
	labels.return_console = return_label
	_fixture("return_ops", "RETURN TO OPERATIONS", Vector3(3.30, 1.13, 2.49), Vector3(1.34, .48, .18))
	var gate := _label("", Vector3(0, 1.45, 4.30), .0035)
	gate.rotation.y = PI
	_fixture("control_core", "", Vector3(0, 1.45, 4.24), Vector3(2.3, .65, .18))
	var refresh_gate := func():
		var key := "cc01.entry_locked"
		if program.control_core_available():
			key = "cc01.replay" if program.control_core_completed else "cc01.entry"
		localization.bind_label(gate, key)
		for fixture in get_children():
			if fixture is Fixture and fixture.id == "control_core":
				fixture.caption = key
	refresh_gate.call()
	program.progression_changed.connect(refresh_gate)
	station_tone = AudioStreamPlayer.new()
	station_tone.stream = sounds.confirmed
	add_child(station_tone)

func operate(id: String) -> void:
	if leaving:
		return
	if id == "control_core":
		if not running and not startup_active and program.control_core_available():
			leaving = true
			program.enter_control_core(self)
		return
	if id == "return_ops":
		if not running and not startup_active:
			leaving = true
			telemetry.record("chapter_return", {"destination_slot": "MB01", "completed": completed})
			program.enter("MB01", self)
		return
	if id == "help":
		request_help()
		return
	super.operate(id)
	if id in ["primary", "auxiliary", "support", "continuity", "circulation", "diagnostics", "receipts"]:
		_observe(id, model.receipt())

func _observe(id: String, receipt: Dictionary) -> void:
	if receipt.is_empty() or receipt.previous or running:
		return
	var witnesses: Dictionary = observations.get_or_add(receipt.test_uuid, {})
	witnesses[WITNESSES[id]] = true

func _relationship(receipt: Dictionary, scope := "") -> String:
	match receipt.get("outcome", ""):
		"compatibility_mismatch": return "interlock"
		"support_insufficient":
			if receipt.sequence.has("rollback_restored"):
				return "guard" if scope in ["loads", "guard"] else "support"
		"reference_lost":
			if receipt.mode == "live" and receipt.primary_reference_initial == "present":
				return "reference"
		"pilot_accepted": return "pilot"
		"full_service_confirmed": return "service"
	return "recorded"

func scan(id: String) -> Dictionary:
	var receipt := model.receipt()
	var scope: String = WITNESSES[id]
	var reading := "none" if receipt.is_empty() else "previous" if receipt.previous else _relationship(receipt, scope)
	var related: Array = {"interlock": ["coupler", "output", "receipt"], "reference": ["reference", "loads", "output", "receipt"],
		"support": ["support", "output", "coupler", "receipt"], "guard": ["guard", "loads"],
		"pilot": ["coupler", "output", "loads", "receipt"], "service": ["reference", "loads", "output", "receipt"]}.get(reading, [])
	if not related.is_empty() and not scope in related:
		reading = "recorded"
	if running:
		reading = "active"
	var signature := [reading, model.state().revision, receipt.get("test_uuid", ""), visible_step]
	var unchanged: bool = scan_signatures.get(id, []) == signature
	scan_signatures[id] = signature
	_observe(id, receipt)
	var key := "mb06.scan." + ("unchanged" if unchanged else reading)
	localization.bind_label(scan_line, key)
	scan_line.show()
	scan_timeout.start()
	var detail := {"target": id, "witness": scope, "guidance_key": key, "unchanged": unchanged,
		"test_uuid": receipt.get("test_uuid", "")}
	telemetry.record("scanner_result", detail, null, id)
	return detail

func request_help() -> int:
	var receipt := model.receipt()
	var witnesses: Dictionary = observations.get(receipt.get("test_uuid", ""), {})
	var level := 1
	if not receipt.is_empty() and not receipt.previous and not running and not witnesses.is_empty():
		level = 2
		var relation := _relationship(receipt)
		var pairs: Dictionary = {"interlock": ["output", "coupler"], "support": ["output", "support"],
			"reference": ["reference", "output"], "pilot": ["coupler", "loads"], "service": ["loads", "reference"]}
		if (pairs.has(relation) and witnesses.has_all(pairs[relation])) or (
			relation == "support" and witnesses.has_all(["guard", "loads"])):
			level = 3
	var relationship := _relationship(receipt, "guard" if witnesses.has_all(["guard", "loads"]) else "")
	var key := "mb06.help.1" if level == 1 else "mb06.help.%d.%s" % [level, relationship]
	if level == 2:
		key = "mb06.help.2"
	var args := {"test": str(receipt.get("test_uuid", "")).get_slice(":", 1)}
	var detail := {"help_level": level, "guidance_key": key, "test_uuid": receipt.get("test_uuid", ""),
		"observed_witnesses": witnesses.keys()}
	telemetry.record("help_requested", detail, null, "DIAGNOSTIC_AI")
	localization.bind_label(help_screen, key, args)
	telemetry.record("help_delivered", detail, null, "DIAGNOSTIC_AI")
	return level

func _run_test(kind: String) -> void:
	await super._run_test(kind)
	if not completed or phase == Phase.COMPLETE:
		return
	phase = Phase.COMPLETE
	program.complete("MB06")
	var receipt := model.receipt("full_service")
	telemetry.record("module_bay_completed", {"test_uuid": receipt.test_uuid, "loads": receipt.final_loads,
		"primary_isolated": receipt.primary_isolated, "previous": receipt.previous})
	localization.bind_label(objective, definition.data.completion_key)
	scan_line.hide()
	localization.bind_label(labels.return_console, "mb06.ops.complete")
	station_tone.play()
	for light in lights:
		light.material_override = materials.auxiliary
	await get_tree().create_timer(.9).timeout
	for light in lights:
		light.material_override = materials.metal

func _play(id: String, at: Vector3) -> void:
	if id != "confirmed":
		super._play(id, at)

func _present(step: String, result: Dictionary) -> void:
	super._present(step, result)
	match step:
		"guard_path_retook_load", "guard_path_active":
			_play("guard_transfer", guard_flag.global_position)
		"useful_support_insufficient":
			_play("support_warning", support_column.global_position)
		"rollback_restored":
			_play("contact", primary_bus_flag.global_position)

func _build_audio() -> void:
	super._build_audio()
	sounds.guard_transfer = sounds.startup
	sounds.support_warning = sounds.interlock

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and owns_quit and not leaving:
		_close_chapter()

func _close_chapter() -> void:
	leaving = true
	var test_in_flight := running
	while running or startup_active:
		await get_tree().process_frame
	telemetry.record("chapter_exit", {"completed": completed, "test_in_flight": test_in_flight})
	telemetry.finished = true
	var deadline := Time.get_ticks_msec() + 2000
	while not telemetry.session_closed and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	get_tree().quit()

func _exit_tree() -> void:
	if is_instance_valid(telemetry) and not telemetry.detached:
		telemetry.queue_free()
	if owns_quit:
		get_tree().auto_accept_quit = previous_quit

func _build_palette() -> void:
	super._build_palette()
	materials.trim.metallic = .5
	materials.metal.metallic = .65
	materials.case.albedo_color = Color("22303c")
	materials.lever.albedo_color = Color("efae59")

func _build_room() -> void:
	super._build_room()
	labels.sector.position = Vector3(0, 2.64, -.18)
	labels.sector.pixel_size = .0043
	_box(Vector3(0, 3.26, 0), Vector3(10.5, .19, 11.5), "case")
	for z in [-4.2, -.6, 3.2]:
		_box(Vector3(0, 3.07, z), Vector3(10.3, .18, .23), "trim")
		for side in [-1, 1]:
			_box(Vector3(side * 5.06, 1.55, z), Vector3(.23, 3.10, .25), "trim")
			lights.append(_box(Vector3(side * 2.9, 2.96, z), Vector3(1.45, .045, .12), "metal"))

func _build_sources() -> void:
	super._build_sources()
	for x in [-3.69, 3.69]:
		_box(Vector3(x, 2.28, -.72), Vector3(2.97, .16, .72), "trim")
		for side in [-1, 1]:
			_box(Vector3(x + side * 1.42, 1.13, -.45), Vector3(.09, 2.1, .16), "trim")
			_box(Vector3(x + side * .95, .19, -.31), Vector3(.48, .19, .19), "trim")
	labels.auxiliary_title.position.x = 3.60
	labels.auxiliary_title.pixel_size = .0046
	primary_bus_flag.position = Vector3(-3.92, 1.84, -.32)
	_ring(auxiliary_wheel.position, .27)
	var contact_base := Vector3(-2.38, 1.49, -.30)
	for x in [-.23, .23]:
		_box(contact_base + Vector3(x, 0, 0), Vector3(.11, .16, .13), "lever")
	labels.primary_blade = _box(contact_base + Vector3(-.19, 0, .06), Vector3(.42, .06, .10), "metal")
	routes.support.append(_box(Vector3(4.88, .60, -.37), Vector3(.09, .45, .13), "dark"))
	labels.bus_witness = _label("", Vector3(-3.96, 1.98, -.38), .0030)

func _build_transfer() -> void:
	super._build_transfer()
	_box(Vector3(0, .10, -.51), Vector3(3.02, .15, .72), "trim")
	for x in [-.38, .38]:
		_box(Vector3(x, 1.73, -.15), Vector3(.13, .15, .12), "lever")
	_ring(pilot_wheel.position, .17)
	for z in [-.75, -2.0, -3.15]:
		_box(Vector3(1.63, .06, z), Vector3(.24, .12, .07), "trim")
	labels.guard_eligibility = _label("", Vector3(0, 2.30, -.13), .0031)

func _build_loads() -> void:
	super._build_loads()
	for id in Model.LOADS:
		var view: Dictionary = load_views[id]
		var x: float = view.origin - .52
		_ring(view.rotor.position, .37 if id == "circulation" else .29)
		for side in [-1, 1]:
			_box(Vector3(x + side * 1.58, 1.45, -4.46), Vector3(.10, 2.73, .15), "trim")
		view.status = _label("", Vector3(x + .52, 1.64, -4.44), .00265)
		_fixture(id, "INSPECT LOAD", Vector3(x, 2.12, -4.20), Vector3(2.8, .90, .22))
	_fixture("receipts", "INSPECT RECEIPTS", Vector3(0, .68, -4.21), Vector3(7.48, .87, .24))
	_box(Vector3(0, 2.21, -4.56), Vector3(2.43, .96, .075), "trim")
	_label("REFERENCE RECEIPT", Vector3(0, 2.60, -4.48), .0032)
	receipt_views.reference = _label("", Vector3(0, 2.16, -4.48), .00235)
	for panel in receipt_views.values():
		panel.width = 950
		panel.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	labels.reference_evidence = _label("", Vector3(-3.46, .36, -.36), .0028)
	_label("PRI = PRIMARY   G = GUARD   AUX = AUXILIARY", Vector3(0, 1.39, -4.45), .0028)

func _ring(at: Vector3, radius: float) -> void:
	var rim := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = radius - .05
	torus.outer_radius = radius
	torus.rings = 20
	torus.ring_segments = 6
	rim.mesh = torus
	rim.material_override = materials.trim
	rim.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	rim.position = at
	rim.rotation.x = PI / 2
	add_child(rim)

func _paint_machines() -> void:
	super._paint_machines()
	labels.primary_blade.rotation.z = 0 if shown.primary_bus else .65
	labels.bus_witness.text = _ui("PRIMARY BUS ACTIVE" if shown.primary_bus else "PRIMARY BUS OFF")
	primary_bus_flag.material_override = materials.primary if shown.primary_bus else materials.dark
	_paint("primary", "primary" if shown.primary_bus else "dark")
	labels.guard_eligibility.text = _ui("ISOLATED REFERENCE QUALIFIED" if shown.isolated_reference and shown.capacity >= 2 else
		"ISOLATED GUARD INSUFFICIENT" if shown.mode == "isolated" else "LIVE REFERENCE SELECTED")
	var pilot := model.receipt("pilot")
	if not running and not pilot.is_empty() and not pilot.previous and pilot.outcome == "pilot_accepted":
		labels.pilot.text = _ui("PILOT ONLY")
	var reference := model.receipt("reference")
	labels.reference_evidence.text = ""
	_show_receipt("reference", reference)
	if not reference.is_empty() and reference.outcome == "reference_lost" and shown.primary_bus and not running:
		labels.reference_evidence.text = _ui("LIVE REFERENCE LOST UNDER PROBE")
	for id in Model.LOADS:
		var owner: String = shown.owners[id]
		load_views[id].status.text = _ui("SUPPLIED / OPERATING / GUARD" if owner == "continuity" else
			"UNSUPPLIED / STOPPED" if owner == "none" else "SUPPLIED / OPERATING")
