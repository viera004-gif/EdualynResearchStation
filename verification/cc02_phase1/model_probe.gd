extends SceneTree

const Model := preload("res://scripts/control_core/reassignment_model.gd")
const CC01 := preload("res://scripts/control_core/dispatch_model.gd")
const Program := preload("res://scripts/program/module_bay_program.gd")
const OUT := "res://.cache/cc02_phase1"
const STRATEGIES := ["evidence", "repeat_success", "repeat_then_opposite", "alternate", "old_then_opposite", "left_then_opposite"]
var failures := 0
var checks := 0

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var sequences: Array = []
	var results := {}
	var boundary_repeats := 0
	for layout in Model.LAYOUTS:
		var matrix := {}
		for strategy in STRATEGIES:
			var report := play(layout, strategy)
			matrix[strategy] = report
			if strategy != "repeat_success":
				check(report.completed, "%s %s completes" % [layout, strategy])
			if strategy != "evidence":
				check(report.releases > 12 and report.returns > 0, "%s evidence costs less than %s" % [layout, strategy])
		var evidence: Dictionary = matrix.evidence
		check(evidence.releases == 12 and evidence.returns == 0 and evidence.control_actions == 24,
			layout + " evidence clears two six-carrier manifests")
		check(evidence.balance == [{"left": 3, "right": 3}, {"left": 3, "right": 3}], layout + " balanced per manifest")
		check(evidence.lanes.substr(0, 6).contains("LL") or evidence.lanes.substr(0, 6).contains("RR"),
			layout + " stable Mapping A lane repeat")
		check(evidence.lanes.substr(6).contains("LL") or evidence.lanes.substr(6).contains("RR"),
			layout + " stable Mapping B lane repeat")
		check(not matrix.repeat_success.completed, layout + " strict reuse stalls without a recovery strategy")
		boundary_repeats += int(evidence.lanes[5] == evidence.lanes[6])
		sequences.append(evidence.lanes)
		results[layout] = matrix
		check_snapshot_and_return(layout)
	check(boundary_repeats == 2, "two reversal lane repeats and two reversal lane switches")
	var universal := universal_counts(sequences, 18)
	for length in range(12, 18):
		check(universal[length] == 0, "no universal fixed sequence of %d releases" % length)
	check(universal[18] > 0, "shortest universal sequence uses 18 releases")
	var reference := CC01.new("deck_a", "cc01-reference")
	while reference.phase == "dispatch":
		var item := reference.carrier()
		reference.choose(CC01.MAPPINGS.origin.find_key(item.origin))
		reference.release()
		reference.arrive()
	reference.handover()
	check(reference.previous_authority == "origin" and reference.authority == "service_class"
		and reference.state().mapping == CC01.MAPPINGS.service_class
		and CC01.MAPPINGS.service_class == Model.MAPPING_A and Model.MAPPING_B != CC01.MAPPINGS.service_class,
		"CC01 changes criterion and uses its fixed criterion-specific mapping. CC02 reverses the Service Class assignment")
	var program := Program.new()
	program.configure()
	program.completed.assign(["MB01", "MB02", "MB03", "MB04", "MB05", "MB06"])
	program.control_core_completed = false
	check(not program.available("CC02") and program.entry("CC02").is_empty()
		and program.control_core.chapter.slot == "CC01" and not program.cc02_available(),
		"MB06 alone does not unlock CC02")
	program.free()
	DirAccess.make_dir_recursive_absolute(OUT)
	var output := FileAccess.open(OUT + "/model_report.json", FileAccess.WRITE)
	output.store_string(JSON.stringify({"checks": checks, "failures": failures, "strategies": results,
		"fixed_sequence_counts_by_length": universal}, "\t"))
	output.close()
	print("SUMMARY ", checks, " checks, ", failures, " failures. Universal length 18 count: ", universal[18])
	quit(int(failures != 0))

func play(layout: String, strategy: String) -> Dictionary:
	var model := Model.new(layout, "strategy")
	var releases := 0
	var returns := 0
	var last_success := "left"
	var last_lane := "right"
	var retried := false
	var lanes := ""
	var balance := [{"left": 0, "right": 0}, {"left": 0, "right": 0}]
	while model.phase != "complete" and releases < 36:
		if model.phase == "reassignment":
			model.reassign()
		var item := model.carrier()
		var lane := "left"
		match strategy:
			"evidence": lane = model.mapping().find_key(item.service_class)
			"repeat_success": lane = last_success
			"repeat_then_opposite": lane = opposite(last_lane) if retried else last_success
			"alternate": lane = opposite(last_lane)
			"old_then_opposite":
				lane = opposite(last_lane) if retried else Model.MAPPING_A.find_key(item.service_class)
			"left_then_opposite":
				lane = opposite(last_lane) if retried else "left"
		model.choose(lane)
		model.release()
		releases += 1
		last_lane = lane
		var receipt := model.arrive()
		retried = receipt.outcome == "returned"
		if retried:
			returns += 1
			model.finish_return()
		else:
			last_success = lane
			lanes += "L" if lane == "left" else "R"
			balance[receipt.manifest - 1][lane] += 1
	return {"completed": model.phase == "complete", "releases": releases, "returns": returns,
		"unnecessary_handling": returns, "control_actions": releases * 2, "lanes": lanes, "balance": balance}

func check_snapshot_and_return(layout: String) -> void:
	var model := Model.new(layout, "snapshot")
	check(not model.reassign(), layout + " rejects premature reassignment")
	var last := {}
	for i in range(6):
		var item := model.carrier()
		var lane: String = Model.MAPPING_A.find_key(item.service_class)
		model.choose(lane)
		last = model.release()
		model.choose(opposite(lane))
		check(not model.reassign() and model.release().is_empty(), layout + " in-flight release is interlocked")
		var receipt := model.arrive()
		check(receipt.lane == lane and receipt.outcome == "accepted" and receipt.revision == 1, layout + " Mapping A frozen acceptance")
	var prior: Dictionary = model.receipts.back().duplicate(true)
	check(model.phase == "reassignment" and model.carrier().is_empty() and model.release().is_empty(),
		layout + " manifest boundary holds dispatch")
	check(model.reassign() and model.mapping() == Model.MAPPING_B and model.state().previous_mapping == Model.MAPPING_A,
		layout + " reverses assignments exactly once")
	check(Model.evaluate(last) == prior and not model.reassign(), layout + " Phase A launch evaluates identically after reversal")
	var carrier := model.carrier()
	var old_lane: String = Model.MAPPING_A.find_key(carrier.service_class)
	if layout in ["relay_a", "relay_b"]:
		check(carrier.service_class == prior.carrier.service_class, layout + " first post carrier repeats the last class")
	for i in range(3):
		model.choose(old_lane)
		var exposed := model.release()
		exposed.receiver_assignment = carrier.service_class
		exposed.carrier.service_class = "changed"
		exposed.mapping[old_lane] = "changed"
		model.choose(opposite(old_lane))
		var receipt := model.arrive()
		check(receipt.outcome == "returned" and receipt.receiver_assignment == Model.MAPPING_B[old_lane]
			and receipt.carrier == carrier and receipt.evaluated_attribute == Model.CRITERION and receipt.revision == 2,
			layout + " intact frozen assignment yields the same informative return")
		check(model.state().return_loop and model.release().is_empty(), layout + " launch held until return clears")
		model.finish_return()
		check(model.carrier() == carrier and model.selected_lane == opposite(old_lane), layout + " return restores carrier without selector correction")
	while model.phase == "dispatch":
		model.choose(model.mapping().find_key(model.carrier().service_class))
		model.release()
		model.arrive()
	var state := model.state()
	check(state.completed and state.remaining == 0 and state.carrier.is_empty() and state.active_attempt_id.is_empty()
		and not state.return_loop and state.deliveries == {"left": 3, "right": 3}, layout + " operational completion")
	check(model.receipts[5] == prior, layout + " retains previous receipt verbatim")
	check(model.events.all(func(event): return event.criterion == "service_class"), layout + " criterion never changes")
	for i in range(1, model.receipts.size()):
		check(model.receipts[i].previous_attempt_id == model.receipts[i - 1].attempt_id, layout + " receipt chain")

func opposite(lane: String) -> String:
	return "right" if lane == "left" else "left"

func universal_counts(sequences: Array, maximum: int) -> Array:
	# A command advances only layouts whose current carrier accepts that lane.
	# Merge identical progress states at each command depth, preserving counts.
	var states := {Vector4i.ZERO: 1}
	var counts := [0]
	for length in range(1, maximum + 1):
		var next := {}
		for progress: Vector4i in states:
			for lane in ["L", "R"]:
				var after := progress
				for i in range(sequences.size()):
					if progress[i] < sequences[i].length() and sequences[i][progress[i]] == lane:
						after[i] += 1
				next[after] = next.get(after, 0) + states[progress]
		states = next
		counts.append(states.get(Vector4i(12, 12, 12, 12), 0))
	return counts

func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)
