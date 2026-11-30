extends "res://verification/mb06_phase2/gallery_probe.gd"

const ProductionScene := preload("res://scenes/main/auxiliary_transfer.tscn")
const Program := preload("res://scripts/program/module_bay_program.gd")
const PRODUCTION_OUTPUT := "res://.cache/mb06_phase3"

func run() -> void:
	var args := OS.get_cmdline_user_args()
	var supported := "--supported" in args
	var support_first := "--mb06-support-first" in args
	var family := "B" if "--family-b" in args else "C" if "--family-c" in args else "A"
	var transport := "--transport" in args
	var code := "tr" if "--locale=tr" in args else "en"
	run_name = "%s_%s%s%s" % [code, family, "_support_first" if support_first else "", "_supported" if supported else ""]
	create_timer(150).timeout.connect(func(): quit(3))
	DirAccess.make_dir_recursive_absolute(PRODUCTION_OUTPUT)
	if DisplayServer.get_name() != "headless":
		root.size = Vector2i(1280, 720)
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var program := Program.new()
	program.name = "ModuleBayProgram"
	program.save_path = path("progress.json")
	var file := FileAccess.open(program.save_path, FileAccess.WRITE)
	file.store_string('{"schema_version":1,"completed":["MB01","MB02","MB03","MB04"],"locale":"%s"}' % code)
	file.close()
	program.configure()
	check(not program.available("MB06"), "schema-1 save without MB05 keeps MB06 locked")
	program.complete("MB05")
	check(program.available("MB06") and not program.module_bay_completed(), "MB05 opens MB06")
	program.entry_source = "MB05"
	program.configuration_cursors.MB06 = ["A", "B", "C"].find(family)
	root.add_child(program)
	world = ProductionScene.instantiate()
	root.add_child(world)
	current_scene = world
	check(world.start_family == family and world.localization.locale == code, "production cursor and locale")
	var transition: Array = world.localization.bindings.filter(func(binding): return binding.key == "mb06.transition")
	check(transition.size() == 1 and transition[0].node.get_ref().text == world.localization.text("mb06.transition"),
		"entry displays the localized MB05 transition")
	if "--exit-unfinished" in args:
		await use("start")
		await pause(1.0)
		close_window("unfinished_exit")
		return
	await pause(.32)
	await position_at(ENTRY_VIEW)
	await aim(OVERVIEW)
	await capture("entry")
	await sample("idle", .55)
	match family:
		"A": await verify_a()
		"B": await verify_b()
		"C": await verify_c(support_first)
	await finish_transfer()
	verify_telemetry()
	await sample("final_payoff", .50)
	check(world.objective.text == world.localization.text("mb06.complete") and program.module_bay_completed(), "fresh commissioning marks Module Bay complete")
	var receipt: Dictionary = world.model.receipt("full_service")
	var old_owners := owners()
	for glyph in "ÇĞİÖŞÜçğıöşü":
		check(world.localization.font.has_char(glyph.unicode_at(0)), "font contains " + glyph)
	var other := "en" if code == "tr" else "tr"
	world.localization.set_locale(other)
	check(world.objective.text == world.localization.text("mb06.complete") and world.localization.locale == other, "live locale switches payoff")
	world.localization.set_locale(code)
	check(world.model.receipt("full_service") == receipt and owners() == old_owners
		and world.start_family == family, "locale round trip preserves family, receipt UUID and ownership")
	check(world.localization.missing_keys.is_empty(), "all exercised localization keys resolved")
	var types: Array = world.telemetry.archive.map(func(event): return event.event_type)
	check(types.count("module_bay_completed") == 1, "one production Module Bay confirmation event")
	if not supported:
		check(not "scanner_result" in types and not "help_requested" in types, "world-only run uses zero Scanner and AI")
	else:
		check("scanner_result" in types and "help_delivered" in types, "support events forwarded")
	if "--exit-completed" in args:
		close_window("completed_exit")
		return
	var trace = world.telemetry
	await use("return_ops")
	await process_frame
	await process_frame
	check(is_instance_valid(trace) and trace.detached and trace.finished and current_scene != world, "return closes chapter and detaches telemetry")
	await confirm_transport(trace, "trace.json", transport)
	var saved := Program.new()
	saved.save_path = program.save_path
	saved.configure()
	check(saved.module_bay_completed() and saved.locale == code
		and saved.configuration_cursors.MB06 == program.configuration_cursors.MB06, "schema-1 reload preserves completion, locale and cursor")
	saved.free()
	var from = current_scene
	program.enter("MB06", from)
	await process_frame
	await process_frame
	world = current_scene
	check(world.start_family == {"A": "B", "B": "C", "C": "A"}[family] and not world.completed
		and program.module_bay_completed() and world.model.receipt().is_empty()
		and world.localization.locale == code, "replay advances cursor and retains completion and locale")
	var replay_types: Array = world.telemetry.archive.map(func(event): return event.event_type)
	check("chapter_replayed" in replay_types, "replay telemetry")
	var replay_trace = world.telemetry
	await use("return_ops")
	await process_frame
	await process_frame
	check(current_scene != world, "unfinished replay returns safely")
	await confirm_transport(replay_trace, "replay_trace.json", transport)
	if DisplayServer.get_name() != "headless":
		file = FileAccess.open(path("profile.json"), FileAccess.WRITE)
		file.store_string(JSON.stringify(profile, "\t"))
		file.close()
	quit(1 if failed else 0)

func confirm_transport(trace: Node, filename: String, online: bool) -> void:
	if online:
		var deadline := Time.get_ticks_msec() + 12000
		while is_instance_valid(trace) and not trace.session_closed and Time.get_ticks_msec() < deadline:
			await process_frame
		check(is_instance_valid(trace) and trace.session_closed and trace.pending.is_empty()
			and trace.quarantined.is_empty(), "API acknowledged batch and closed session")
	else:
		check(trace.pending.size() == trace.archive.size() and trace.session_uuid.is_empty(), "offline queue survived scene return")
	if is_instance_valid(trace):
		trace.export_trace(path(filename))

func close_window(tag: String) -> void:
	var trace = world.telemetry
	world.tree_exiting.connect(func(): trace.export_trace(path(tag + ".json")), CONNECT_ONE_SHOT)
	world.notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)

func finish_transfer() -> void:
	var state: Dictionary = world.model.state()
	var handoff: Dictionary = world.model.receipt("handoff")
	var code: String = world.localization.locale
	world.localization.set_locale("tr" if code == "en" else "en")
	check(world.model.state() == state and world.model.receipt("handoff") == handoff
		and owners() == ["auxiliary", "auxiliary"], "language switch preserves uncommissioned transfer and both owners")
	world.localization.set_locale(code)
	await super.finish_transfer()

func wait_done() -> void:
	await super.wait_done()
	if not "--supported" in OS.get_cmdline_user_args() or observations_ready():
		return
	var receipt: Dictionary = world.model.receipt()
	var targets: Array = {"compatibility_mismatch": ["compatibility", "auxiliary"],
		"support_insufficient": ["support", "auxiliary"], "reference_lost": ["primary", "auxiliary"]}.get(receipt.get("outcome", ""), [])
	if targets.is_empty():
		return
	check(await help_tier() == 1 and await help_tier() == 1, "request count does not advance L1")
	var scan: Dictionary = await scan_target(targets[0])
	check(scan.get("guidance_key", "") in ["mb06.scan.interlock", "mb06.scan.reference", "mb06.scan.support"],
		"Scanner reports the first completed temporal event")
	check((await scan_target(targets[0])).get("unchanged", false) and world.scan_line.text == world.localization.text("mb06.scan.unchanged"), "repeat unchanged reads localized message")
	check(await help_tier() == 2 and await help_tier() == 2, "one witness gates L2")
	await scan_target(targets[1])
	check(await help_tier() == 3 and await help_tier() == 3, "paired witnesses gate L3")
	await sample("scanner", .25)
	await capture("scanner")
	if DisplayServer.get_name() != "headless":
		await approach("help")
		await aim(world.fixtures.help.global_position)
		await capture("help")

func help_tier() -> int:
	if DisplayServer.get_name() == "headless":
		return world.request_help()
	await use("help")
	var last: Dictionary = world.telemetry.archive.back()
	return last.metadata.get("help_level", -1) if last.event_type == "help_delivered" else -1

func scan_target(id: String) -> Dictionary:
	if DisplayServer.get_name() == "headless":
		return world.scan(id)
	await approach(id)
	await aim(world.fixtures[id].global_position)
	check(world.player.target() == world.fixtures[id], "Scanner ray reaches " + id)
	for pressed in [true, false]:
		var event := InputEventAction.new()
		event.action = "mb06_scan"
		event.pressed = pressed
		Input.parse_input_event(event)
		await process_frame
	var last: Dictionary = world.telemetry.archive.back()
	return last.metadata if last.event_type == "scanner_result" else {}

func observations_ready() -> bool:
	return not world.observations.is_empty()

func approach(id: String) -> void:
	if id == "return_ops" or id == "help":
		var at: Vector3 = world.fixtures[id].position
		await position_at(Vector3(at.x, 0, 3.87))
	else:
		await super.approach(id)

func press(id: String) -> void:
	if DisplayServer.get_name() == "headless":
		world.operate(id)
	else:
		await super.press(id)

func walk(at: Vector3) -> void:
	if DisplayServer.get_name() == "headless":
		await position_at(at)
	else:
		await super.walk(at)

func position_at(at: Vector3) -> void:
	await super.position_at(at)
	if DisplayServer.get_name() == "headless":
		await process_frame

func capture(id: String) -> void:
	if DisplayServer.get_name() != "headless":
		await super.capture(id)

func sample(id: String, seconds := .75) -> void:
	if DisplayServer.get_name() == "headless":
		await pause(seconds)
	else:
		await super.sample(id, seconds)

func path(name: String) -> String:
	return "%s/%s_%s" % [PRODUCTION_OUTPUT, run_name, name]
