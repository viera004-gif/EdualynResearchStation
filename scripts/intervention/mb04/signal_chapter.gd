extends "res://scripts/intervention/mb04/signal_presentation.gd"

const Definition := preload("res://scripts/program/mission_definition.gd")
const Program := preload("res://scripts/program/module_bay_program.gd")
const Localizer := preload("res://scripts/localization/station_localization.gd")
const LanguageSelector := preload("res://scripts/localization/language_selector.gd")
const Operator := preload("res://scripts/intervention/cascade_player.gd")
const Device := preload("res://scripts/intervention/interactables/cascade_device.gd")
const StationAudio := preload("res://scripts/intervention/cascade_audio.gd")
const SCAN_POINTS := ["A", "B", "C", "TEST_LEVER", "ROUTE_SELECTOR", "MEASUREMENT_TAP", "DOWNSTREAM_CONNECTION", "CHANNEL_SEPARATOR"]
const SERVICE_CONTROLS := ["TEST_LEVER", "ROUTE_SELECTOR", "MEASUREMENT_TAP", "DOWNSTREAM_CONNECTION", "CHANNEL_SEPARATOR"]
enum Phase { PRE_MISSION, MISSION_ACTIVE, COMPLETE }

var definition := Definition.new()
var program: Program
var phase := Phase.PRE_MISSION
var audio: StationAudio
var language_selector: CanvasLayer
var scanner: Device
var ai_station: Device
var objective: Label
var message: Label
var confirmation: AudioStreamPlayer
var scan_signatures := {}
var observed := {}
var diagnostic_modes := {}
var help_level := 0
var last_help_ms := -1000

func _ready() -> void:
	definition.read("res://config/missions/mb04.json")
	program = get_node_or_null("/root/ModuleBayProgram")
	if program == null:
		program = Program.new()
		program.name = "ModuleBayProgram"
		program.configure()
		add_child(program)
		program.reparent.call_deferred(get_tree().root)
	if not program.available("MB04"):
		get_tree().change_scene_to_file.call_deferred("res://scenes/main/power_coupling_cascade.tscn")
		return
	var source := program.entry_source
	var override := false
	for arg in OS.get_cmdline_user_args():
		override = override or (arg.begins_with("--mb04-family=") and arg.get_slice("=", 1) in Network.FAMILIES)
	if not override:
		start_family = program.next_configuration("MB04", definition.data.configuration_order)
	localization = Localizer.new()
	add_child(localization)
	if not program.locale.is_empty():
		localization.set_locale(program.locale)
	program.locale = localization.locale
	localization.locale_changed.connect(on_locale_changed)
	telemetry.free()
	telemetry = Trace.new()
	telemetry.base_url = "http://127.0.0.1:1/api/v2/research-station"
	telemetry.app_version = definition.data.app_version
	telemetry.game_version = definition.data.version
	telemetry.context_provider = event_context
	audio = StationAudio.new()
	add_child(audio)
	super._ready()
	build_support()
	build_confirmation()
	language_selector = LanguageSelector.new()
	language_selector.localization = localization
	add_child(language_selector)
	record("chapter_entered", {"source_slot": source, "replay": "MB04" in program.completed})
	if source == "MB03":
		localization.bind_label(message, "mb04.transition")
		get_tree().create_timer(7.0).timeout.connect(func(): message.hide())

func content_version() -> String:
	return "competing_signals_phase3"

func event_context() -> Dictionary:
	return {"program_slot": "MB04", "locale": localization.locale, "session_purpose": "intervention",
		"family_id": start_family, "configuration_id": start_family, "content_version": content_version(),
		"mission_state": Phase.keys()[phase], "retained_test_uuid": retained_attempt_uuid}

func on_locale_changed(code: String) -> void:
	program.remember_locale(code)
	update_displays()
	record("chapter_locale_changed", {"locale": code})

func make_player() -> CharacterBody3D:
	return Operator.new()

func bind_inputs() -> void:
	super.bind_inputs()
	for pair in [["inspect", KEY_E], ["put_down", KEY_Q], ["language", KEY_L]]:
		if not InputMap.has_action(pair[0]):
			InputMap.add_action(pair[0])
		var key := InputEventKey.new()
		key.physical_keycode = pair[1]
		InputMap.action_add_event(pair[0], key)
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	InputMap.action_add_event("place", click)

func build_hud() -> void:
	super.build_hud()
	var panel := prompt_label.get_parent()
	var title := hud_line(panel, "mb04.title", Vector2(28, 22), 25)
	title.modulate = Color(.83, .92, .97)
	objective = hud_line(panel, "mb04.objective", Vector2(28, 56), 15)
	message = hud_line(panel, "", Vector2(28, 84), 16)
	message.modulate = Color(.97, .74, .40)
	hud_line(panel, "mb04.controls", Vector2(28, 676), 13)
	prompt_label.offset_left = -410
	prompt_label.offset_right = 410

func hud_line(panel: Node, key: String, at: Vector2, size: int) -> Label:
	var line := Label.new()
	line.position = at
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_theme_font_size_override("font_size", size)
	line.add_theme_color_override("font_shadow_color", Color(.025, .04, .065))
	line.add_theme_constant_override("shadow_offset_y", 2)
	panel.add_child(line)
	localization.bind_label(line, key)
	return line

func _process(_delta: float) -> void:
	if player == null:
		return
	var target = player.target()
	var prompt := ""
	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and target != null:
		var key: String = target.prompt()
		if key != "":
			prompt = localization.text(key)
		if player.held == scanner and scanner != null and target.interaction_id in SCAN_POINTS:
			prompt += "  /  " + word("scanner.action")
	prompt_label.text = prompt

func fixture_prompt(id: String, _fallback: String) -> String:
	if id == "ENTER_MB05":
		return "mb05.ops.enter" if program.available("MB05") else "mb05.ops.locked"
	if phase == Phase.COMPLETE and id in SERVICE_CONTROLS:
		return "mb04.prompt.locked"
	return "mb04.prompt." + id

func build_support() -> void:
	var dock_at := Vector3(-3.64, 0, 2.41)
	pedestal(dock_at, Vector3(.58, .97, .48))
	mark(dock_at + Vector3(0, .68, .26), "", "world.scanner_dock")
	scanner = device("scanner", "DIAGNOSTIC_SCANNER", dock_at + Vector3.UP * .99)
	scanner.resolve_scan_readout = resolve_scan
	box(scanner, Vector3(0, .18, 0), Vector3(.33, .17, .40), edge)
	box(scanner, Vector3(0, .065, .01), Vector3(.14, .15, .13), shell)
	box(scanner, Vector3(0, .224, .21), Vector3(.285, .108, .025), dark)
	scanner.screen.position.z = .232
	scanner.screen.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	scanner.screen.width = 335
	for side in [-1, 1]:
		box(scanner, Vector3(side * .109, .19, -.20), Vector3(.068, .068, .07), trim)
	var ai_at := Vector3(3.43, 0, 2.13)
	pedestal(ai_at + Vector3(0, 0, -.07), Vector3(.95, 1.65, .36))
	ai_station = device("ai", "DIAGNOSTIC_AI", ai_at)
	box(ai_station, Vector3(0, 1.55, .05), Vector3(.94, .66, .34), edge)
	box(ai_station, Vector3(0, 1.54, .23), Vector3(.81, .48, .045), dark)
	box(ai_station, Vector3(0, 1.15, .22), Vector3(.88, .079, .36), trim)
	box(ai_station, Vector3(.28, 1.20, .31), Vector3(.09, .036, .10), mechanism)
	ai_station.screen.position = Vector3(0, 1.54, .28)
	ai_station.screen.pixel_size = .00095
	ai_station.show_message("mb04.ai.idle")
	var ops := Vector3(-1.24, 0, 2.78)
	pedestal(ops, Vector3(.89, 1.16, .33))
	box(self, ops + Vector3(0, 1.20, .18), Vector3(.84, .29, .06), dark)
	mark(ops + Vector3(0, 1.40, .22), "", "mb04.ops.heading")
	mark(ops + Vector3(0, 1.20, .22), "", "mb04.ops.return")
	fixture("RETURN_OPERATIONS", "", ops + Vector3(0, 1.17, .21), Vector3(.83, .49, .13))
	var next_ops := Vector3(.26, 0, 2.78)
	pedestal(next_ops, Vector3(.86, 1.16, .33))
	box(self, next_ops + Vector3(0, 1.20, .18), Vector3(.82, .32, .06), dark)
	fixture("ENTER_MB05", "", next_ops + Vector3(0, 1.17, .21), Vector3(.82, .50, .15))
	var access := mark(next_ops + Vector3(0, 1.25, .23), "", "")
	var refresh := func(): localization.bind_label(access, "mb05.ops.available" if program.available("MB05") else "mb05.ops.locked")
	program.progression_changed.connect(refresh)
	refresh.call()

func device(kind: String, id: String, at: Vector3) -> Device:
	var unit := Device.new()
	unit.kind = kind
	unit.bay = self
	unit.interaction_id = id
	unit.name = id
	unit.position = at
	add_child(unit)
	return unit

func operate(id: String) -> void:
	if id == "ENTER_MB05":
		if not running:
			program.enter("MB05", self)
		return
	if id == "RETURN_OPERATIONS":
		if not running:
			program.enter("MB03", self)
		return
	if phase == Phase.COMPLETE and id in SERVICE_CONTROLS:
		return
	if id in Network.NODE_WITNESSES:
		observe(id)
	elif id in SERVICE_CONTROLS and not (id == "TEST_LEVER" and running):
		begin_action("world", id, id)
	var previous_revision := network.revision
	super.operate(id)
	if network.revision != previous_revision:
		audio.play_cue("relay_engage", fixtures[id].global_position)

func begin_action(action: String, _object_id: String, target_id: String, _orientation := -1, _subsystem := "", _tool := "") -> void:
	if phase == Phase.PRE_MISSION and action in ["world", "inspect", "scan"]:
		phase = Phase.MISSION_ACTIVE
		record("mission_started", {"trigger": action}, target_id)

func inspect_subsystem(target: Node) -> void:
	var id: String = target.interaction_id
	if id in Network.NODE_WITNESSES:
		operate(id)

func observe(id: String) -> void:
	begin_action("inspect", "PLAYER", id)
	if not retained.is_empty() and not network.is_previous(retained):
		observed[id] = retained.launch.pulse_id

func scan_status_for(id: String) -> String:
	var prefix := "mb04.scanner."
	if retained.is_empty():
		return prefix + "none"
	if network.is_previous(retained):
		return prefix + "previous"
	if id in ["TEST_LEVER", "ROUTE_SELECTOR"]:
		id = "C"
	if id == "MEASUREMENT_TAP":
		id = "B"
	if id in ["DOWNSTREAM_CONNECTION", "CHANNEL_SEPARATOR"]:
		id = "C"
	match id:
		"A":
			return prefix + "present"
		"B":
			if retained.launch.mode == "RAIL_ONLY":
				return prefix + "isolated"
			if retained.reports.B.sample_state == "STALE":
				return prefix + "stale"
			return prefix + "outgoing"
		"C":
			if network.witnessed(retained, "C_CROSS"):
				return prefix + "cross"
			if retained.get("downstream_receipt", {}).get("state") == "MISSING":
				return prefix + "missing"
			return prefix + "present"
	return prefix + "none"

func resolve_scan(id: String, diagnostic: String) -> Dictionary:
	var signature := [diagnostic, network.revision]
	var unchanged: bool = scan_signatures.get(id, []) == signature
	scan_signatures[id] = signature
	if id in Network.NODE_WITNESSES:
		observe(id)
	return {"readout": "mb04.scanner.unchanged" if unchanged else diagnostic, "unchanged": unchanged}

func run_pulse() -> void:
	await super.run_pulse()
	if not network.is_previous(retained):
		var mode: String = retained.launch.mode
		if mode == "NORMAL" or retained.conflict_nodes.is_empty() or start_family == "A":
			diagnostic_modes[mode] = true

func request_help() -> void:
	var now := Time.get_ticks_msec()
	if phase == Phase.COMPLETE or now - last_help_ms < 300:
		return
	last_help_ms = now
	var live := not retained.is_empty() and not network.is_previous(retained)
	var compared := observed.has("B") or observed.has("C")
	var level := 1
	if live and compared:
		level = 2
		if start_family == "C":
			if diagnostic_modes.has_all(["NORMAL", "ISOLATED", "RAIL_ONLY"]):
				level = 3
		elif observed.has_all(["B", "C"]) and diagnostic_modes.has_all(["NORMAL", "ISOLATED"]):
			level = 3
	var guidance := "mb04.help.1" if level == 1 else "mb04.help.%d.%s" % [level, start_family]
	help_level = level
	record("help_requested", {}, "DIAGNOSTIC_AI")
	ai_station.show_message("mb04.ai.response", {"level": level, "guidance": {"key": guidance}})
	record("help_delivered", {"help_level": level, "guidance_key": guidance}, "DIAGNOSTIC_AI")
	audio.play_cue("trace", ai_station.global_position)

func test_launch_reaction() -> void:
	audio.play_cue("relay_engage", router_lever.global_position)
	var motion := create_tween().set_trans(Tween.TRANS_CUBIC)
	motion.tween_property(router_lever, "rotation:z", -.98, .12)
	motion.tween_property(router_lever, "rotation:z", .16, .30).set_delay(.15)
	motion.tween_property(router_lever, "rotation:z", 0.0, .16)

func on_arrival(entry: Dictionary, context: Dictionary) -> void:
	super.on_arrival(entry, context)
	var cue := "rotate"
	if entry.witness in ["C", "RAIL_C"]:
		cue = "lock"
	elif entry.kind == "UNEXPECTED":
		cue = "relay_reject"
	audio.play_cue(cue, contacts[entry.witness].global_position)

func build_confirmation() -> void:
	# A short, station-wide chord generated once per chapter instance.
	var rate := 22050
	var count := int(rate * .95)
	var samples := PackedByteArray()
	samples.resize(count * 2)
	for index in range(count):
		var time := float(index) / rate
		var envelope := minf(1, time * 32) * pow(1.0 - time / .95, 1.6)
		var chord := sin(TAU * 196.0 * time) * .55 + sin(TAU * 293.66 * time) * .30
		if time > .12:
			chord += sin(TAU * 392.0 * time) * .25 * minf(1, (time - .12) * 25)
		samples.encode_s16(index * 2, int(chord * envelope * 11500))
	var stream := AudioStreamWAV.new()
	stream.mix_rate = rate
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.data = samples
	confirmation = AudioStreamPlayer.new()
	confirmation.stream = stream
	confirmation.volume_db = -6
	add_child(confirmation)

func on_service_stabilized(context: Dictionary) -> void:
	phase = Phase.COMPLETE
	localization.bind_label(objective, definition.data.completion_key)
	light_monitoring_rack()
	if not audio.disabled_for_profile:
		confirmation.play()
	record("monitoring_online", context, "MONITORING_RACK")
	record("mission_completed", context, "TEST_LEVER")
	telemetry.finished = true
	program.complete("MB04")
