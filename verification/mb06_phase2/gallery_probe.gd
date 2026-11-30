extends "res://verification/mb05_phase2/gallery_probe.gd"

const TransferScene := preload("res://scenes/main/auxiliary_transfer_greybox.tscn")
const TransferModel := preload("res://scripts/intervention/mb06/transfer_model.gd")
const MB06_OUTPUT := "res://.cache/mb06_phase2"
const ENTRY_VIEW := Vector3(0, 0, 4.02)
const CABINET_VIEW := Vector3(0, 0, 2.15)
const OVERVIEW := Vector3(0, 1.52, -2.20)
const LOAD_VIEW := Vector3(0, 0, -1.60)

func run() -> void:
	if DisplayServer.get_name() == "headless":
		printerr("MB06 walkthrough requires a rendered viewport.")
		quit(2)
		return
	create_timer(130).timeout.connect(func(): quit(3))
	root.size = Vector2i(1280, 720)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	DirAccess.make_dir_recursive_absolute(MB06_OUTPUT)
	world = TransferScene.instantiate()
	root.add_child(world)
	var support_first := "--mb06-support-first" in OS.get_cmdline_user_args()
	run_name = world.start_family + ("_support_first" if support_first else "")
	await pause(.32)
	check(world.player.is_on_floor(), "first-person spawn on deck")
	await walk(ENTRY_VIEW)
	await aim(OVERVIEW)
	check(world.player.camera.is_position_in_frustum(world.coupler.global_position)
		and world.player.camera.is_position_in_frustum(world.reference_flag.global_position)
		and world.player.camera.is_position_in_frustum(world.auxiliary_wheel.global_position)
		and world.player.camera.is_position_in_frustum(world.load_views.circulation.rotor.global_position),
		"same sightline covers sources, coupler, and a critical load")
	await capture("01_entry")
	await sample("idle", .55)
	match world.start_family:
		"A":
			await verify_a()
		"B":
			await verify_b()
		"C":
			await verify_c(support_first)
	await finish_transfer()
	verify_telemetry()
	check(world.export_trace(path("trace.json")) == OK, "raw trace export")
	var file := FileAccess.open(path("profile.json"), FileAccess.WRITE)
	check(file != null, "profile export")
	if file != null:
		file.store_string(JSON.stringify(profile, "\t"))
	await pause(.45)
	quit(1 if failed else 0)

func verify_a() -> void:
	await approach("primary")
	await press("primary")
	await startup()
	await position_at(CABINET_VIEW)
	await press("pilot")
	await aim(Vector3(.95, 1.49, -.35))
	await wait_step("coupler_approached_interlock")
	await pause(.18)
	check(world.coupler.rotation.z > -.67 and world.coupler.rotation.z < -.27
		and world.shown.auxiliary_running and not world.shown.compatibility, "A moving blade stops at interlock while Auxiliary runs")
	await capture("02_compatibility_refused")
	await sample("compatibility_refusal", .22)
	await wait_done()
	check(world.coupler.rotation.z < -.85 and world.model.receipt("pilot").outcome == "compatibility_mismatch",
		"A blade returns and receipt remains")
	await use("compatibility")
	check(world._ui("PREVIOUS") in world.receipt_views.pilot.text and world.model.receipt("pilot").outcome == "compatibility_mismatch",
		"A previous pilot retained after control change")
	await pilot()
	await use("mode")
	await use("handoff")
	await wait_done()
	check(world.model.receipt("handoff").outcome == "continuity_capacity"
		and world.shown.guard == "refused" and owners() == ["primary", "primary"], "A isolated mode refuses before any critical move")
	await use("mode")
	await use("load_set")
	await use("handoff")
	await wait_done()
	check(owners() == ["auxiliary", "primary"] and not world.completed, "one critical load is local success")
	await walk(Vector3(1.84, 0, 1.11))
	await walk(Vector3(1.84, 0, -1.37))
	await walk(LOAD_VIEW)
	await aim(Vector3(0, 1.68, -4.47))
	await capture("03_split_load_ownership")
	await use("isolate")
	await pause(.135)
	check(world.handles.isolate.rotation.z < -.19 and world.model.state().primary.available,
		"early Primary isolation handle moves and dependent load stays supplied")
	await pause(.32)
	check(absf(world.handles.isolate.rotation.z) < .04 and owners() == ["auxiliary", "primary"]
		and world.labels.primary.text.ends_with(" /  2"),
		"early isolation handle springs back")
	await use("load_set")
	await use("handoff")
	await wait_done()

func verify_b() -> void:
	await approach("support")
	await press("support")
	await startup()
	await pilot()
	await position_at(CABINET_VIEW)
	await press("handoff")
	await position_at(Vector3(0, 0, 3.38))
	await aim(OVERVIEW)
	await wait_step("auxiliary_accepted_demand")
	check(world.shown.output == "accepting" and world.shown.reference == "valid" and owners() == ["auxiliary", "auxiliary"]
		and not world.completed, "B accepted critical demand before any support drop")
	await capture("02_demand_accepted")
	await wait_step("useful_support_insufficient")
	await sample("full_load_failure", .26)
	await wait_step("guard_path_retook_load")
	check(world.shown.output == "fallen" and world.shown.reference == "valid"
		and owners() == ["continuity", "continuity"], "B both load flags pin to guard after output falls")
	await capture("03_output_drop_guard")
	await sample("guarded_fallback", .38)
	await wait_done()
	check(owners() == ["primary", "primary"] and world.model.receipt("handoff").rollback_result == "restored",
		"B critical loads restored to Primary after visible guard takeover")
	await use("reset")
	await use("handoff")
	# Operate five real fixtures during this full-demand trial. The indicators and
	# receipt must remain on the launch revision even as physical controls move.
	for control in ["mode", "guard", "load_set", "compatibility", "support_setting"]:
		await use(control)
	check(world.running, "five fixture edits occur before frozen attempt ends")
	await wait_done()
	var old: Dictionary = world.model.receipt("handoff")
	check(old.previous and old.mode == "live" and old.compatibility_result == "matched" and old.continuity_result == "held"
		and old.requested_loads == TransferModel.LOADS and old.support_result == "insufficient",
		"B physical control edits leave frozen mode, match, support, guard and loads intact")
	check(world._ui("PREVIOUS") in world.receipt_views.handoff.text, "old handoff visible and marked previous")
	await use("handoff")
	await wait_done()
	var new: Dictionary = world.model.receipt("handoff")
	check(new.mode == "isolated" and new.requested_loads == ["circulation"]
		and new.outcome == "continuity_capacity" and new.compatibility_result == "mismatch",
		"next launch uses edited mode, match, guard and load set")
	for control in ["mode", "guard", "compatibility", "load_set", "load_set", "reset"]:
		await use(control)
	await full_handoff()

func verify_c(support_first: bool) -> void:
	if support_first:
		await use("support")
		await use("support_setting")
	else:
		await use("primary")
	await startup()
	await use("reference")
	await position_at(ENTRY_VIEW)
	await aim(OVERVIEW)
	await wait_step("reference_witness_lost")
	check(world.shown.reference == "lost" and world.reference_flag.position.y < 1.60
		and world.shown.auxiliary_running and world.shown.output == "unloaded" and owners() == ["primary", "primary"],
		"C Primary reference alone drops while both loads stay on Primary")
	await capture("02_reference_drop_primary_holds")
	await sample("reference_drop", .24)
	await wait_done()
	await use("compatibility")
	await use("pilot")
	await wait_done()
	var evidence: Dictionary = world.model.receipt("pilot")
	check(evidence.outcome == "reference_lost" and evidence.compatibility_result == "mismatch"
		and owners() == ["primary", "primary"], "C changing compatibility still reproduces reference loss")
	await use("compatibility")
	await use("mode")
	await pilot()
	check(world.model.receipt("pilot").handoff_reference == "valid" and world.model.receipt("pilot").primary_reference == "lost",
		"C isolated reference qualifies while Primary live reference remains lost")
	if not support_first:
		await use("handoff")
		await wait_done()
		check(world.model.receipt("handoff").outcome == "support_insufficient" and owners() == ["primary", "primary"],
			"C isolated handoff exposes remaining support fault and rolls back")
		await use("support_setting")
		await use("reset")
	await full_handoff()

func startup() -> void:
	await use("start")
	await aim(Vector3(2.53, 1.58, -.33))
	var angle: float = world.auxiliary_wheel.rotation.z
	await sample("auxiliary_startup", .40)
	check(world.auxiliary_wheel.rotation.z != angle, "startup visibly turns Auxiliary machinery")
	await pause(.57)
	check(world.shown.auxiliary_running and not world.completed, "Auxiliary running is local success")

func pilot() -> void:
	await position_at(CABINET_VIEW)
	await press("pilot")
	await aim(OVERVIEW)
	await wait_step("pilot_demand_held")
	check(world.shown.pilot and owners() == ["primary", "primary"] and not world.completed,
		"limited pilot physically runs while critical loads stay on Primary")
	await sample("pilot", .25)
	await wait_done()
	check(world._ui("PILOT HELD") in world.receipt_views.pilot.text, "pilot result remains separately readable")
	await capture("pilot_retained")

func full_handoff() -> void:
	await position_at(CABINET_VIEW)
	await press("handoff")
	await aim(OVERVIEW)
	await sample("full_transfer", 1.52)
	await wait_done()

func finish_transfer() -> void:
	check(owners() == ["auxiliary", "auxiliary"] and not world.completed, "both loads transferred but unconfirmed")
	await position_at(LOAD_VIEW)
	await aim(Vector3(0, 1.68, -4.49))
	var before: float = world.load_views.circulation.rotor.rotation.z
	var other: float = world.load_views.diagnostics.rotor.rotation.z
	await sample("both_loads_moving", .53)
	check(before != world.load_views.circulation.rotor.rotation.z and other != world.load_views.diagnostics.rotor.rotation.z,
		"both critical load operation witnesses move")
	await use("isolate")
	check(not world.model.state().primary.available and not world.completed and owners() == ["auxiliary", "auxiliary"],
		"safe Primary isolation still needs fresh commissioning")
	await position_at(CABINET_VIEW)
	await press("full_service")
	await aim(OVERVIEW)
	await sample("final_commissioning", 1.2)
	await wait_done()
	check(world.completed and world.model.receipt("full_service").outcome == "full_service_confirmed"
		and world.labels.sector.text == world._ui("AUXILIARY SERVICE VERIFIED"), "fresh commissioning alone completes")
	await position_at(LOAD_VIEW)
	await aim(Vector3(0, 1.56, -4.49))
	await capture("04_final_auxiliary_service")

func owners() -> Array:
	return [world.shown.owners.circulation, world.shown.owners.diagnostics]

func approach(id: String) -> void:
	var at: Vector3 = world.fixtures[id].position
	await position_at(Vector3(at.x, 0, 1.17))

func position_at(at: Vector3) -> void:
	world.player.position = at + Vector3.UP * .041
	world.player.velocity = Vector3.ZERO
	await physics_frame
	await process_frame

func use(id: String) -> void:
	await approach(id)
	await press(id)

func verify_telemetry() -> void:
	var last := ""
	var active := ""
	var step := 0
	var completions := 0
	var first_zones := {}
	var load_state := {"circulation": "primary", "diagnostics": "primary"}
	var starts := []
	var results := []
	for pair in TransferModel.TEST_EVENTS.values():
		starts.append(pair[0])
		results.append(pair[1])
	for event in world.model.events():
		var data: Dictionary = event.data
		if event.event_type in starts:
			check(active.is_empty() and data.previous_test_uuid == last, "trace chains test launches")
			active = data.test_uuid
			step = 0
		elif event.event_type == "ordered_consequence":
			step += 1
			check(active == data.test_uuid and step == data.step_index
				and data.witnesses.owners.values().all(func(owner): return owner != "none"), "ordered visual witness retains continuity")
		elif event.event_type == "critical_load_source_changed":
			check(load_state[data.load] == data.before.source and data.after.operational, "per-load source and operation reconstruct")
			load_state[data.load] = data.after.source
		elif event.event_type in results:
			check(data.test_uuid == active and step > 0 and data.final_loads.circulation.source == load_state.circulation
				and data.final_loads.diagnostics.source == load_state.diagnostics, "presented steps and actual ownership correlate to outcome")
			last = active
			active = ""
		elif event.event_type == "mission_completed":
			check(data.test_uuid == last, "completion tied to last fresh test")
			completions += 1
		elif event.event_type == "approach_zone" and data.first_approach:
			first_zones[data.zone] = true
	check(completions == 1 and active.is_empty() and first_zones.has_all(["aisle", "primary", "auxiliary", "transfer", "critical_loads"]),
		"trace contains one completion and all first approaches")

func path(name: String) -> String:
	return "%s/%s_%s" % [MB06_OUTPUT, run_name, name]
