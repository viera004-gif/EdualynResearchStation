extends RefCounted
## Dispatch rules and event order are independent of rendering and elapsed time.
signal raw_event(entry: Dictionary)

const ATTRIBUTES := {
	"ND": ["north", "distribution"], "NM": ["north", "monitoring"],
	"SD": ["south", "distribution"], "SM": ["south", "monitoring"]
}
const LAYOUTS := {
	"deck_a": [["NM", "SD", "SM", "ND"], ["NM", "ND", "SD", "SM"]],
	"deck_b": [["NM", "ND", "SM", "SD"], ["NM", "SM", "ND", "SD"]],
	"deck_c": [["NM", "SD", "ND", "SM"], ["NM", "SM", "ND", "SD"]],
	"deck_d": [["NM", "SD", "SM", "ND"], ["NM", "ND", "SM", "SD"]]
}
const MAPPINGS := {
	"origin": {"left": "north", "right": "south"},
	"service_class": {"left": "distribution", "right": "monitoring"}
}

var layout_id: String
var run_id: String
var authority := "origin"
var previous_authority := ""
var revision := 1
var manifest := 0
var index := 0
var phase := "dispatch"
var diverter := "left"
var receiver_deliveries := {"left": 0, "right": 0}
var active := {}
var receipts: Array[Dictionary] = []
var events: Array[Dictionary] = []

func _init(layout: String, identifier: String) -> void:
	assert(LAYOUTS.has(layout))
	layout_id = layout
	run_id = identifier
	record("run_started", state())

func carrier() -> Dictionary:
	var queue: Array = LAYOUTS[layout_id][manifest]
	if index >= queue.size():
		return {}
	var tags: Array = ATTRIBUTES[queue[index]]
	return {"id": "%s-%02d" % ["A" if manifest == 0 else "B", index + 1],
		"origin": tags[0], "service_class": tags[1]}

func state() -> Dictionary:
	return {"authority": authority, "previous_authority": previous_authority, "revision": revision,
		"manifest": manifest + 1, "phase": phase, "diverter": diverter, "carrier": carrier(),
		"mapping": MAPPINGS[authority].duplicate(), "remaining": LAYOUTS[layout_id][manifest].size() - index,
		"receivers": {"left_online": true, "right_online": true, "deliveries": receiver_deliveries.duplicate()},
		"attempt_in_flight": active.get("attempt_id", ""), "return_loop": phase == "returning",
		"completed": phase == "complete"}

func choose(lane: String) -> void:
	assert(lane in ["left", "right"])
	if phase == "complete":
		return
	var before := diverter
	diverter = lane
	record("diverter_chosen", {"previous_lane": before, "lane": lane})

func release() -> Dictionary:
	if phase != "dispatch" or not active.is_empty():
		record("release_held", {"phase": phase})
		return {}
	var item := carrier()
	active = {"attempt_id": "%s:%d" % [run_id, receipts.size() + 1],
		"previous_attempt_id": receipts.back().attempt_id if not receipts.is_empty() else "",
		"carrier": item, "authority": authority, "previous_authority": previous_authority,
		"revision": revision, "lane": diverter, "mapping": MAPPINGS[authority].duplicate(),
		"manifest": manifest + 1}
	phase = "in_flight"
	record("carrier_released", active)
	return active.duplicate(true)

static func evaluate(snapshot: Dictionary) -> Dictionary:
	var value: String = snapshot.carrier[snapshot.authority]
	var condition: String = snapshot.mapping[snapshot.lane]
	return snapshot.merged({"evaluated_attribute": snapshot.authority,
		"evaluated_value": value, "receiver_condition": condition,
		"outcome": "accepted" if value == condition else "returned"})

func arrive() -> Dictionary:
	if phase != "in_flight":
		return {}
	var receipt := evaluate(active)
	receipts.append(receipt.duplicate(true))
	record("receiver_result", receipt)
	if receipt.outcome == "returned":
		phase = "returning"
		record("return_started", state())
		return receipt
	active = {}
	receiver_deliveries[receipt.lane] += 1
	index += 1
	phase = "dispatch"
	if carrier().is_empty():
		if manifest == 0:
			phase = "handover"
		elif authority == "service_class" and receiver_deliveries.left > 0 and receiver_deliveries.right > 0:
			phase = "complete"
	record("queue_updated", state())
	if phase == "complete":
		record("dispatch_service_restored", state())
	return receipt

func finish_return() -> void:
	assert(phase == "returning")
	var id: String = active.attempt_id
	active = {}
	phase = "dispatch"
	record("return_completed", state().merged({"attempt_id": id}))
	record("queue_updated", state())

func handover() -> void:
	assert(phase == "handover" and active.is_empty())
	previous_authority = authority
	authority = "service_class"
	revision += 1
	manifest = 1
	index = 0
	receiver_deliveries = {"left": 0, "right": 0}
	phase = "dispatch"
	record("authority_changed", state())
	record("queue_updated", state())

func record(kind: String, data: Dictionary) -> void:
	events.append({"event_index": events.size(), "event_type": kind, "run_id": run_id,
		"layout_id": layout_id, "policy_revision": revision, "data": data.duplicate(true)})
	raw_event.emit(events.back())
