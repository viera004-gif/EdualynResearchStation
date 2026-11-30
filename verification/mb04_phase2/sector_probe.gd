extends "res://verification/mb04_phase1/sector_probe.gd"

const ROUTER := Vector3(-2.65, 0, 1.95)
const AISLE := Vector3(1.38, 0, 1.65)
const HARDWARE := Vector3(1.38, 0, -.82)
const CORNER := Vector3(1.38, 0, -2.60)
const RECEIVER := Vector3(2.85, 0, -2.33)
const RECEIVER_OVERVIEW := Vector3(3.12, 0, -1.82)
var family := ""
var test_count := 0

func run() -> void:
	create_timer(100).timeout.connect(func(): quit(3))
	world = Sector.instantiate()
	root.add_child(world)
	family = world.network.family_id
	if family not in ["B", "C"]:
		check(false, "select B or C through --mb04-family")
		quit(2)
		return
	await pause(.4)
	check(world.network.revision == 0 and world.player.is_on_floor(), "standalone deterministic entry " + family)
	check(await walk_to(ROUTER), "walk to router")
	await capture("entry")
	await launch_test("downstream_stop_live" if family == "B" else "dual_cross_feed_live")
	if family == "B":
		await verify_downstream()
	else:
		await verify_cross_feed()
	check(trace_links(), "one outcome per launch, complete identity chain and arrival replay")
	check(world.export_trace("res://.cache/mb04_phase2_%s_trace.json" % family) == OK, "raw trace exported")
	if not profile.is_empty():
		var file := FileAccess.open("res://.cache/mb04_phase2_%s_profile.json" % family, FileAccess.WRITE)
		file.store_string(JSON.stringify(profile, "\t"))
	quit(2 if failed else 0)

func verify_downstream() -> void:
	check(world.retained.downstream_receipt.state == "MISSING" and not world.service_confirmed, "initial C interruption")
	check(await walk_to(Vector3(-.74, 0, .48)), "walk to B")
	await press("B")
	check(world.events.back().metadata.receipt.sample.pulse_id == 1 and
		world.events.back().metadata.receipt.sample.detected, "measurement inspection gives current B detection")
	check(latched("B_OUT") and not latched("C"), "outgoing witness stays raised while receiver stays down")
	check(await walk_to(ROUTER), "return to isolate auxiliary route")
	await press("ROUTE_SELECTOR")
	await launch_test()
	check(world.retained.launch.mode == "ISOLATED" and world.retained.reports.B.detected and
		world.retained.downstream_receipt.state == "MISSING", "auxiliary isolation preserves the physical stop")
	check(await walk_to(Vector3(-.74, 0, .48)), "return to capture B outgoing on the same pulse as C")
	await press("B")
	await capture("junction")
	await go_to_receiver()
	await press("C")
	check("NO ARRIVAL" in world.views.C.text, "C retained missing-arrival display")
	await sample("downstream_stop", .65)
	await capture("missing_receiver")
	await go_from_receiver()
	await press("DOWNSTREAM_CONNECTION")
	check(world.network.downstream_connection_state == "SEATED" and not world.service_confirmed and
		world.retained.downstream_receipt.state == "MISSING" and "PREVIOUS" in world.views.C.text,
		"local reseat retains the previous missing receipt")
	await aim_at(world.fixtures.DOWNSTREAM_CONNECTION.global_position)
	await pause(.22)
	await capture("seated_contact")
	await press("DOWNSTREAM_CONNECTION")
	check(world.network.downstream_connection_state == "OPEN", "contact is physically reversible")
	await press("DOWNSTREAM_CONNECTION")
	check(await walk_to(AISLE) and await walk_to(ROUTER), "return from contact to router")
	await launch_test()
	check(world.retained.downstream_receipt.state == "ARRIVED" and not world.service_confirmed,
		"isolated recovery reaches C without stabilizing")
	await confirm_normal()

func verify_cross_feed() -> void:
	check(world.retained.launch.dual_channel_normal_service and latched("C_CROSS") and latched("RAIL_C"),
		"dual service retains both the expected rail port and unexpected cross port")
	await go_to_receiver()
	await press("C")
	check("UNEXPECTED || ARRIVAL" in world.views.rail_c.text and
		world.events.back().metadata.receipt.branch_receipts.unexpected_branch.pulse_id == 1,
		"physical cross port and inspected receipt retain the offending pulse")
	check(await walk_to(RECEIVER_OVERVIEW), "frame both receiver panels and port witnesses")
	await aim_at(Vector3(3.16, 1.09, -3.10))
	await sample("dual_cross_feed", .65)
	await capture("cross_feed")
	await go_from_receiver()
	check(await walk_to(AISLE) and await walk_to(ROUTER), "return to select individual routes")
	await press("ROUTE_SELECTOR")
	await launch_test()
	check(latched("C") and not latched("RAIL_C") and not latched("C_CROSS") and not world.service_confirmed,
		"backbone-only pulse reaches its receiver cleanly")
	await press("ROUTE_SELECTOR")
	await launch_test()
	check(not latched("C") and latched("RAIL_C") and not latched("C_CROSS") and not world.service_confirmed,
		"rail-only pulse reaches its receiver cleanly")
	await go_to_receiver()
	check(await walk_to(RECEIVER_OVERVIEW), "frame isolated-route receipts")
	await aim_at(Vector3(3.16, 1.09, -3.10))
	await sample("isolated_rail", .65)
	await capture("isolated_rail")
	await go_from_receiver()
	check(await walk_to(AISLE) and await walk_to(ROUTER), "return to restore both routes")
	await press("ROUTE_SELECTOR")
	await launch_test()
	check(latched("C_CROSS"), "bringing the two intact routes back together reproduces interference")
	await press("ROUTE_SELECTOR")
	check(await walk_to(AISLE) and await walk_to(HARDWARE), "walk to the physical crossing")
	await press("CHANNEL_SEPARATOR")
	check(world.network.cross_feed_state == "SEPARATED" and not world.service_confirmed and
		world.retained.branch_receipts.unexpected_branch.arrived and "PREVIOUS" in world.views.rail_c.text,
		"separator preserves the prior dual-route receipt")
	await pause(.22)
	await capture("separator")
	await press("CHANNEL_SEPARATOR")
	check(world.network.cross_feed_state == "BRIDGED", "cross-link correction is reversible")
	await press("CHANNEL_SEPARATOR")
	check(await walk_to(AISLE) and await walk_to(ROUTER), "return from crossing to router")
	await launch_test()
	check(latched("C") and not world.service_confirmed, "corrected backbone-only test cannot stabilize")
	await press("ROUTE_SELECTOR")
	await confirm_normal()
	check(latched("C") and latched("RAIL_C") and not latched("C_CROSS"),
		"confirmation requires both expected ports with a quiet cross port")

func confirm_normal() -> void:
	await press("ROUTE_SELECTOR")
	check(not world.service_confirmed and world.network.mode == "NORMAL", "normal mode alone does not confirm")
	await launch_test()
	check(world.service_confirmed and "SERVICE CONFIRMED" in world.views.router.text, "fresh normal pulse stabilizes standalone")
	await sample("normal_confirmation", .65)
	await capture("confirmed")

func go_to_receiver() -> void:
	check(await walk_to(AISLE) and await walk_to(CORNER) and await walk_to(RECEIVER), "walk around divider to C")

func go_from_receiver() -> void:
	check(await walk_to(CORNER) and await walk_to(HARDWARE), "walk from C to connection aisle")

func launch_test(profile_state := "") -> void:
	var expected := test_count + 1
	await press("TEST_LEVER")
	if profile_state.is_empty() or DisplayServer.get_name() == "headless":
		await pause(1.8)
	else:
		await aim_at(Vector3(.30, .58, -.85))
		await pause(.52)
		await sample(profile_state, .62)
		await pause(.65)
	check(not world.running and world.retained.get("launch", {}).get("pulse_id") == expected, "manual pulse %d retains outcome" % expected)
	test_count = expected

func latched(witness: String) -> bool:
	return world.contacts[witness].position.y > world.contact_rest[witness]

func trace_links() -> bool:
	var starts: Array = world.events.filter(func(event): return event.event_type == "signal_test_started")
	var results: Array = world.events.filter(func(event): return event.event_type == "signal_test_result")
	var pulses: Array = world.events.filter(func(event): return event.event_type == "signal_pulse_progress")
	var success: Array = world.events.filter(func(event): return event.event_type == "standalone_success")
	if starts.size() != test_count or results.size() != test_count or success.size() != 1:
		return false
	var previous := ""
	var seen := {}
	for index in range(test_count):
		var start: Dictionary = starts[index].metadata
		var outcome: Dictionary = results[index].metadata
		if start.attempt_uuid in seen or start.previous_test_uuid != previous or outcome.previous_test_uuid != previous:
			return false
		if start.attempt_uuid != outcome.attempt_uuid or start.launch != outcome.launch or outcome.launch != outcome.result.launch:
			return false
		if start.pulse_id != index + 1 or start.pulse_id != outcome.pulse_id or start.launch.family_id != family:
			return false
		var arrivals: Array = outcome.result.arrivals.duplicate()
		for event in pulses:
			var progress: Dictionary = event.metadata
			if progress.attempt_uuid == start.attempt_uuid:
				if progress.previous_test_uuid != previous or progress.launch != start.launch or progress.pulse_id != start.pulse_id:
					return false
				var occurrence: int = arrivals.find(progress.arrival)
				if occurrence < 0:
					return false
				arrivals.remove_at(occurrence)
		if not arrivals.is_empty():
			return false
		seen[start.attempt_uuid] = true
		previous = start.attempt_uuid
	return success[0].metadata.attempt_uuid == previous

func capture(id: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	check(root.get_texture().get_image().save_png("res://.cache/mb04_phase2_%s_%s.png" % [family, id]) == OK,
		"capture " + id)
