extends SceneTree

const Model := preload("res://scripts/intervention/mb06/transfer_model.gd")
const Program := preload("res://scripts/program/module_bay_program.gd")
const FAMILIES := ["A", "B", "C"]
const POLICIES := [
	["mode", "compatibility", "support"], ["mode", "support", "compatibility"],
	["compatibility", "mode", "support"], ["compatibility", "support", "mode"],
	["support", "mode", "compatibility"], ["support", "compatibility", "mode"]]

var failures := 0
var checks := 0

func _initialize() -> void:
	family_a()
	family_b()
	family_c(false)
	family_c(true)
	snapshots()
	truth_table()
	fixed_recipes()
	compare_routes()
	progression()
	print("MB06 Phase 1: %d checks, %d failures" % [checks, failures])
	quit(0 if failures == 0 else 1)

func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		printerr("FAIL: ", message)

func trial(model: Model, kind: String) -> Dictionary:
	check(not model.launch(kind).is_empty(), "test launch " + kind)
	return model.resolve()

func owners(state: Dictionary) -> Array:
	return [state.circulation.source, state.diagnostics.source]

func confirm(model: Model) -> void:
	check(not model.state().completion_eligible, "local transfer is insufficient")
	check(model.isolate_primary(), "Primary isolation permitted after critical transfer")
	check(not model.state().completion_eligible and model.state().stage == "primary_isolation",
		"safe isolation still requires fresh test")
	check(trial(model, "full_service").outcome == "full_service_confirmed"
		and model.state().completion_eligible, "fresh full service confirms")

func family_a() -> void:
	var model := Model.new("A", "family-a")
	check(model.inspect("primary").available and model.state().auxiliary.state == "stopped", "independent sources")
	check(trial(model, "pilot").outcome == "auxiliary_offline", "pilot gives startup evidence while stopped")
	model.start_auxiliary()
	var denied := trial(model, "pilot")
	check(denied.outcome == "compatibility_mismatch" and denied.coupler_result == "interlock_refused"
		and denied.auxiliary_output == "unloaded_stable" and denied.primary_reference == "valid",
		"A live Auxiliary with an interlock refusal")
	model.set_control("compatibility", true)
	check(model.receipt("pilot").previous and model.receipt("pilot").outcome == "compatibility_mismatch",
		"receipt read marks settled evidence previous without changing its outcome")
	check(trial(model, "pilot").outcome == "pilot_accepted" and owners(model.state().loads) == ["primary", "primary"],
		"A pilot retry passes without moving critical loads")
	check(trial(model, "full_service").outcome == "critical_transfer_unproven" and not model.state().completion_eligible,
		"pilot never satisfies commissioning")
	model.set_control("mode", "isolated")
	var wrong_mode := trial(model, "handoff")
	check(wrong_mode.outcome == "continuity_capacity" and owners(wrong_mode.final_loads) == ["primary", "primary"],
		"A wrong mode refuses before leaking critical service")
	model.set_control("mode", "live")
	model.set_control("loads", ["circulation"])
	var split := trial(model, "handoff")
	check(split.outcome == "handoff_accepted" and owners(split.final_loads) == ["auxiliary", "primary"]
		and model.state().contactor == "split", "A tracks independent critical ownership")
	check(not model.isolate_primary(), "Primary cannot isolate while diagnostics depend on it")
	check(model.reverse_transfer() and owners(model.state().loads) == ["primary", "primary"],
		"deliberate reversal restores Primary via guard")
	model.set_control("loads", ["diagnostics"])
	check(owners(trial(model, "handoff").final_loads) == ["primary", "auxiliary"], "diagnostics can move first instead")
	model.set_control("loads", ["circulation"])
	check(trial(model, "handoff").auxiliary_output == "full_demand_held", "second critical load creates full demand")
	confirm(model)
	verify_trace(model)

func family_b() -> void:
	var model := Model.new("B", "family-b")
	model.start_auxiliary()
	check(trial(model, "pilot").outcome == "pilot_accepted" and model.state().support.running
		and not model.state().support.ready, "B compatible pilot and running support still leave full demand unsupported")
	model.set_control("loads", ["circulation"])
	check(trial(model, "handoff").outcome == "handoff_accepted", "B holds one load")
	model.set_control("loads", ["diagnostics"])
	var failed_handoff := trial(model, "handoff")
	check(failed_handoff.coupler_result == "engaged" and failed_handoff.auxiliary_output == "fell_under_demand"
		and failed_handoff.sequence.find("auxiliary_accepted_demand") < failed_handoff.sequence.find("auxiliary_output_dropped"),
		"B full demand initially accepts then drops")
	check(failed_handoff.outcome == "support_insufficient" and failed_handoff.rollback_result == "restored"
		and owners(failed_handoff.final_loads) == ["primary", "primary"] and model.state().primary.available,
		"B rollback restores both loads including a previously transferred load")
	check(model.receipt("pilot").outcome == "pilot_accepted", "pilot and full demand receipts stored separately")
	check(trial(model, "handoff").outcome == "protection_latched", "reset required after rollback")
	model.set_control("support", true)
	check(model.state().support.ready, "support setting correctable")
	model.set_control("support", false)
	check(not model.state().support.ready, "support reversal restores ineffective return")
	model.set_control("support", true)
	model.reset_protection()
	model.set_control("loads", Model.LOADS)
	check(trial(model, "handoff").support_result == "ready", "B full demand holds after support correction")
	model.set_control("support", false)
	check(not model.isolate_primary(), "isolation refuses after support disturbed")
	model.set_control("support", true)
	confirm(model)
	verify_trace(model)

func family_c(support_first: bool) -> void:
	var model := Model.new("C", "family-c-support" if support_first else "family-c-reference")
	if support_first:
		check(not model.inspect("support").ready, "C support inspection is a plausible start")
		model.set_control("support", true)
	model.start_auxiliary()
	model.set_control("compatibility", false)
	var before := trial(model, "pilot")
	model.set_control("compatibility", true)
	var after := trial(model, "pilot")
	check(before.outcome == "reference_lost" and after.outcome == before.outcome
		and after.sequence == ["primary_reference_present_unloaded", "reference_dropped_before_auxiliary_changed"],
		"C Primary reference fails first across compatibility changes")
	check(trial(model, "reference").outcome == "reference_lost" and model.state().primary.loaded_stability,
		"C protected supply persists despite failed reference")
	model.set_control("mode", "isolated")
	model.set_control("continuity", false)
	check(trial(model, "handoff").outcome == "continuity_capacity" and owners(model.state().loads) == ["primary", "primary"],
		"C disabled guard refuses before moving critical loads")
	model.set_control("continuity", true)
	var isolated_pilot := trial(model, "pilot")
	check(isolated_pilot.outcome == "pilot_accepted" and isolated_pilot.handoff_reference == "valid"
		and isolated_pilot.primary_reference == "lost", "C isolated trial distinguishes references")
	if not support_first:
		check(trial(model, "handoff").outcome == "support_insufficient", "C isolated path exposes remaining support fault")
		model.set_control("support", true)
		model.reset_protection()
	check(trial(model, "handoff").outcome == "handoff_accepted", "C full demand stable after both corrections")
	confirm(model)
	verify_trace(model)

func snapshots() -> void:
	var model := Model.new("B", "snapshots")
	model.start_auxiliary()
	var launch := model.launch("handoff")
	check(model.launch("pilot").is_empty(), "cannot overlap attempts")
	launch.controls.support = true
	model.set_control("mode", "isolated")
	model.set_control("compatibility", false)
	model.set_control("support", true)
	model.set_control("continuity", false)
	model.set_control("loads", ["diagnostics"])
	var old := model.resolve()
	check(old.previous and old.mode == "live" and old.compatibility_result == "matched"
		and old.support_result == "insufficient" and old.continuity_result == "held"
		and old.requested_loads == Model.LOADS, "all five launch inputs freeze")
	var next := model.launch("handoff")
	check(next.mode == "isolated" and not next.controls.compatibility and next.controls.support
		and not next.controls.continuity and next.requested_loads == ["diagnostics"],
		"next launch sees every edited control")
	check(model.resolve().outcome == "continuity_capacity", "next attempt applies new controls")
	model.set_control("mode", "live")
	model.set_control("compatibility", true)
	model.set_control("continuity", true)
	model.set_control("loads", Model.LOADS)
	model.reset_protection()
	trial(model, "handoff")
	check(model.isolate_primary() and not model.reverse_transfer(), "isolated Primary cannot serve as rollback")
	model.set_control("support", false)
	model.set_control("continuity", false)
	check(model.state().support.ready and model.state().continuity.enabled,
		"sole-source interlock refuses to remove active support or guard")
	model.launch("full_service")
	model.set_control("noncritical_connected", false)
	var stale := model.resolve()
	check(stale.outcome == "full_service_confirmed" and stale.previous and not model.state().completion_eligible,
		"in-flight pass cannot certify a changed revision")
	stale.final_loads.circulation.source = "none"
	check(model.receipt("full_service").final_loads.circulation.supplied
		and model.receipt("full_service").final_loads.circulation.source == "auxiliary",
		"caller cannot change retained evidence")
	var first := trial(model, "full_service")
	var second := trial(model, "full_service")
	check(first.outcome == second.outcome and first.sequence == second.sequence and first.final_loads == second.final_loads
		and second.previous_test_uuid == first.test_uuid and second.test_uuid != first.test_uuid, "equivalent repeat with fresh linked IDs")
	var completions := model.events().filter(func(event): return event.event_type == "mission_completed")
	check(completions.size() == 1, "completion recorded once")
	verify_trace(model)

func truth_table() -> void:
	var rows: Array[Dictionary] = []
	for family in FAMILIES:
		for mode in Model.MODES:
			for kind in ["pilot", "handoff"]:
				for mask in range(16):
					var label := "%s/%s/%s/%d" % [family, mode, kind, mask]
					var model := Model.new(family, "table-" + label)
					model.start_auxiliary()
					model.set_control("mode", mode)
					var support := bool(mask & 1)
					var match_ok := bool(mask & 2)
					var reference := bool(mask & 4)
					var continuity := bool(mask & 8)
					model.set_control("support", support)
					model.set_control("compatibility", match_ok)
					model.set_control("continuity", continuity)
					var launch := model.launch(kind)
					launch.primary.reference_under_demand = reference
					launch.continuity.isolated_reference = reference
					var expected := expected_outcome(family, mode, kind, support, match_ok, reference, continuity)
					var result := Model.evaluate(launch)
					var expected_sources := ["auxiliary", "auxiliary"] if expected == "handoff_accepted" else ["primary", "primary"]
					check(result.outcome == expected and owners(result.final_loads) == expected_sources,
						"truth table " + label)
					check(not result.sequence.is_empty() and result.rollback_result == (
						"restored" if expected == "support_insufficient" else "none"), "truth evidence " + label)
					check(result.handoff_reference == ("valid" if reference else "lost")
						and result.compatibility_result == ("matched" if match_ok else "mismatch"),
						"truth retains observed inputs " + label)
					match expected:
						"pilot_accepted":
							check(result.coupler_result == "pilot_connected" and result.support_result == "not_loaded", label)
						"handoff_accepted":
							check(result.continuity_result == "held" and result.auxiliary_output == "full_demand_held", label)
						"support_insufficient":
							check(result.support_result == "insufficient" and result.sequence.has("guard_path_retook_load"), label)
						"continuity_capacity":
							check(result.coupler_result == "open" and result.continuity_result == "capacity_refused", label)
						"compatibility_mismatch":
							check(result.coupler_result == "interlock_refused" and result.auxiliary_output == "unloaded_stable", label)
					rows.append({"family": family, "mode": mode, "demand": kind,
						"support_ready": support, "compatible": match_ok, "reference_valid": reference,
						"guard_enabled": continuity, "effective_guard_valid": continuity and (mode == "live" or family == "C"),
						"expected_outcome": expected, "verified_receipt": result})
	check(rows.size() == 192, "complete 192-row truth table")
	DirAccess.make_dir_recursive_absolute("res://.cache")
	var file := FileAccess.open("res://.cache/mb06_phase1_truth_table.json", FileAccess.WRITE)
	check(file != null, "truth table exported")
	if file != null:
		file.store_string(JSON.stringify(rows, "	"))

func expected_outcome(family: String, mode: String, kind: String, support: bool, match_ok: bool,
		reference: bool, guard_enabled: bool) -> String:
	var predicates := [reference, guard_enabled and (mode == "live" or family == "C"), match_ok]
	var first_blocker := predicates.find(false)
	if first_blocker != -1:
		return ["reference_lost", "continuity_capacity", "compatibility_mismatch"][first_blocker]
	if kind == "pilot":
		return "pilot_accepted"
	return "handoff_accepted" if support else "support_insufficient"

func fixed_recipes() -> void:
	var recipes := {"compatibility_then_transfer": ["A"], "live_every_time": [],
		"isolated_every_time": [], "support_first": ["B"], "toggle_all": [], "isolate_noncritical": [],
		"prepare_both_live": ["A", "B"], "prepare_both_isolated": ["C"]}
	for recipe in recipes:
		var passing: Array[String] = []
		for family in FAMILIES:
			var model := Model.new(family, recipe + family)
			model.start_auxiliary()
			match recipe:
				"compatibility_then_transfer":
					model.set_control("compatibility", true)
				"live_every_time":
					model.set_control("mode", "live")
				"isolated_every_time":
					model.set_control("mode", "isolated")
				"support_first":
					model.set_control("support", true)
				"toggle_all":
					var original: Dictionary = model.state().controls
					model.set_control("mode", "isolated")
					for control in ["compatibility", "support", "continuity", "noncritical_connected"]:
						model.set_control(control, not original[control])
					model.set_control("loads", ["circulation"])
				"isolate_noncritical":
					model.set_control("noncritical_connected", false)
				"prepare_both_live", "prepare_both_isolated":
					model.set_control("mode", "live" if recipe == "prepare_both_live" else "isolated")
					model.set_control("support", true)
					model.set_control("compatibility", true)
			trial(model, "handoff")
			model.isolate_primary()
			if trial(model, "full_service").outcome == "full_service_confirmed":
				passing.append(family)
		check(passing == recipes[recipe], "recipe " + recipe)
		print("Recipe ", recipe, ": ", passing)

func compare_routes() -> void:
	for family in FAMILIES:
		var led := Model.new(family, "led-" + family)
		led.start_auxiliary()
		var pilot := trial(led, "pilot")
		match pilot.outcome:
			"compatibility_mismatch":
				led.set_control("compatibility", true)
				trial(led, "pilot")
			"reference_lost":
				led.set_control("mode", "isolated")
				trial(led, "pilot")
		if pilot.outcome != "compatibility_mismatch" and not led.inspect("support").ready:
			led.set_control("support", true)
		trial(led, "handoff")
		confirm(led)
		var led_metrics := metrics(led, family)
		var counts: Array[int] = []
		var led_advantage := 0
		for policy in POLICIES:
			var blind := blind_sweep(family, policy)
			var blind_metrics := metrics(blind, family)
			counts.append(blind_metrics.actions)
			if led_metrics.actions <= blind_metrics.actions:
				led_advantage += 1
			print("Comparison ", family, " ", policy, " led=", led_metrics, " blind=", blind_metrics)
		check(led_advantage >= 3, "evidence leads or ties at least half the control-order sweeps for " + family)
		print("Summary ", family, " blind actions=", counts, " led actions=", led_metrics.actions)

func blind_sweep(family: String, policy: Array) -> Model:
	var model := Model.new(family, "blind-%s-%s" % [family, policy[0]])
	model.start_auxiliary()
	var initial: Dictionary = model.state().controls
	# Try the untouched configuration, then sweep neighboring positions with
	# one change per step. Branch only on acceptance or a latched protection.
	for index in range(8):
		var mask := index ^ (index >> 1)
		for bit in range(policy.size()):
			var key: String = policy[bit]
			var alternate: Variant = "isolated" if key == "mode" else not initial[key]
			var setting: Variant = alternate if mask & (1 << bit) else initial[key]
			if model.state().controls[key] != setting:
				model.set_control(key, setting)
		if trial(model, "handoff").outcome == "handoff_accepted":
			break
		if model.state().auxiliary.protection == "latched":
			model.reset_protection()
	confirm(model)
	return model

func metrics(model: Model, family: String) -> Dictionary:
	var counts := {"actions": 0, "tests": 0, "reversals": 0, "wrong_mode_attempts": 0, "unnecessary_changes": 0}
	var changed := {}
	var needed: Array = {"A": ["compatibility"], "B": ["support"], "C": ["mode", "support"]}[family]
	for event in model.events():
		var data: Dictionary = event.data
		match event.event_type:
			"source_inspected", "auxiliary_started", "primary_isolation_attempted", "protection_reset":
				counts.actions += 1
			"compatibility_changed", "support_changed", "transfer_control_changed":
				counts.actions += 1
				if data.before != data.after:
					if changed.has(data.control):
						counts.reversals += 1
					changed[data.control] = true
					if data.control not in needed:
						counts.unnecessary_changes += 1
			"reference_test_started", "pilot_test_started", "handoff_started", "full_service_test_started":
				counts.actions += 1
				counts.tests += 1
				if event.event_type in ["pilot_test_started", "handoff_started"] and data.mode != (
						"isolated" if family == "C" else "live"):
					counts.wrong_mode_attempts += 1
	return counts

func verify_trace(model: Model) -> void:
	var pending := {}
	var last := ""
	var index := 0
	var reconstructed := {"circulation": "primary", "diagnostics": "primary"}
	var starts := []
	var results := []
	for pair in Model.TEST_EVENTS.values():
		starts.append(pair[0])
		results.append(pair[1])
	for event in model.events():
		index += 1
		check(event.event_index == index, "trace ordered and contiguous")
		var kind: String = event.event_type
		var data: Dictionary = event.data
		if kind in starts:
			check(pending.is_empty() and data.previous_test_uuid == last and data.outcome == "pending", "trace launch chain")
			pending = data
		elif kind in results:
			for key in ["test_uuid", "previous_test_uuid", "family", "revision", "mode", "requested_loads",
				"primary", "auxiliary", "support", "continuity", "loads"]:
				check(pending.get(key) == data[key], "raw frozen field " + key)
			check(owners(data.final_loads) == [reconstructed.circulation, reconstructed.diagnostics], "result matches source events")
			last = data.test_uuid
			pending = {}
		elif kind == "critical_load_source_changed":
			check(data.before.source == reconstructed[data.load] and data.after.supplied and data.after.operational,
				"per-load transition stays supplied and operational")
			reconstructed[data.load] = data.after.source
		elif kind in ["rollback_started", "rollback_completed"]:
			check(data.loads.circulation.supplied and data.loads.diagnostics.supplied, "rollback preserves both loads")
		elif kind == "mission_completed":
			check(data.test_uuid == last, "completion tied to fresh receipt")
	check(pending.is_empty() and last == model.receipt().test_uuid, "trace reconstructs latest attempt")

func progression() -> void:
	var program := Program.new()
	program.catalog = JSON.parse_string(FileAccess.get_file_as_string("res://config/module_bay_program.json"))
	program.completed.assign(["MB01", "MB02", "MB03", "MB04", "MB05"])
	check(program.available("MB06"), "MB05 completion opens MB06")
	program.free()
