extends SceneTree

const Dispatch := preload("res://scripts/control_core/dispatch_model.gd")
const Program := preload("res://scripts/program/module_bay_program.gd")
var failures := 0

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var transition := {}
	var perfect: Array = []
	for layout in Dispatch.LAYOUTS:
		var first := play(layout, "evidence")
		check(first.completed and first.returns == 0 and first.attempts == 8, "eight carrier deliveries " + layout)
		check(first.manifest_balance == [[2, 2, 2, 2], [2, 2, 2, 2]], "per-manifest left/right/agreement/conflict balance " + layout)
		perfect.append(first.lanes)
		for pair in first.pairs:
			transition[pair] = true
		for strategy in ["alternate", "repeat_success"]:
			var blind := play(layout, strategy)
			check(blind.completed and blind.attempts > first.attempts and blind.actions > first.actions
				and blind.rehandling > first.rehandling, "evidence lead over " + strategy + " in " + layout)
			print(layout, " ", strategy, " ", JSON.stringify(blind))
		print(layout, " evidence ", JSON.stringify(first))
	check(transition.has_all(["switch:switch", "switch:repeat", "repeat:switch", "repeat:repeat"]), "all policy/lane transition cells")
	var universal_counts := []
	for length in range(8, 13):
		var universal := 0
		for mask in range(1 << length):
			var lanes: Array = []
			for i in range(length):
				lanes.append("left" if (mask & (1 << i)) == 0 else "right")
			if perfect.all(func(required): return clears(lanes, required)):
				universal += 1
		universal_counts.append(universal)
	check(universal_counts.slice(0, 4) == [0, 0, 0, 0] and universal_counts[4] > 0,
		"fixed commands clearing all layouts at lengths 8–12: " + str(universal_counts))
	var program := Program.new()
	program.catalog = JSON.parse_string(FileAccess.get_file_as_string("res://config/module_bay_program.json"))
	program.completed.assign(["MB01", "MB02", "MB03", "MB04", "MB05", "MB06"])
	check(program.module_bay_completed() and not program.available("CC01") and program.entry("CC01").is_empty(),
		"Control Core stays outside the Module Bay catalog")
	program.free()
	check_repeat_and_snapshot()
	quit(1 if failures else 0)

func clears(commands: Array, required: Array) -> bool:
	# A return leaves the same carrier at the head of its queue. An accepted
	# command advances exactly one carrier, including across the handover.
	var next := 0
	for lane in commands:
		if lane == required[next]:
			next += 1
			if next == required.size():
				return true
	return false

func play(layout: String, strategy: String) -> Dictionary:
	var model := Dispatch.new(layout, "probe")
	var attempts := 0
	var returns := 0
	var actions := 0
	var rehandling := 0
	var before_lane := ""
	var before_revision := 0
	var pairs := []
	var lanes := []
	var balance := [[0, 0, 0, 0], [0, 0, 0, 0]]
	var next_lane := "left"
	while model.phase != "complete" and attempts < 20:
		if model.phase == "handover":
			check(model.release().is_empty(), "release held during handover")
			model.handover()
		var item := model.carrier()
		var origin_lane := "left" if item.origin == "north" else "right"
		var class_lane := "left" if item.service_class == "distribution" else "right"
		var lane := (origin_lane if model.authority == "origin" else class_lane) if strategy == "evidence" else next_lane
		model.choose(lane)
		model.release()
		attempts += 1
		actions += 2
		var receipt := model.arrive()
		if receipt.outcome == "returned":
			returns += 1
			rehandling += 1
			next_lane = "right" if lane == "left" else "left"
			model.finish_return()
			continue
		next_lane = ("right" if lane == "left" else "left") if strategy == "alternate" else lane
		if before_revision:
			pairs.append(("repeat" if receipt.revision == before_revision else "switch")
				+ ":" + ("repeat" if lane == before_lane else "switch"))
		lanes.append(lane)
		balance[receipt.manifest - 1][0 if lane == "left" else 1] += 1
		balance[receipt.manifest - 1][2 if origin_lane == class_lane else 3] += 1
		before_lane = lane
		before_revision = receipt.revision
	return {"completed": model.phase == "complete" and model.active.is_empty() and model.carrier().is_empty(),
		"attempts": attempts, "returns": returns, "actions": actions, "rehandling": rehandling,
		"lanes": lanes, "pairs": pairs, "manifest_balance": balance}

func check_repeat_and_snapshot() -> void:
	var model := Dispatch.new("deck_a", "frozen")
	for lane in ["left", "right", "right", "left"]:
		model.choose(lane)
		model.release()
		check(model.arrive().outcome == "accepted", "origin routing works")
	var prior: Dictionary = model.receipts.front().duplicate(true)
	model.handover()
	check(model.carrier().origin == prior.carrier.origin and model.carrier().service_class == prior.carrier.service_class,
		"first post-switch carrier repeats the pre-switch conflict pairing")
	for i in range(3):
		model.choose("left")
		var frozen := model.release()
		model.choose("right")
		frozen.mapping.left = "monitoring"
		var receipt := model.arrive()
		check(receipt.lane == "left" and receipt.outcome == "returned" and receipt.evaluated_attribute == "service_class"
			and receipt.receiver_condition == "distribution" and receipt.evaluated_value == "monitoring",
			"frozen old-lane release remains an informative return")
		check(model.release().is_empty() and model.carrier().id == receipt.carrier.id, "cannot double-release or skip the return")
		model.finish_return()
	model.release()
	var accepted := model.arrive()
	check(accepted.lane == "right" and accepted.outcome == "accepted" and accepted.revision == 2, "current lane succeeds on next release")
	check(model.receipts.front() == prior and prior.revision == 1 and prior.evaluated_attribute == "origin", "old receipt remains immutable")
	for i in range(1, model.receipts.size()):
		check(model.receipts[i].previous_attempt_id == model.receipts[i - 1].attempt_id, "attempt chain is reconstructible")

func check(condition: bool, detail: String) -> void:
	print("PASS " if condition else "FAIL ", detail)
	failures += int(not condition)
