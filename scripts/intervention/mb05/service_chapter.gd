extends "res://scripts/intervention/mb05/service_gallery.gd"

const Definition := preload("res://scripts/program/mission_definition.gd")
const Program := preload("res://scripts/program/module_bay_program.gd")
const Localizer := preload("res://scripts/localization/station_localization.gd")
const LanguageSelector := preload("res://scripts/localization/language_selector.gd")
const Device := preload("res://scripts/intervention/interactables/cascade_device.gd")
const StationAudio := preload("res://scripts/intervention/cascade_audio.gd")
const Trace := preload("res://scripts/intervention/cascade_telemetry.gd")
enum Phase { MISSION_ACTIVE, COMPLETE }

class ServiceOperator extends "res://scripts/intervention/cascade_player.gd":
	func attempt_placement() -> void:
		var focus = target()
		if focus != null and focus.get("interaction_id") in ["return_ops", "enter_mb06", "support"]:
			return
		super.attempt_placement()

var phase := Phase.MISSION_ACTIVE
var definition := Definition.new()
var program: Program
var localization: Localizer
var language_selector: LanguageSelector
var telemetry: Trace
var audio: StationAudio
var scanner: Device
var ai_station: Label3D
var objective: Label
var mb06_entry: Label3D
var scan_signatures := {}
var observations := {}
var help_level := 0
var _confirmed := false
var _sector_online := false
var _handling_window_close := false
var _previous_auto_accept_quit := true
var _closing := false
var _service_indicators: Array[MeshInstance3D] = []
var _confirmation: AudioStreamPlayer
var _linked_rotor: Node3D

func _ready() -> void:
	definition.read("res://config/missions/mb05.json")
	program = get_node_or_null("/root/ModuleBayProgram")
	if program == null:
		program = Program.new()
		program.name = "ModuleBayProgram"
		program.configure()
		add_child(program)
		program.reparent.call_deferred(get_tree().root)
	if not program.available("MB05"):
		get_tree().change_scene_to_file.call_deferred("res://scenes/main/power_coupling_cascade.tscn")
		return
	var source := program.entry_source
	var cursor := int(program.configuration_cursors.get("MB05", 0))
	start_family = program.next_configuration("MB05", definition.data.configuration_order)
	localization = Localizer.new()
	add_child(localization)
	if not program.locale.is_empty():
		localization.set_locale(program.locale)
	program.locale = localization.locale
	localization.locale_changed.connect(_locale_changed)
	telemetry = Trace.new()
	telemetry.content_id = definition.data.mission_id
	telemetry.app_version = definition.data.app_version
	telemetry.game_version = definition.data.version
	telemetry.base_url = "http://127.0.0.1:1/api/v2/research-station"
	telemetry.context_provider = _context
	add_child(telemetry)
	audio = StationAudio.new()
	add_child(audio)
	super._ready()
	player.carry_anchor.position = Vector3(.46, -.51, -.87)
	telemetry.record("chapter_entered", {"source_slot": source, "replay": "MB05" in program.completed,
		"cursor_before": cursor, "cursor_after": program.configuration_cursors.MB05})
	for entry in model.events():
		_forward(entry)
	model.raw_event.connect(_forward)
	_build_support()
	_build_chapter_hud(source)
	_previous_auto_accept_quit = get_tree().auto_accept_quit
	get_tree().auto_accept_quit = false
	_handling_window_close = true

func _standalone() -> bool:
	return false

func _make_player() -> CharacterBody3D:
	return ServiceOperator.new()

func _process(delta: float) -> void:
	if player == null:
		return
	super._process(delta)
	if _sector_online:
		_linked_rotor.rotate_z(delta * 9.0)
	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and scanner != null and player.held == scanner:
		var target = player.target()
		if target is Fixture and not target.id in ["return_ops", "support"]:
			prompt_label.text += "   /   " + localization.text("mb05.scan.action")

func _phrase(value: String, values: Dictionary = {}) -> String:
	return localization.text(value if value.begins_with("mb05.") or value.begins_with("mb06.") or value.begins_with("interaction.") else "mb05.world." + value, values) if not value.is_empty() else ""

func _locale_changed(code: String) -> void:
	program.remember_locale(code)
	for child in get_children():
		if child is Label3D and child.has_meta("source_phrase") and not child.has_meta("localization_key"):
			child.text = _phrase(child.get_meta("source_phrase"))
	_refresh()
	telemetry.record("chapter_locale_changed", {"locale": code})

func _context() -> Dictionary:
	return {"program_slot": "MB05", "locale": localization.locale, "family_id": start_family,
		"configuration_id": start_family, "content_version": definition.data.version,
		"mission_state": Phase.keys()[phase]}

func _forward(entry: Dictionary) -> void:
	var data: Dictionary = entry.data
	if entry.event_type == "mission_completed":
		phase = Phase.COMPLETE
	telemetry.record(entry.event_type, data.merged({"model_event_index": entry.event_index,
		"run_id": entry.run_id, "control_revision": entry.control_revision}))

func _run_test(mode: String) -> void:
	await super._run_test(mode)
	if not completed or _confirmed:
		return
	_confirmed = true
	program.complete("MB05")
	localization.bind_label(objective, definition.data.completion_key)
	for indicator in _service_indicators:
		indicator.material_override = palette.flow
		await get_tree().create_timer(.13).timeout
	_confirmation.play()
	_sector_online = true
	_refresh_mb06_entry()
	telemetry.record("sector_service_online", {"test_uuid": model.retained_evidence().test_uuid})

func operate(id: String) -> void:
	if _closing:
		return
	if id == "enter_mb06":
		if not running and (not completed or _sector_online) and program.available("MB06"):
			program.enter("MB06", self)
		return
	if id == "return_ops":
		if not running and (not completed or _sector_online):
			telemetry.record("chapter_return", {"destination_slot": "MB04", "completed": completed})
			program.enter("MB04", self)
		return
	if id == "support":
		request_help()
		return
	super.operate(id)
	if id in ["feeder", "pump", "manifold", "protection"]:
		_observe(id)

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and _handling_window_close and not _closing:
		_close_chapter()
	super._notification(what)

func _exit_tree() -> void:
	if _handling_window_close:
		get_tree().auto_accept_quit = _previous_auto_accept_quit

func _close_chapter() -> void:
	_closing = true
	telemetry.record("chapter_exit", {"completed": completed})
	telemetry.finished = true
	var deadline := Time.get_ticks_msec() + 2000
	while not telemetry.session_closed and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	get_tree().quit()

func _observe(id: String) -> void:
	var receipt := model.retained_evidence()
	if not receipt.is_empty() and not receipt.previous:
		var witnesses: Dictionary = observations.get(receipt.test_uuid, {})
		witnesses["power" if id in ["feeder", "contact", "route", "feeder_load"] else "cooling" if id in ["pump", "manifold", "bypass", "pump_restart", "circulation"] else "drive"] = true
		observations[receipt.test_uuid] = witnesses

func _relationship(receipt: Dictionary) -> String:
	if receipt.sequence.has("main_contact_released"):
		return "release"
	if receipt.sequence.has("main_outgoing_dropped"):
		return "outgoing"
	if receipt.cooling.pump_sustained and receipt.cooling.bypass_flow > 0:
		return "diversion"
	return ""

func scan_status_for(id: String) -> String:
	var receipt := model.retained_evidence()
	if receipt.is_empty():
		return "mb05.scan.none"
	if receipt.previous:
		return "mb05.scan.previous"
	var relationship := _relationship(receipt)
	if id in ["feeder", "contact", "route", "feeder_load"]:
		return "mb05.scan.power_" + (relationship if not relationship.is_empty() else "steady")
	if id in ["pump", "manifold", "bypass", "pump_restart", "circulation"]:
		return "mb05.scan.cooling_" + ("loss" if receipt.sequence.has("pump_supply_dropped") else
			"diversion" if relationship == "diversion" else "steady" if receipt.cooling.pump_sustained else "idle")
	return "mb05.scan.drive_" + ("permit" if receipt.cooling.thermal_permit else "hold")

func resolve_scan(id: String, diagnostic: String) -> Dictionary:
	var signature := [diagnostic, model.state().revision]
	var unchanged: bool = scan_signatures.get(id, []) == signature
	scan_signatures[id] = signature
	_observe(id)
	return {"readout": "mb05.scan.unchanged" if unchanged else diagnostic, "unchanged": unchanged}

func request_help() -> void:
	var receipt := model.retained_evidence()
	var witnesses: Dictionary = observations.get(receipt.get("test_uuid", ""), {})
	var relationship := "" if receipt.is_empty() or receipt.previous else _relationship(receipt)
	help_level = 1
	if not relationship.is_empty() and (witnesses.has("power") or witnesses.has("cooling")):
		help_level = 3 if witnesses.has_all(["power", "cooling"]) else 2
	var guidance := "mb05.help.1" if help_level == 1 else "mb05.help.%d.%s" % [help_level, relationship]
	var detail := {"help_level": help_level, "guidance_key": guidance,
		"test_uuid": receipt.get("test_uuid", ""), "observed_subsystems": witnesses.keys()}
	telemetry.record("help_requested", {"test_uuid": detail.test_uuid}, null, "DIAGNOSTIC_AI")
	localization.bind_label(ai_station, guidance)
	telemetry.record("help_delivered", detail, null, "DIAGNOSTIC_AI")

func begin_action(_action: String, _object: String, _target: String, _angle: int, _subsystem: String, _tool: String) -> void:
	pass

func inspect_subsystem(target: Node) -> void:
	if target is Fixture and target.id in ["feeder", "pump", "manifold", "protection"]:
		operate(target.id)

func _bind_inputs() -> void:
	super._bind_inputs()
	for mapping in [["language", KEY_L], ["inspect", KEY_E], ["put_down", KEY_Q]]:
		if not InputMap.has_action(mapping[0]):
			InputMap.add_action(mapping[0])
		var key := InputEventKey.new()
		key.physical_keycode = mapping[1]
		if not InputMap.action_has_event(mapping[0], key):
			InputMap.action_add_event(mapping[0], key)
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	if not InputMap.action_has_event("place", click):
		InputMap.action_add_event("place", click)

func _build_support() -> void:
	_solid(Vector3(-3.85, .49, 2.52), Vector3(.64, .98, .50), "trim")
	_label("mb05.scan.dock", Vector3(-3.85, .79, 2.80), .0027)
	scanner = Device.new()
	scanner.kind = "scanner"
	scanner.interaction_id = "DIAGNOSTIC_SCANNER"
	scanner.bay = self
	scanner.position = Vector3(-3.85, .99, 2.52)
	scanner.resolve_scan_readout = resolve_scan
	add_child(scanner)
	_box(Vector3(0, .17, 0), Vector3(.32, .17, .40), "panel", scanner)
	_box(Vector3(0, .22, .205), Vector3(.29, .11, .025), "dark", scanner)
	scanner.screen.position.z = .23
	scanner.screen.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	scanner.screen.width = 335
	scanner.screen.pixel_size = .0008
	_solid(Vector3(3.88, .84, 2.46), Vector3(1.30, 1.68, .40), "panel")
	_label("mb05.help.console", Vector3(3.88, 1.57, 2.70), .0031)
	ai_station = _label("", Vector3(3.88, 1.18, 2.69), .00275)
	ai_station.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ai_station.width = 420
	localization.bind_label(ai_station, "mb05.help.idle")
	_fixture("support", "mb05.help.request", Vector3(3.88, 1.27, 2.73), Vector3(1.21, .88, .15))
	_solid(Vector3(-1.55, .62, 3.25), Vector3(.90, 1.24, .32), "panel")
	_label("mb05.ops.return_plate", Vector3(-1.55, 1.05, 3.45), .0030)
	_fixture("return_ops", "mb05.ops.return", Vector3(-1.55, 1.05, 3.48), Vector3(.86, .43, .16))
	_solid(Vector3(1.55, .62, 3.25), Vector3(.90, 1.24, .32), "panel")
	mb06_entry = _label("", Vector3(1.55, 1.05, 3.45), .0026)
	_fixture("enter_mb06", "", Vector3(1.55, 1.05, 3.48), Vector3(.86, .43, .16))
	_refresh_mb06_entry()

func _refresh_mb06_entry() -> void:
	var key := "mb06.entry_available" if program.available("MB06") else "mb06.entry_locked"
	fixtures.enter_mb06.caption = key
	localization.bind_label(mb06_entry, key)

func _build_chapter_hud(source: String) -> void:
	var panel := prompt_label.get_parent()
	for index in range(3):
		var line := Label.new()
		line.position = Vector2(25, [18, 49, 76][index])
		line.add_theme_font_size_override("font_size", [23, 15, 15][index])
		line.add_theme_color_override("font_outline_color", Color("14232a"))
		line.add_theme_constant_override("outline_size", 4)
		panel.add_child(line)
		var key: String = [definition.data.title_key, definition.data.objective_key, "mb05.transition" if source == "MB04" else ""][index]
		localization.bind_label(line, key)
		if index == 1:
			objective = line
		if index == 2:
			get_tree().create_timer(7.0).timeout.connect(line.hide)
	language_selector = LanguageSelector.new()
	language_selector.localization = localization
	add_child(language_selector)

func _build_palette() -> void:
	super._build_palette()
	for entry in [["floor", "222d35", .10], ["panel", "293843", .32], ["trim", "64747d", .42],
		["metal", "d3dfdc", .56], ["wall", "323e49", .12], ["handle", "d9a154", .22]]:
		var material: StandardMaterial3D = palette[entry[0]]
		material.albedo_color = Color(entry[1])
		material.metallic = entry[2]

func _build_room() -> void:
	super._build_room()
	_box(Vector3(0, 3.35, 0), Vector3(10, .20, 11), "panel")
	for side in [-1, 1]:
		_box(Vector3(side * 4.76, .22, 0), Vector3(.27, .37, 10.7), "trim")
		_box(Vector3(side * .92, .012, 1.35), Vector3(.055, .02, 7.20), "handle")
		for z in [-4.25, 0.0, 4.25]:
			_box(Vector3(side * 4.80, 1.76, z), Vector3(.35, 3.24, .36), "trim")
			_box(Vector3(side * 2.35, 3.21, z), Vector3(1.62, .065, .14), "supply")
	_confirmation = AudioStreamPlayer.new()
	_confirmation.volume_db = -8
	add_child(_confirmation)

func _build_feeder() -> void:
	super._build_feeder()
	rating_plate.position.z = -.84
	rating_plate.pixel_size = .0021
	_cabinet_frame(-2.60, -1.30, 3.4)
	for at in [Vector3(-3.47, 1.76, -.98), Vector3(-1.74, 1.73, -.98)]:
		for side in [-1, 1]:
			_box(at + Vector3(side * .39, 0, 0), Vector3(.075, .52, .15), "metal")
	for x in [-3.82, -3.68, -3.54, -3.40]:
		_box(Vector3(x, .60, -.99), Vector3(.06, .18, .09), "dark")

func _build_cooling() -> void:
	super._build_cooling()
	_cabinet_frame(2.60, -1.30, 3.4)
	_motor_ring(Vector3(1.66, 1.78, -.93), .43)
	for z in [-1.90, -3.2, -4.27]:
		_box(Vector3(3.84, .075, z), Vector3(.35, .15, .08), "trim")

func _build_drive() -> void:
	super._build_drive()
	_cabinet_frame(0.0, -4.94, 4.5)
	_motor_ring(Vector3(0, 1.82, -4.66), .45)
	_linked_rotor = _wheel(Vector3(.87, 1.82, -4.60), .25)
	for x in [-1.83, -1.69, -1.55]:
		_service_indicators.append(_box(Vector3(x, 2.29, -4.62), Vector3(.10, .075, .08), "dark"))
	for x in [-1.07, 1.07]:
		_box(Vector3(x, .28, -4.47), Vector3(.22, .45, .27), "trim")

func _cabinet_frame(x: float, z: float, width: float) -> void:
	_box(Vector3(x, 2.50, z), Vector3(width + .07, .12, .61), "trim")
	_box(Vector3(x, .19, z), Vector3(width, .30, .62), "trim")
	for side in [-1, 1]:
		_box(Vector3(x + side * (width * .5 - .055), 1.28, z + .25), Vector3(.09, 2.35, .13), "trim")

func _motor_ring(at: Vector3, radius: float) -> void:
	var mesh := MeshInstance3D.new()
	var ring := TorusMesh.new()
	ring.inner_radius = radius - .065
	ring.outer_radius = radius
	ring.rings = 24
	ring.ring_segments = 8
	mesh.mesh = ring
	mesh.material_override = palette.trim
	mesh.position = at
	mesh.rotation.x = PI / 2
	add_child(mesh)

func _build_sounds() -> void:
	super._build_sounds()
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = 22050
	var frames := 17000
	var pcm := PackedByteArray()
	pcm.resize(frames * 2)
	for index in range(frames):
		var time := float(index) / stream.mix_rate
		var envelope := minf(1.0, time * 32.0) * pow(1.0 - float(index) / frames, 1.5)
		var chord := .50 * sin(TAU * 196.0 * time) + .29 * sin(TAU * 293.66 * time) + .21 * sin(TAU * 392.0 * time)
		pcm.encode_s16(index * 2, int(chord * envelope * 12500.0))
	stream.data = pcm
	_confirmation.stream = stream
