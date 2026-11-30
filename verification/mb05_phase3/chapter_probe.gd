extends "res://verification/mb05_phase2/gallery_probe.gd"

const Program := preload("res://scripts/program/module_bay_program.gd")
const RESULT_DIR := "res://.cache/mb05_phase3"
const MB04 := "res://scenes/main/competing_signals.tscn"
const MB05 := "res://scenes/main/dual_system_failure.tscn"

var program: Program
var launch_locale := "tr"
var transport_only := false

func run() -> void:
	if DisplayServer.get_name() == "headless":
		quit(2)
		return
	create_timer(340).timeout.connect(func(): quit(3))
	root.size = Vector2i(1280, 720)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	DirAccess.make_dir_recursive_absolute(RESULT_DIR)
	transport_only = "--mb05-transport-only" in OS.get_cmdline_user_args()
	var short_supported := "--mb05-short-supported" in OS.get_cmdline_user_args()
	program = Program.new()
	program.name = "ModuleBayProgram"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--locale="):
			launch_locale = arg.get_slice("=", 1)
		if arg.begins_with("--progress-file="):
			program.save_path = arg.get_slice("=", 1)
	if not program.save_path.begins_with("res://.cache/"):
		printerr("Use a verification progress file under res://.cache/")
		quit(2)
		return
	var file := FileAccess.open(program.save_path, FileAccess.WRITE)
	file.store_string(JSON.stringify({"schema_version": 1, "completed": ["MB01", "MB02", "MB03"], "locale": launch_locale}))
	file.close()
	program.configure()
	root.add_child(program)
	check(program.available("MB04") and not program.available("MB05"), "legacy save with MB04 incomplete keeps MB05 locked")
	change_scene_to_file(MB04)
	await scene_changed
	world = current_scene
	await position_at(Vector3(.26, 0, 3.60))
	await press("ENTER_MB05")
	check(current_scene == world, "physical MB05 console cannot enter while locked")
	program.complete("MB04")
	check(program.available("MB05") and not program.available("MB06"), "MB04 flag opens MB05 only")
	var route_count := 1 if transport_only or short_supported else 6
	for index in range(route_count):
		var supported := transport_only or short_supported or index >= 3
		await enter_mb05()
		run_name = "%s_%s_%s" % [launch_locale, world.start_family, "supported" if supported else "world"]
		profile = {}
		check(world.scene_file_path == MB05 and world.start_family == ["A", "B", "C"][index % 3]
			and world.localization.locale == launch_locale, "production cursor and locale carried")
		var entry: Dictionary = world.telemetry.archive[0].metadata
		check(entry.source_slot == "MB04" and entry.cursor_before == index and entry.cursor_after == index + 1
			and entry.replay == (index > 0), "production entry telemetry")
		await walkthrough(supported, index == 0)
		var trace = world.telemetry
		await position_at(Vector3(-1.55, 0, 4.72))
		await press("return_ops")
		if not await changed_scene(MB04):
			quit(1)
			return
		world = current_scene
		check(world.scene_file_path == MB04 and program.entry_source == "MB05", "physical return to MB04")
		check(trace.detached and trace.finished, "return detaches pending transport and closes its lifecycle")
		if transport_only:
			var deadline := Time.get_ticks_msec() + 12000
			while is_instance_valid(trace) and not trace.session_closed and Time.get_ticks_msec() < deadline:
				await process_frame
			check(is_instance_valid(trace) and trace.session_closed and trace.pending.is_empty()
				and trace.quarantined.is_empty(), "isolated API acknowledged and closed")
		else:
			check(trace.session_uuid.is_empty() and trace.pending.size() == trace.archive.size(),
				"offline events retained after return")
		if is_instance_valid(trace):
			trace.export_trace(path("trace.json"))
	var reloaded := Program.new()
	reloaded.save_path = program.save_path
	reloaded.configure()
	check("MB04" in reloaded.completed and "MB05" in reloaded.completed, "completion persisted")
	check(reloaded.available("MB05") and reloaded.available("MB06")
		and int(reloaded.configuration_cursors.MB05) == route_count and reloaded.locale == launch_locale,
		"replay cursor and locale persisted in legacy schema")
	reloaded.free()
	quit(1 if failed else 0)

func enter_mb05() -> void:
	await position_at(Vector3(.26, 0, 3.60))
	await press("ENTER_MB05")
	if not await changed_scene(MB05):
		quit(1)
		return
	world = current_scene

func changed_scene(expected: String) -> bool:
	var deadline := Time.get_ticks_msec() + 3000
	while Time.get_ticks_msec() < deadline:
		if current_scene != null and current_scene.scene_file_path == expected:
			return true
		await process_frame
	check(false, "scene transition to " + expected)
	return false

func walkthrough(supported: bool, switch_locale: bool) -> void:
	await pause(.25)
	await walk(WIDE)
	await aim(Vector3(0, 1.44, -1.02))
	await sample("idle", .30)
	await capture("entry")
	if supported:
		await help(1)
		await help(1)
	var family: String = world.start_family
	var diagnostic := "circulation" if family == "B" else "feeder_load"
	await position_at(COOLING if family == "B" else FEEDER)
	await press(diagnostic)
	if family == "B":
		await aim(Vector3(2.60, 1.55, -.94))
	else:
		await aim(FEEDER_FOCUS)
	await wait_step("return_started")
	await sample("cooling_diversion" if family == "B" else "feeder_release" if family == "A" else "outgoing_drop", 1.0)
	await wait_done()
	await capture("diagnostic")
	var diagnostic_receipt: Dictionary = world.model.retained_evidence()
	check(diagnostic_receipt.sequence.has("main_contact_released") if family == "A" else
		diagnostic_receipt.sequence.has("main_outgoing_dropped") if family == "C" else
		diagnostic_receipt.cooling.bypass_flow == 70, "production physical diagnostic preserved")
	if supported:
		await help(1)
		await position_at(Vector3(-3.85, 0, 3.82))
		await aim(world.scanner.global_position + Vector3.UP * .18)
		action("interact")
		await process_frame
		check(world.player.held == world.scanner, "physically picked up scanner")
		await position_at(FEEDER)
		await scan("feeder", true)
		await scan("feeder")
		check(world.scanner.screen.text == world.localization.text("mb05.scan.unchanged"), "unchanged scan localized")
		await capture("scanner")
		await help(2)
		await help(2)
		await position_at(COOLING)
		await scan("manifold")
		await help(3)
		await help(3)
		await capture("help")
	if switch_locale:
		var alternate := "tr" if launch_locale == "en" else "en"
		var previous_text: String = world.receipts.feeder.text
		await locale(alternate)
		check(world.receipts.feeder.text != previous_text
			and world.model.retained_evidence().test_uuid == diagnostic_receipt.test_uuid,
			"locale switch preserves test and translates receipt")
		check(world.localization.font.has_char(0x0130) and world.localization.font.has_char(0x015F)
			and world.localization.font.has_char(0x0131), "fallback font covers Turkish glyphs")
		await capture("locale_" + alternate)
		await locale(launch_locale)
		check(world.receipts.feeder.text == previous_text, "round-trip returns exact receipt")
	if family != "B":
		await position_at(FEEDER)
		await press("contact" if family == "A" else "route")
		check(world.model.retained_evidence().previous, "control change makes diagnostic receipt previous")
		await position_at(COOLING)
		await press("pump_restart")
		await wait_done()
	await position_at(COOLING)
	if family != "A":
		await press("bypass")
	await aim(Vector3(2.60, 1.52, -.93))
	await sample("pump_and_coolant", .30)
	check(world.model.state().cooling.thermal_permit and not world.completed, "useful cooling is local recovery")
	await position_at(DRIVE)
	await drive_service()
	await press("reset")
	await pause(.34)
	await press("linked_load")
	await aim(Vector3(0, 1.58, -4.61))
	await sample("commissioning", 2.7)
	await wait_done()
	await pause(.75)
	check(world.completed and world.drive_moving and "MB05" in program.completed, "fresh physical commissioning saves completion")
	check(world.localization.missing_keys.is_empty(), "all exercised strings localized")
	await capture("completion")
	var kinds: Array = world.telemetry.archive.map(func(event): return event.event_type)
	check(kinds.count("mission_completed") == 1 and kinds.count("linked_service_confirmed") == 1
		and kinds.count("sector_service_online") == 1, "production confirmation exactly once")
	check(supported == ("scanner_scan_completed" in kinds and "help_delivered" in kinds), "support condition")
	if not supported:
		check(not ("scanner_picked_up" in kinds or "help_requested" in kinds), "world-only run leaves both tools unused")
	var file := FileAccess.open(path("profile.json"), FileAccess.WRITE)
	file.store_string(JSON.stringify(profile, "\t"))

func position_at(at: Vector3) -> void:
	world.player.position = at + Vector3.UP * .04
	world.player.velocity = Vector3.ZERO
	await pause(.10)

func help(level: int) -> void:
	await position_at(Vector3(3.88, 0, 3.78))
	await press("support")
	check(world.help_level == level, "evidence-gated help L%d" % level)
	if world.player.held == world.scanner:
		action("place")
		await process_frame
		check(not world.scanner.scanning, "support console stays a help target while scanner is held")

func scan(id: String, profile_scan := false) -> void:
	await aim(world.fixtures[id].global_position)
	check(world.player.target() == world.fixtures[id], "scanner targets " + id)
	action("place")
	await process_frame
	check(world.scanner.scanning, "physical scan starts")
	if profile_scan:
		await sample("scanner", .54)
	await pause(.72)
	check(not world.scanner.scanning, "physical scan resolves")

func locale(code: String) -> void:
	action("language")
	await process_frame
	check(world.language_selector.opened, "language selector opens through input")
	world.language_selector.buttons[code].pressed.emit()
	await process_frame
	check(world.localization.locale == code, "language selector applies " + code)

func action(id: String) -> void:
	var event := InputEventAction.new()
	event.action = id
	event.pressed = true
	Input.parse_input_event(event)
	event = InputEventAction.new()
	event.action = id
	Input.parse_input_event(event)

func path(name: String) -> String:
	return "%s/%s%s_%s" % [RESULT_DIR, run_name, "_online" if transport_only else "", name]
