extends RefCounted
## Receiver reassignment is a manifest boundary. A release resolves from its
## private launch snapshot even if the selector is moved while it travels.

signal raw_event(entry: Dictionary)

const CRITERION := "service_class"
const MAPPING_A := {"left": "distribution", "right": "monitoring"}
const MAPPING_B := {"left": "monitoring", "right": "distribution"}
const CLASS := {"D": "distribution", "M": "monitoring"}
const LAYOUTS := {
	"relay_a": ["MMDDDM", "MMDDMD"],
	"relay_b": ["DMMMDD", "DMMMDD"],
	"relay_c": ["DDMMDM", "DDMMMD"],
	"relay_d": ["MMMDDD", "MDDMDM"],
}

var run_id: String
var layout_id: String
var phase := "dispatch"
var revision := 1
var selected_lane := "left"
var receipts: Array[Dictionary] = []
var events: Array[Dictionary] = []
var _manifest := 0
var _index := 0
var _launch := {}
var _delivered := {"left": 0, "right": 0}

func _init(layout: String, identifier: String) -> void:
	assert(LAYOUTS.has(layout))
	layout_id = layout
	run_id = identifier
	record("run_started", state())

func mapping() -> Dictionary:
	return (MAPPING_A if revision == 1 else MAPPING_B).duplicate()

func carrier() -> Dictionary:
	var manifest: String = LAYOUTS[layout_id][_manifest]
	if _index >= manifest.length():
		return {}
	return {"id": "%s-%02d" % ["A" if _manifest == 0 else "B", _index + 1],
		"service_class": CLASS[manifest[_index]]}

func state() -> Dictionary:
	return {"criterion": CRITERION, "phase": phase, "carrier": carrier(), "manifest": _manifest + 1,
		"remaining": LAYOUTS[layout_id][_manifest].length() - _index,
		"mapping": mapping(), "previous_mapping": MAPPING_A.duplicate() if revision == 2 else {},
		"selected_lane": selected_lane, "deliveries": _delivered.duplicate(),
		"receivers_online": {"left": true, "right": true},
		"active_attempt_id": _launch.get("attempt_id", ""), "return_loop": phase == "returning",
		"completed": phase == "complete"}

func choose(lane: String) -> void:
	assert(MAPPING_A.has(lane))
	if phase == "complete":
		return
	var previous := selected_lane
	selected_lane = lane
	record("diverter_chosen", {"lane": lane, "previous_lane": previous})

func release() -> Dictionary:
	if phase != "dispatch":
		record("release_held", {"phase": phase})
		return {}
	_launch = {"attempt_id": "%s:%d" % [run_id, receipts.size() + 1],
		"previous_attempt_id": "" if receipts.is_empty() else receipts.back().attempt_id,
		"carrier": carrier(), "criterion": CRITERION, "revision": revision,
		"lane": selected_lane, "receiver_assignment": mapping()[selected_lane],
		"mapping": mapping(), "manifest": _manifest + 1}
	phase = "in_flight"
	record("carrier_released", _launch)
	return _launch.duplicate(true)

static func evaluate(launch: Dictionary) -> Dictionary:
	var value: String = launch.carrier[launch.criterion]
	return launch.duplicate(true).merged({"evaluated_attribute": launch.criterion,
		"evaluated_value": value,
		"outcome": "accepted" if value == launch.receiver_assignment else "returned"})

func arrive() -> Dictionary:
	if phase != "in_flight":
		return {}
	var receipt := evaluate(_launch)
	receipts.append(receipt.duplicate(true))
	record("receiver_result", receipt)
	if receipt.outcome == "returned":
		phase = "returning"
		record("return_started", state())
		return receipt
	_launch = {}
	_delivered[receipt.lane] += 1
	_index += 1
	phase = "dispatch"
	if carrier().is_empty():
		if revision == 1:
			phase = "reassignment"
		elif _delivered.left > 0 and _delivered.right > 0:
			phase = "complete"
	record("queue_updated", state())
	if phase == "complete":
		record("receiver_flow_restored", state())
	return receipt

func finish_return() -> void:
	assert(phase == "returning")
	var attempt: String = _launch.attempt_id
	_launch = {}
	phase = "dispatch"
	record("return_completed", state().merged({"attempt_id": attempt}))
	record("queue_updated", state())

func reassign() -> bool:
	if phase != "reassignment":
		return false
	revision = 2
	_manifest = 1
	_index = 0
	_delivered = {"left": 0, "right": 0}
	phase = "dispatch"
	record("receiver_mapping_changed", state())
	record("queue_updated", state())
	return true

func record(kind: String, data: Dictionary) -> void:
	events.append({"event_index": events.size(), "event_type": kind, "run_id": run_id,
		"layout_id": layout_id, "criterion": CRITERION, "mapping_revision": revision,
		"data": data.duplicate(true)})
	raw_event.emit(events.back())
