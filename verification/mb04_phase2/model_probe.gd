extends SceneTree

const Network := preload("res://scripts/intervention/mb04/signal_network.gd")
var failed := false

func _initialize() -> void:
	verify_interruption()
	verify_cross_feed()
	verify_repair_matrix()
	verify_blind_sequence()
	quit(1 if failed else 0)

func verify_interruption() -> void:
	var model := Network.new("B")
	var original := test(model)
	check(original.launch.family_id == "B" and original.launch.downstream_connection_state == "OPEN", "B deterministic start")
	check(model.has_arrival(original, "A") and model.has_arrival(original, "B_IN") and
		model.has_arrival(original, "B_OUT") and not model.has_arrival(original, "C"), "B transfer stops between outgoing and C")
	check(original.reports.B.detected and original.reports.B.pulse_id == original.launch.pulse_id and
		original.conflict_nodes.is_empty() and original.downstream_receipt.state == "MISSING" and
		original.physical_interruption_location == Network.INTERRUPTION, "B reporting is initially coherent with the witnesses")
	model.set_tap("HOLD")
	var alternate := test(model)
	check(alternate.reports.B.sample_state == "STALE" and model.has_arrival(alternate, "B_OUT") and
		not model.has_arrival(alternate, "C"), "changing the B tap adds a stale report while the stop persists")
	model.set_tap("LIVE")
	model.set_mode("ISOLATED")
	var isolated := test(model)
	check(isolated.reports.B.detected and not model.has_arrival(isolated, "C"),
		"B still transfers into the same interruption with auxiliary isolated")
	var in_flight := model.launch()
	model.toggle_downstream()
	var old := model.resolve(in_flight)
	check(model.is_previous(old) and not model.has_arrival(old, "C") and old.downstream_receipt.pulse_id == in_flight.pulse_id,
		"reseating mid-flight cannot rewrite the stop receipt")
	var diagnostic := test(model)
	check(model.has_arrival(diagnostic, "C") and not model.confirms_current_service(diagnostic), "B repaired isolated test reaches C")
	model.set_mode("NORMAL")
	check(not model.confirms_current_service(diagnostic) and model.confirms_current_service(test(model)), "B requires fresh normal test")
	model.toggle_downstream()
	check(not model.has_arrival(test(model), "C"), "opening B contact reverses recovery")
	verify_repeat(model, "B")

func verify_cross_feed() -> void:
	var model := Network.new("C")
	var dual := test(model)
	check(dual.launch.family_id == "C" and dual.launch.dual_channel_normal_service and
		dual.launch.cross_feed_state == "BRIDGED", "C deterministic dual-channel start")
	check(model.has_arrival(dual, "C") and model.has_arrival(dual, "RAIL_C", Network.SECONDARY) and
		dual.branch_receipts.unexpected_branch.arrived and model.witnessed(dual, "C_CROSS") and
		dual.conflict_nodes == ["C"] and not dual.normal_service_confirmed, "dual service energizes both expected ports and unexpected cross port")
	model.set_tap("HOLD")
	var held := test(model)
	check(held.reports.B.sample_state == "STALE" and held.branch_receipts.unexpected_branch.arrived,
		"measurement changes leave the physical cross-port arrival intact")
	model.set_tap("LIVE")
	model.toggle_downstream()
	var open := test(model)
	check(open.downstream_receipt.state == "MISSING" and open.branch_receipts.expected_branch.arrived and
		not open.branch_receipts.unexpected_branch.arrived and not open.normal_service_confirmed,
		"opening the downstream leg quiets the cross port while delivery and service fail")
	model.toggle_downstream()
	model.set_mode("ISOLATED")
	var backbone := test(model)
	check(model.has_arrival(backbone, "C") and not model.witnessed(backbone, "RAIL_C") and
		not model.witnessed(backbone, "C_CROSS") and backbone.conflict_nodes.is_empty() and
		not backbone.normal_service_confirmed, "backbone alone reaches its C port coherently")
	model.set_mode("RAIL_ONLY")
	var rail := test(model)
	check(model.has_arrival(rail, "RAIL_C", Network.SECONDARY) and rail.rail_reports.receiver.detected and
		not model.witnessed(rail, "C") and not model.witnessed(rail, "C_CROSS") and
		rail.conflict_nodes.is_empty() and not rail.normal_service_confirmed, "twin rail alone reaches its C port coherently")
	model.set_mode("NORMAL")
	verify_repeat(model, "C")
	var in_flight := model.launch()
	model.toggle_separation()
	var old := model.resolve(in_flight)
	check(model.is_previous(old) and old.branch_receipts.unexpected_branch.arrived and
		old.branch_receipts.unexpected_branch.pulse_id == in_flight.pulse_id and
		old.branch_receipts.unexpected_branch.channel_id == Network.SECONDARY, "C mid-flight change preserves prior cross-port evidence")
	model.set_mode("RAIL_ONLY")
	check(not model.confirms_current_service(test(model)), "separation and an isolated pass cannot complete C")
	model.set_mode("NORMAL")
	check(not model.confirms_current_service(old), "C requires current configuration receipt")
	var fixed := test(model)
	check(model.confirms_current_service(fixed) and fixed.branch_receipts.expected_branch.arrived and
		not fixed.branch_receipts.unexpected_branch.arrived and fixed.reports.C.pulse_id == fixed.launch.pulse_id and
		fixed.rail_reports.receiver.pulse_id == fixed.launch.pulse_id, "fresh corrected dual-channel test completes C")
	var missing := fixed.duplicate(true)
	missing.arrivals.pop_back()
	check(not model.confirms_service(missing), "C gate checks both channel arrivals")
	model.toggle_separation()
	check(not model.confirms_current_service(fixed) and test(model).branch_receipts.unexpected_branch.arrived,
		"rebridging reverses recovery and restores interference")
	model.toggle_separation()
	check(not model.confirms_current_service(fixed) and model.confirms_current_service(test(model)),
		"return to identical settings still requires a fresh confirming pulse")

func verify_repeat(model: RefCounted, family: String) -> void:
	var first := test(model)
	var repeat := test(model)
	check(repeat.launch.pulse_id == first.launch.pulse_id + 1 and
		normalize_pulse(first, first.launch.pulse_id) == normalize_pulse(repeat, repeat.launch.pulse_id),
		family + " repeat has the same evidence with a new pulse identity")

func normalize_pulse(value: Variant, pulse_id: int) -> Variant:
	if value is Dictionary:
		var normalized := {}
		for key in value:
			normalized[key] = -1 if key == "pulse_id" and value[key] == pulse_id else normalize_pulse(value[key], pulse_id)
		return normalized
	if value is Array:
		return value.map(func(item): return normalize_pulse(item, pulse_id))
	return value

func verify_repair_matrix() -> void:
	for family in Network.FAMILIES:
		for correction in Network.FAMILIES:
			var model := Network.new(family)
			apply(model, correction)
			check(model.confirms_current_service(test(model)) == (family == correction),
				"repair %s on family %s grants service only on the diagonal" % [correction, family])

func verify_blind_sequence() -> void:
	for family in Network.FAMILIES:
		var led := ["TEST", family, "TEST"]
		var blind := ["TEST", "ISOLATED", "A", "TEST", "NORMAL", "TEST"]
		if family == "B":
			blind.insert(3, "B")
			blind.append_array(["A", "TEST"])
		if family == "C":
			led = ["TEST", "ISOLATED", "TEST", "RAIL_ONLY", "TEST", "NORMAL", "C", "TEST"]
			blind.insert(3, "B")
			blind.insert(4, "C")
			blind.insert(6, "RAIL_ONLY")
			blind.append_array(["B", "TEST", "A", "TEST"])
		var led_pulses := pulses_to_service(family, led)
		var blind_pulses := pulses_to_service(family, blind)
		check(led_pulses > 0 and blind_pulses > led_pulses and blind.size() > led.size(),
			"%s evidence-led %d actions/%d pulses vs blind %d actions/%d pulses" %
			[family, led.size(), led_pulses, blind.size(), blind_pulses])

func pulses_to_service(family: String, actions: Array) -> int:
	var model := Network.new(family)
	for action in actions:
		match action:
			"TEST":
				var outcome := test(model)
				if model.confirms_current_service(outcome):
					return outcome.launch.pulse_id
			"NORMAL", "ISOLATED", "RAIL_ONLY": model.set_mode(action)
			_: apply(model, action)
	return 0

func apply(model: RefCounted, correction: String) -> void:
	match correction:
		"A": model.set_tap("LIVE" if model.tap == "HOLD" else "HOLD")
		"B": model.toggle_downstream()
		"C": model.toggle_separation()

func test(model: RefCounted) -> Dictionary:
	return model.resolve(model.launch())

func check(value: bool, detail: String) -> void:
	print("MB04 PHASE 2 MODEL ", detail, " = ", value)
	failed = failed or not value
