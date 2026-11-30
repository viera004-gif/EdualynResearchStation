extends "res://verification/mb04_phase1/sector_probe.gd"

const CoolantProbe := preload("res://verification/phase2c/coolant_probe.gd")
const Program := preload("res://scripts/program/module_bay_program.gd")
const ROUTER := Vector3(-2.65, .04, 1.92)
const JUNCTION := Vector3(-.72, .04, .34)
const RECEIVER := Vector3(2.85, .04, -2.30)
const HARDWARE := Vector3(1.38, .04, -.74)
const AI := Vector3(3.24, .04, 3.36)
const DOCK := Vector3(-3.62, .04, 3.35)

var language := ""
var family := ""
var used_support := false
var take_captures := false
var transport_online := false
var report := {}

func run() -> void:
	create_timer(225).timeout.connect(func(): quit(3))
	var progress := ""
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--progress-file="):
			progress = argument.trim_prefix("--progress-file=")
		transport_online = transport_online or argument.begins_with("--api-base=http://127.0.0.1:") and not argument.contains(":1/")
	if progress.is_empty() or not progress.begins_with("res://.cache/mb04_p3_"):
		check(false, "use an isolated .cache/mb04_p3_ progress path")
		quit(2)
		return
	var stub := FileAccess.open(progress, FileAccess.WRITE)
	stub.store_string(JSON.stringify({"schema_version": 1, "completed": ["MB01", "MB02"]}))
	stub.close()
	change_scene_to_file("res://scenes/main/coolant_pressure_imbalance.tscn")
	await pause(.45)
	world = current_scene
	language = world.localization.locale
	check(not world.program.available("MB04"), "legacy save keeps MB04 locked before MB03 completion")
	world.program.enter("MB04", world)
	await pause(.16)
	check(current_scene == world, "direct progression call cannot skip MB03")
	var coolant := CoolantProbe.new()
	coolant.bay = world
	if world.language_selector.opened:
		await send_action("language")
	check(world.configuration_id == "C", "known starting coolant setup")
	await coolant.adjust(world.regulator, 1)
	await coolant.adjust(world.primary, 1)
	await pause(8.5)
	check(not coolant.failed and world.phase == world.Phase.COMPLETE and world.program.available("MB04"), "actual MB03 physical completion unlocks MB04")
	var count := 6
	if "--mb04-transport-only" in OS.get_cmdline_user_args():
		count = 1
	for index in range(count):
		family = ["A", "B", "C"][index % 3]
		used_support = index >= 3 or transport_online
		take_captures = not used_support or family == "C" or transport_online
		await enter_from_cooling(index > 0)
		if world.definition.data.slot != "MB04":
			quit(2)
			return
		await chapter()
		await leave_for_cooling()
		if world.definition.data.slot != "MB03":
			quit(2)
			return
	var saved: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(progress))
	check(report.size() == count, "every required family/support run reached its final assertions")
	check(saved.schema_version == 1 and saved.completed == ["MB01", "MB02", "MB03", "MB04"] and
		saved.configuration_cursors.MB04 == count and saved.locale == language, "schema-1 reload fields, locale, and replay cursor")
	var reloaded := Program.new()
	reloaded.configure()
	check(reloaded.available("MB04") and reloaded.available("MB05") and reloaded.configuration_cursors.MB04 == count,
		"reloaded MB04 completion unlocks MB05 and retains the MB04 cursor")
	reloaded.free()
	var file := FileAccess.open("res://.cache/mb04_p3_%s_%s_report.json" % [language, "online" if transport_online else "offline"], FileAccess.WRITE)
	file.store_string(JSON.stringify(report, "\t"))
	quit(2 if failed else 0)

func enter_from_cooling(replay: bool) -> void:
	var board: Node3D = world.operations_console
	await position_at(Vector3(-3.5, .04, 1.20))
	await aim_at(board.global_position + Vector3(0, 1.51, .18))
	check(world.player.target() == board and board.prompt() == "program.enter_mb04", "cooling console ray and localized MB04 prompt")
	await send_action("interact")
	await pause(.35)
	world = current_scene
	if world.definition.data.slot != "MB04":
		check(false, "physical console transition to MB04")
		return
	check(world.start_family == family and world.localization.locale == language, "rotation and locale " + family + "/" + language)
	check(world.message.text == world.localization.text("mb04.transition") and world.localization.missing_keys.is_empty(),
		"localized entry transition")
	var entry: Dictionary = world.events.back().metadata
	check(entry.source_slot == "MB03" and entry.replay == replay, "raw chapter entry source and replay")

func chapter() -> void:
	profile.clear()
	var tag := "%s_%s_%s" % [family, language, "supported" if used_support else "world"]
	check(world.phase == world.Phase.PRE_MISSION and world.player.held == null and world.help_level == 0, tag + " optional support at entry")
	if take_captures:
		await aim_at(Vector3(-.64, 1.10, -1.68))
		await capture(tag + "_entry")
	var entry_at: Vector3 = world.player.global_position
	await aim_at(entry_at + Vector3(0, 1.61, -2))
	Input.action_press("move_forward")
	await pause(.42)
	Input.action_release("move_forward")
	await pause(.12)
	check(world.player.global_position.distance_to(entry_at) > .20, "physical movement out of entry")
	await position_at(ROUTER)
	await launch()
	var receipt: Dictionary = world.retained
	if receipt.is_empty():
		return
	match family:
		"A":
			check(receipt.reports.B.pulse_id == 0 and world.network.has_arrival(receipt, "C"), "A stale sample with current arrival")
		"B":
			check(receipt.reports.B.detected and receipt.downstream_receipt.state == "MISSING", "B live outgoing with missing C")
		"C":
			check(receipt.branch_receipts.unexpected_branch.arrived and world.network.witnessed(receipt, "C_CROSS"), "C unexpected latched arrival")
	if take_captures:
		if family == "C":
			await position_at(Vector3(3.12, .04, -1.82))
			await aim_at(Vector3(3.16, 1.09, -3.10))
		else:
			await position_at(JUNCTION)
			await aim_at(world.fixtures.B.global_position)
		await sample("conflict", .46)
		await capture(tag + "_conflict")
	if used_support:
		await use_help(1)
		await use_help(1)
		await position_at(DOCK)
		await aim_at(world.scanner.global_position + Vector3.UP * .17)
		check(world.player.target() == world.scanner, "pickup scanner ray")
		await send_action("interact")
		check(world.player.held == world.scanner, "optional physical scanner pickup")
		var id := "C" if family == "C" else "B"
		var finding: String = {"A":"stale", "B":"outgoing", "C":"cross"}[family]
		await scan_at(id, finding)
		await scan_at(id, "unchanged")
		if family == "B":
			await scan_at("C", "missing")
		await use_help(2)
		await use_help(2)
		check(world.retained == receipt and world.network.revision == receipt.launch.revision, "support leaves evidence and hardware untouched")
		await verify_live_language()
	await position_at(ROUTER)
	await press("ROUTE_SELECTOR")
	check(world.network.is_previous(receipt) and world.retained == receipt, "configuration changes leave old receipt intact")
	await launch()
	check(world.network.mode == "ISOLATED" and not world.service_confirmed, "backbone isolate remains diagnostic")
	if family == "C":
		check(world.network.has_arrival(world.retained, "C") and not world.retained.branch_receipts.unexpected_branch.arrived, "C backbone pass")
		await press("ROUTE_SELECTOR")
		await launch()
		check(world.network.has_arrival(world.retained, "RAIL_C", world.network.SECONDARY) and not world.retained.branch_receipts.unexpected_branch.arrived, "C twin rail pass")
	elif family == "B":
		check(world.retained.downstream_receipt.state == "MISSING", "B isolation reproduces stop")
	else:
		check(world.retained.reports.B.sample_state == "STALE", "A isolation reproduces stale measurement")
	if used_support:
		await position_at(JUNCTION)
		await press("B")
		await position_at(RECEIVER)
		await press("C")
		await use_help(3)
		await use_help(3)
		if take_captures:
			await capture(tag + "_help")
	if take_captures:
		if family == "C":
			await position_at(Vector3(3.12, .04, -1.82))
			await aim_at(Vector3(3.16, 1.09, -3.10))
		await sample("isolated", .42)
	var fixture_id: String = {"A":"MEASUREMENT_TAP", "B":"DOWNSTREAM_CONNECTION", "C":"CHANNEL_SEPARATOR"}[family]
	await position_at(HARDWARE)
	var pre_repair: Dictionary = world.retained
	await press(fixture_id)
	check(world.retained == pre_repair and world.network.is_previous(pre_repair) and not world.service_confirmed, "local repair requires fresh evidence")
	await position_at(ROUTER)
	await launch()
	check(not world.service_confirmed and world.phase != world.Phase.COMPLETE, "corrected isolation cannot complete")
	for _step in range(2):
		if world.network.mode == "NORMAL":
			break
		await press("ROUTE_SELECTOR")
	check(world.network.mode == "NORMAL" and not world.service_confirmed, "normal selection requires a manual pulse")
	await launch()
	check(world.service_confirmed and world.phase == world.Phase.COMPLETE and
		world.objective.text == world.localization.text("mb04.complete"), "fresh normal confirmation triggers localized payoff")
	check(world.views.rack.text == world.localization.text("mb04.rack_active") and
		world.rack_lamps.back().material_override == world.charge and world.telemetry.finished, "monitoring rack sequence completes")
	if not world.audio.disabled_for_profile:
		check(world.audio.cue_counts.relay_engage > 0 and world.audio.cue_counts.lock > 0 and world.confirmation.playing, "spatial cues and active station-wide confirmation chord")
	var configuration: Dictionary = world.network.setup()
	await press("ROUTE_SELECTOR")
	await press("TEST_LEVER")
	check(world.network.setup() == configuration and world.retained.normal_service_confirmed, "completed router stays locked in normal service")
	check(world.localization.missing_keys.is_empty(), "no missing chapter translations")
	var starts: Array = world.events.filter(func(event): return event.event_type == "signal_test_started")
	var results: Array = world.events.filter(func(event): return event.event_type == "signal_test_result")
	var completions: Array = world.events.filter(func(event): return event.event_type == "mission_completed")
	var support: Array = world.events.filter(func(event): return event.event_type in ["scanner_scan_completed", "help_delivered"])
	check(starts.size() == results.size() and completions.size() == 1 and
		(completions[0].metadata.attempt_uuid == results.back().metadata.attempt_uuid), "one outcome per pulse and completion on the confirming attempt")
	check(not support.is_empty() if used_support else support.is_empty(), tag + " completed with intended support usage")
	if take_captures:
		await sample("normal_confirmation", .46)
		await position_at(Vector3(2.77, .04, 1.31))
		await aim_at(Vector3(2.77, 1.45, -.35))
		await capture(tag + "_confirmed")
	var deadline := Time.get_ticks_msec() + 7000
	while transport_online and not world.telemetry.session_closed and Time.get_ticks_msec() < deadline:
		await process_frame
	if transport_online:
		check(world.telemetry.session_closed and world.telemetry.acknowledged == world.events.size() and
			world.telemetry.pending.is_empty() and world.telemetry.quarantined.is_empty(), "isolated API acknowledges and closes all events")
	else:
		check(world.telemetry.pending.size() == world.events.size(), "offline archive remains fully queued")
	world.telemetry.export_trace("res://.cache/mb04_p3_%s_%s_trace.json" % [tag, "online" if transport_online else "offline"])
	report[tag] = {"profile": profile.duplicate(true), "attempts": results.size(), "support_events": support.size(), "success": world.service_confirmed}

func leave_for_cooling() -> void:
	await position_at(Vector3(-1.22, .04, 3.63))
	await press("RETURN_OPERATIONS")
	await pause(.30)
	world = current_scene
	check(world.definition.data.slot == "MB03" and world.localization.locale == language, "physical replay return preserves locale")

func launch() -> void:
	await press("TEST_LEVER")
	await pause(1.79)
	check(not world.running and not world.retained.is_empty(), "physical pulse resolves")

func scan_at(id: String, suffix: String) -> void:
	await position_at(JUNCTION if id == "B" else RECEIVER)
	await aim_at(world.fixtures[id].global_position)
	check(world.player.target() == world.fixtures[id], "scanner ray " + id)
	await send_action("place")
	await pause(.72)
	var key := "mb04.scanner." + suffix
	check(world.scanner.screen.text == world.localization.text(key) and
		world.scanner.screen.get_meta("localization_key") == key, "localized Scanner " + suffix)
	if suffix == "unchanged" and take_captures:
		await capture("%s_%s_scanner" % [family, language])

func use_help(level: int) -> void:
	await position_at(AI)
	await aim_at(world.ai_station.global_position + Vector3(0, 1.40, .25))
	check(world.player.target() == world.ai_station, "AI ray")
	await send_action("interact")
	await pause(.33)
	check(world.help_level == level and world.ai_station.screen.text.begins_with(world.localization.text("mb04.ai.response", {"level": level, "guidance": ""}).strip_edges()),
		"localized evidence-gated L%d" % level)

func verify_live_language() -> void:
	var other := "tr" if language == "en" else "en"
	for code in [other, language]:
		await send_action("language")
		check(world.language_selector.opened, "language selector opens in chapter")
		world.language_selector.buttons[code].pressed.emit()
		await process_frame
		var support_text: String = world.ai_station.screen.text
		check(world.localization.locale == code and world.program.locale == code and
			support_text.begins_with("AI HELP" if code == "en" else "YZ YARDIMI") and
			world.views.B.text.begins_with(world.localization.text("mb04.current")), "live locale refreshes world and help")

func position_at(at: Vector3) -> void:
	world.player.velocity = Vector3.ZERO
	world.player.global_position = at
	await physics_frame
	await process_frame

func send_action(id: String) -> void:
	for down in [true, false]:
		var event := InputEventAction.new()
		event.action = id
		event.pressed = down
		Input.parse_input_event(event)
		await process_frame

func capture(id: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	check(root.get_texture().get_image().save_png("res://.cache/mb04_p3_" + id + ".png") == OK, "capture " + id)
