extends SceneTree

const Model := preload("res://scripts/intervention/mb05/dual_system_model.gd")
const Program := preload("res://scripts/program/module_bay_program.gd")

var failures := 0
var checks := 0

func _initialize() -> void:
	family_a()
	family_b()
	family_c(true)
	family_c(false)
	freshness()
	cross_family()
	compare_routes()
	progression()
	print("MB05 Phase 1: %d checks, %d failures" % [checks, failures])
	quit(0 if failures == 0 else 1)

func check(condition: bool, description: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		printerr("FAIL: ", description)

func test(model: Model, mode: String) -> Dictionary:
	check(not model.launch_test(mode).is_empty(), "accepted " + mode)
	return model.resolve_test()

func drops_after_response(receipt: Dictionary) -> bool:
	var steps: Array = receipt.sequence
	return steps.has("pump_responded") and steps.has("pump_supply_dropped") and steps.has("return_decayed") and (
		steps.find("pump_responded") < steps.find("pump_supply_dropped")) and (
		steps.find("pump_supply_dropped") < steps.find("return_decayed")) and not receipt.cooling.pump_sustained

func confirm(model: Model) -> Dictionary:
	model.reset_protection()
	model.set_drive_mode("service")
	return test(model, "linked_load")

func family_a() -> void:
	var model := Model.new("A", "family-a")
	check(model.inspect("feeder").load_test_state == "unloaded" and model.state().power.feeder_stable,
		"A feeder appears acceptable unloaded")
	check(drops_after_response(test(model, "feeder_load")) and not model.state().cooling.pump_commanded,
		"A feeder diagnostic applies temporary demand")
	var restart := test(model, "pump_restart")
	check(drops_after_response(restart) and not restart.cooling.thermal_permit,
		"A restart shows pump response, followed by lost supply and flow")
	check(restart.power.main_contact_under_demand == "released" and restart.sequence.has("main_contact_released"),
		"A demand localizes the drop to the MAIN contact")
	model.set_bypass("divert")
	var wrong := test(model, "circulation")
	check(drops_after_response(wrong) and wrong.cooling.initial_return < restart.cooling.initial_return,
		"A wrong diversion weakens brief drive return while supply still drops")
	model.set_bypass("service")
	model.set_feeder_route("AUXILIARY")
	check(test(model, "circulation").cooling.thermal_permit, "A AUXILIARY supplies the pump locally")
	check(confirm(model).drive.outcome == "auxiliary_pump_only", "A AUXILIARY cannot power normal service")
	model.set_feeder_route("MAIN")
	model.set_feeder_contact("seated")
	check(not model.state().cooling.pump_commanded, "A reseated feeder requires restart")
	check(test(model, "pump_restart").cooling.thermal_permit, "A restarted pump proves circulation")
	model.set_feeder_contact("marginal")
	check(drops_after_response(test(model, "circulation")), "A reversal restores feeder fault")
	model.set_feeder_contact("seated")
	check(test(model, "pump_restart").cooling.pump_sustained, "A recovers after reversal")
	check(confirm(model).linked_pass and model.state().power.drive_branch_supply, "A linked commissioning succeeds")
	verify_trace(model, ["subsystem_inspected", "pump_action"])

func family_b() -> void:
	var model := Model.new("B", "family-b")
	model.reset_protection()
	var reset: Dictionary = model.events().back().data
	check(reset.detail.mechanism_responded and reset.detail.feeder_stable and reset.detail.pump_branch_supply
		and not reset.detail.thermal_permit and not model.state().protection.rearmed,
		"B reset responds with stable power and absent permit")
	var result := test(model, "circulation")
	check(result.cooling.pump_sustained and result.cooling.bypass_flow > result.cooling.coolant_return
		and not result.cooling.thermal_permit, "B sustained pump exposes diversion")
	model.set_feeder_route("AUXILIARY")
	var previous := model.retained_evidence()
	check(previous.previous and previous.power.feeder_route == "MAIN" and previous.power.feeder_stable,
		"B route change preserves the original stable MAIN result")
	var alternate := test(model, "circulation")
	check(alternate.power.feeder_route == "AUXILIARY" and alternate.power.feeder_stable
		and alternate.cooling.coolant_return == result.cooling.coolant_return, "B route change does not improve cooling")
	check(confirm(model).drive.outcome == "auxiliary_pump_only", "B AUXILIARY cannot certify normal service")
	model.set_feeder_route("MAIN")
	model.set_feeder_contact("marginal")
	check(drops_after_response(test(model, "circulation")), "B wrong feeder intervention adds supply loss")
	model.set_feeder_contact("seated")
	check(not test(model, "pump_restart").cooling.thermal_permit, "B feeder correction leaves original fault")
	model.set_bypass("service")
	check(test(model, "circulation").cooling.thermal_permit and not model.state().completion_eligible,
		"B cooling passes locally")
	model.reset_protection()
	model.set_bypass("divert")
	check(not test(model, "circulation").cooling.thermal_permit and not model.state().protection.rearmed,
		"B bypass reversal loses permit and protection latch")
	model.set_bypass("service")
	check(test(model, "circulation").cooling.thermal_permit and not model.state().protection.rearmed,
		"B recovery restores permit and requires a fresh reset")
	model.set_feeder_route("AUXILIARY")
	var wrong_route := confirm(model)
	check(wrong_route.cooling.thermal_permit and wrong_route.protection.rearmed
		and wrong_route.drive.outcome == "auxiliary_pump_only" and not model.state().completion_eligible,
		"B even with cooling and protection restored, AUXILIARY cannot commission")
	model.set_feeder_route("MAIN")
	check(confirm(model).linked_pass, "B linked commissioning succeeds")
	verify_trace(model, ["pump_action"])

func family_c(power_first: bool) -> void:
	var model := Model.new("C", "family-c-power" if power_first else "family-c-cooling")
	model.inspect("feeder" if power_first else "manifold")
	var initial := test(model, "feeder_load" if power_first else "pump_restart")
	check(drops_after_response(initial) and initial.cooling.initial_return == 30,
		"C unstable feeder obscures a weak return")
	check(initial.power.main_contact_under_demand == "held" and initial.sequence.has("main_outgoing_dropped")
		and initial.power.auxiliary_rating == "pump_and_drive", "C demand identifies an outgoing drop and a rated alternate")
	model.reset_protection()
	check(not model.state().protection.rearmed, "C premature reset reveals missing permit")
	check(test(model, "linked_load").drive.outcome == "parked", "C parked commissioning only proves isolated behavior")
	if power_first:
		model.set_feeder_contact("marginal")
		model.set_feeder_contact("seated")
		var reseated := test(model, "pump_restart")
		check(drops_after_response(reseated) and reseated.sequence.has("main_outgoing_dropped"),
			"C actual reseat restores the contact but does not fix the outgoing path")
		model.set_feeder_route("AUXILIARY")
		var exposed := test(model, "circulation")
		check(exposed.power.feeder_stable and exposed.cooling.pump_sustained
			and exposed.cooling.bypass_flow == 70 and not exposed.cooling.thermal_permit,
			"C power first exposes diversion at sustained demand")
		check(not confirm(model).linked_pass, "C commissioning after feeder alone fails")
		model.set_bypass("service")
	else:
		model.set_bypass("service")
		var exposed := test(model, "circulation")
		check(drops_after_response(exposed) and exposed.cooling.initial_return > initial.cooling.initial_return,
			"C cooling first improves brief return and exposes remaining feeder loss")
		check(not confirm(model).linked_pass, "C commissioning after cooling alone fails")
		model.set_feeder_route("AUXILIARY")
	check(test(model, "pump_restart").cooling.thermal_permit, "C both corrections restore useful cooling")
	model.set_bypass("divert")
	check(test(model, "circulation").cooling.pump_sustained and not model.state().cooling.thermal_permit,
		"C bypass reversal preserves power and loses permit")
	model.set_bypass("service")
	model.set_feeder_route("MAIN")
	check(drops_after_response(test(model, "circulation")), "C feeder reversal loses sustained flow")
	model.set_feeder_route("AUXILIARY")
	test(model, "pump_restart")
	check(confirm(model).linked_pass, "C linked commissioning succeeds after either order and both reversals")
	verify_trace(model, ["subsystem_inspected", "pump_action"])

func freshness() -> void:
	var model := Model.new("B", "freshness")
	model.set_bypass("service")
	model.reset_protection()
	check(not model.state().completion_eligible, "local feeder, pump, permit and protection are insufficient")
	check(test(model, "linked_load").drive.outcome == "parked", "parked drive cannot commission")
	model.set_drive_mode("isolated")
	check(test(model, "linked_load").drive.outcome == "isolated", "isolated drive cannot commission")
	model.set_drive_mode("service")
	check(model.state().power.drive_branch_supply and not model.state().completion_eligible,
		"energized drive branch still requires demonstrated load acceptance")
	var launch := model.launch_test("linked_load")
	check(model.state().linked_test_active and model.state().current_test_revision == launch.revision
		and model.launch_test("circulation").is_empty(), "active linked snapshot excludes another launch")
	launch.controls.bypass = "divert"
	model.set_bypass("divert")
	var old := model.resolve_test()
	check(old.linked_pass and old.previous and old.controls.bypass == "service"
		and not model.state().completion_eligible, "in-flight pass freezes inputs and cannot certify changed hardware")
	model.set_bypass("service")
	model.reset_protection()
	check(model.retained_evidence().test_uuid == old.test_uuid and model.retained_evidence().previous
		and model.retained_evidence().linked_pass, "old receipt remains readable after returning controls")
	var first := test(model, "linked_load")
	var safe_receipt := model.retained_evidence()
	safe_receipt.cooling.coolant_return = 0
	check(model.retained_evidence().cooling.coolant_return == 100, "receipt consumers cannot rewrite retained evidence")
	model.set_bypass("service")
	check(model.state().revision == first.revision and model.state().completion_eligible,
		"repeating an unchanged control preserves current confirmation")
	var second := test(model, "linked_load")
	check(first.linked_pass and second.linked_pass and second.test_uuid != first.test_uuid
		and second.previous_test_uuid == first.test_uuid and first.revision == second.revision,
		"identical setup generates fresh chained IDs")
	for key in ["controls", "power", "cooling", "protection", "drive", "sequence"]:
		check(first[key] == second[key], "repeated equivalent evidence: " + key)
	model.set_drive_mode("isolated")
	check(model.retained_evidence().previous and not model.state().whole_system_stable,
		"changing controls invalidates current confirmation")
	var completion_count := 0
	for event in model.events():
		if event.event_type == "mission_completed":
			completion_count += 1
	check(completion_count == 1, "stale in-flight pass and repeat do not emit extra completion")
	var reverse := Model.new("A", "stale-failure")
	reverse.launch_test("pump_restart")
	reverse.set_feeder_contact("seated")
	check(drops_after_response(reverse.resolve_test()), "mid-flight repair cannot rewrite old failure")
	check(test(reverse, "pump_restart").cooling.pump_sustained, "next test uses repaired hardware")
	var reroute := Model.new("C", "frozen-route")
	reroute.launch_test("pump_restart")
	reroute.set_feeder_route("AUXILIARY")
	var main_result := reroute.resolve_test()
	check(main_result.previous and main_result.controls.feeder_route == "MAIN"
		and main_result.power.feeder_route == "MAIN" and drops_after_response(main_result),
		"in-flight route change preserves frozen MAIN behavior")
	var auxiliary_result := test(reroute, "circulation")
	check(not auxiliary_result.previous and auxiliary_result.previous_test_uuid == main_result.test_uuid
		and auxiliary_result.power.feeder_route == "AUXILIARY" and auxiliary_result.power.feeder_stable,
		"next test measures AUXILIARY independently")
	verify_trace(model)

func cross_family() -> void:
	var expected := {"A_sequence": ["A"], "B_sequence": ["B"], "C_sequence": ["C"],
		"previous_universal": ["A", "B"], "naive_all_controls": ["C"], "auxiliary_only": []}
	for recipe in expected:
		var passes: Array[String] = []
		for family in ["A", "B", "C"]:
			var model := Model.new(family, "%s-%s" % [family, recipe])
			match recipe:
				"A_sequence":
					test(model, "feeder_load")
					model.set_feeder_contact("seated")
				"B_sequence":
					test(model, "circulation")
					model.set_bypass("service")
				"C_sequence":
					test(model, "pump_restart")
					model.set_feeder_route("AUXILIARY")
					model.set_bypass("service")
				"previous_universal":
					model.set_feeder_contact("seated")
					model.set_bypass("service")
				"naive_all_controls":
					apply_sweep_setting(model, model.state(), 7)
				"auxiliary_only":
					model.set_feeder_route("AUXILIARY")
			if recipe not in ["B_sequence", "C_sequence"]:
				test(model, "pump_restart")
			var result := confirm(model)
			if result.linked_pass:
				passes.append(family)
			check(result.linked_pass == (family in expected[recipe]), "fixed recipe %s/%s" % [recipe, family])
		print("Recipe ", recipe, " passes=", passes)
	# Every family starts on MAIN. A fixed route-operation sequence therefore
	# ends on the same route in every family, regardless of its other actions.
	for family in ["A", "B", "C"]:
		for mask in range(8):
			var model := Model.new(family, "%s-terminal-%d" % [family, mask])
			apply_sweep_setting(model, model.state(), mask)
			test(model, "pump_restart")
			var result := confirm(model)
			var expected_masks: Array = {"A": [1], "B": [4], "C": [6, 7]}[family]
			check(result.linked_pass == (mask in expected_masks), "exclusive accepted configuration %s/%d" % [family, mask])

func verify_trace(model: Model, additional_kinds: Array[String] = []) -> void:
	var index := 0
	var previous := ""
	var pending: Dictionary = {}
	var last_action_state: Dictionary = {}
	var kinds := {}
	for event in model.events():
		index += 1
		check(event.event_index == index, "trace ordering")
		kinds[event.event_type] = true
		var data: Dictionary = event.data
		match event.event_type:
			"mb05_run_started":
				last_action_state = data.state
			"feeder_action", "pump_action", "cooling_control_changed", "protection_action":
				check(data.before.revision == last_action_state.revision, "control revisions reconstruct")
				if data.control == "feeder_route":
					check(data.detail.route_before == data.before.power.feeder_route
						and data.detail.route_after == data.after.power.feeder_route, "route transition reconstructs")
				last_action_state = data.after
			"test_started":
				check(pending.is_empty() and data.previous_test_uuid == previous, "trace launch correlation")
				pending = data
			"test_result":
				for key in ["test_uuid", "previous_test_uuid", "revision", "family_id", "mode", "controls", "baseline"]:
					check(pending.get(key) == data[key], "frozen trace field: " + key)
				for key in ["power", "cooling", "protection", "drive", "sequence"]:
					check(data.has(key), "trace outcome field: " + key)
				check(data.power.feeder_route == pending.controls.feeder_route
					and data.power.feeder_contact == pending.controls.feeder_contact, "route and contact match the frozen test")
				previous = data.test_uuid
				pending = {}
			"retained_evidence_updated", "linked_service_confirmed", "mission_completed":
				check(data.test_uuid == previous, "retained or completion event links to latest result")
	check(pending.is_empty() and previous == model.retained_evidence().test_uuid, "trace reconstructs retained receipt")
	for kind in ["mb05_run_started", "feeder_action", "cooling_control_changed",
		"protection_action", "test_started", "test_result", "subsystem_state_changed",
		"retained_evidence_updated", "subsystem_stabilized", "linked_service_confirmed", "mission_completed"] + additional_kinds:
		check(kinds.has(kind), "required kind emitted: " + kind)

func compare_routes() -> void:
	for family in ["A", "B", "C"]:
		var led := Model.new(family, "led-" + family)
		var demand := test(led, "circulation" if family == "B" else "pump_restart")
		if demand.sequence.has("main_contact_released"):
			led.set_feeder_contact("seated")
			test(led, "pump_restart")
		elif demand.sequence.has("main_outgoing_dropped") and demand.power.auxiliary_rating == "pump_and_drive":
			led.set_feeder_route("AUXILIARY")
		var flow: Dictionary = led.state().cooling
		if flow.pump_sustained and not flow.thermal_permit:
			led.set_bypass("service")
		check(confirm(led).linked_pass, "evidence-led completion " + family)
		var blind := Model.new(family, "blind-" + family)
		var initial := blind.state()
		# Toggle every repair control first, then visit each remaining combination
		# with one flip per attempt. Only the commissioning result guides stopping.
		for mask in [7, 6, 4, 5, 1, 0, 2, 3]:
			apply_sweep_setting(blind, initial, mask)
			if not blind.state().cooling.pump_commanded:
				test(blind, "pump_restart")
			if confirm(blind).linked_pass:
				break
		check(blind.state().completion_eligible, "blind sweep completion " + family)
		var led_counts := metrics(led, family)
		var blind_counts := metrics(blind, family)
		check(led_counts.actions < blind_counts.actions and led_counts.tests <= blind_counts.tests
			and led_counts.unnecessary_changes < blind_counts.unnecessary_changes,
			"evidence-led route beats toggle-all sweep " + family)
		print("Comparison ", family, " led=", led_counts, " blind=", blind_counts)

func apply_sweep_setting(model: Model, initial: Dictionary, mask: int) -> void:
	var start_contact: String = initial.power.feeder_contact
	var opposite_contact := "marginal" if start_contact == "seated" else "seated"
	var start_bypass: String = initial.cooling.bypass
	var opposite_bypass := "divert" if start_bypass == "service" else "service"
	var contact := opposite_contact if mask & 1 else start_contact
	var route := "AUXILIARY" if mask & 2 else "MAIN"
	var bypass := opposite_bypass if mask & 4 else start_bypass
	var current := model.state()
	if current.power.feeder_contact != contact:
		model.set_feeder_contact(contact)
	if current.power.feeder_route != route:
		model.set_feeder_route(route)
	if current.cooling.bypass != bypass:
		model.set_bypass(bypass)

func metrics(model: Model, family: String) -> Dictionary:
	var counts := {"actions": 0, "tests": 0, "reversals": 0, "unnecessary_changes": 0}
	var changes := {}
	var unnecessary_controls: Array = {"A": ["bypass", "feeder_route"],
		"B": ["feeder_contact", "feeder_route"], "C": ["feeder_contact"]}[family]
	for event in model.events():
		match event.event_type:
			"test_started":
				counts.tests += 1
				counts.actions += 1
			"feeder_action", "cooling_control_changed", "protection_action", "subsystem_inspected":
				counts.actions += 1
				var data: Dictionary = event.data
				var control: String = data.get("control", "")
				if control in ["feeder_contact", "feeder_route", "bypass"] and data.old != data.new:
					if changes.has(control):
						counts.reversals += 1
					changes[control] = true
					if control in unnecessary_controls:
						counts.unnecessary_changes += 1
	return counts

func progression() -> void:
	var program := Program.new()
	program.catalog = JSON.parse_string(FileAccess.get_file_as_string("res://config/module_bay_program.json"))
	program.completed.assign(["MB01", "MB02", "MB03"])
	check(not program.available("MB05"), "MB05 unavailable before MB04")
	program.completed.append("MB04")
	check(program.available("MB05"), "MB04 completion unlocks MB05")
	check(not program.available("MB06"), "MB06 requires MB05 completion")
	program.completed.append("MB05")
	check(program.available("MB06"), "MB05 completion opens MB06")
	program.free()
