extends RefCounted
## The renderer and telemetry consume evidence computed from the launch snapshot.

const CHANNEL := "BACKBONE"
const SECONDARY := "TWIN RAIL"
const FAMILIES := ["A", "B", "C"]
const WITNESSES := ["A", "B_IN", "B_OUT", "C"]
const NODE_WITNESSES := {"A": "A", "B": "B_OUT", "C": "C"}
const SECONDARY_WITNESSES := ["RAIL_SOURCE", "RAIL_C"]
const INTERRUPTION := "B_OUT_TO_C"

var family_id: String
var mode := "NORMAL"
var tap := "HOLD"
var downstream_connection_state: String
var cross_feed_state: String
var revision := 0
var next_pulse := 1

func _init(family := "A") -> void:
	assert(family in FAMILIES)
	family_id = family
	tap = "HOLD" if family == "A" else "LIVE"
	downstream_connection_state = "OPEN" if family == "B" else "SEATED"
	cross_feed_state = "BRIDGED" if family == "C" else "SEPARATED"

func set_mode(value: String) -> void:
	assert(value in ["NORMAL", "ISOLATED"] or (family_id == "C" and value == "RAIL_ONLY"))
	if mode != value:
		mode = value
		revision += 1

func set_tap(value: String) -> void:
	assert(value in ["HOLD", "LIVE"])
	if tap != value:
		tap = value
		revision += 1

func toggle_downstream() -> void:
	if family_id == "A":
		return
	downstream_connection_state = "SEATED" if downstream_connection_state == "OPEN" else "OPEN"
	revision += 1

func toggle_separation() -> void:
	if family_id != "C":
		return
	cross_feed_state = "SEPARATED" if cross_feed_state == "BRIDGED" else "BRIDGED"
	revision += 1

func setup() -> Dictionary:
	var snapshot := {"family_id": family_id, "mode": mode, "tap": tap, "channel": CHANNEL, "revision": revision}
	if family_id != "A":
		snapshot["downstream_connection_state"] = downstream_connection_state
	if family_id == "C":
		var dual := mode == "NORMAL"
		snapshot.merge({"cross_feed_state": cross_feed_state, "dual_channel_normal_service": dual,
			"selected_route": "BOTH" if dual else (SECONDARY if mode == "RAIL_ONLY" else CHANNEL),
			"isolation": {CHANNEL: mode == "RAIL_ONLY", SECONDARY: mode == "ISOLATED"}})
	return snapshot

func launch() -> Dictionary:
	var snapshot := setup()
	snapshot["pulse_id"] = next_pulse
	next_pulse += 1
	return snapshot

func resolve(snapshot: Dictionary) -> Dictionary:
	var pulse_id: int = snapshot.pulse_id
	var channel: String = snapshot.channel
	var arrivals: Array[Dictionary] = []
	var backbone_active: bool = snapshot.mode != "RAIL_ONLY"
	var interrupted: bool = backbone_active and snapshot.get("downstream_connection_state") == "OPEN"
	if backbone_active:
		for witness in WITNESSES:
			if witness != "C" or not interrupted:
				arrivals.append(arrival(witness, pulse_id, channel))
	var result := {"launch": snapshot.duplicate(true), "arrivals": arrivals, "reports": {}}
	for node in NODE_WITNESSES:
		var held_sample: bool = node == "B" and snapshot.tap == "HOLD"
		result.reports[node] = sample(pulse_id, channel, has_arrival(result, NODE_WITNESSES[node]), held_sample)
	if snapshot.family_id != "A":
		result["physical_interruption_location"] = INTERRUPTION if interrupted else ""
		result["downstream_receipt"] = {"witness": "C", "pulse_id": pulse_id, "channel": channel,
			"state": "NOT_TESTED" if not backbone_active else ("MISSING" if interrupted else "ARRIVED")}
	if snapshot.family_id == "C":
		var rail_active: bool = not snapshot.isolation[SECONDARY]
		var crossed: bool = snapshot.dual_channel_normal_service and snapshot.cross_feed_state == "BRIDGED" and not interrupted
		if rail_active:
			for witness in SECONDARY_WITNESSES:
				arrivals.append(arrival(witness, pulse_id, SECONDARY))
		if crossed:
			arrivals.append(arrival("C_CROSS", pulse_id, SECONDARY, "UNEXPECTED"))
		result["rail_reports"] = {"source": sample(pulse_id, SECONDARY, has_arrival(result, "RAIL_SOURCE", SECONDARY)),
			"receiver": sample(pulse_id, SECONDARY, has_arrival(result, "RAIL_C", SECONDARY))}
		result["branch_receipts"] = {"expected_branch": {"witness": "RAIL_C", "channel_id": SECONDARY,
			"pulse_id": pulse_id, "arrived": rail_active},
			"unexpected_branch": {"witness": "C_CROSS", "channel_id": SECONDARY,
			"pulse_id": pulse_id, "arrived": crossed}}
	result["conflict_nodes"] = conflicts(result)
	result["normal_service_confirmed"] = confirms_service(result)
	return result

func arrival(witness: String, pulse_id: int, channel: String, kind := "EXPECTED") -> Dictionary:
	return {"witness": witness, "pulse_id": pulse_id, "channel": channel, "kind": kind}

func sample(pulse_id: int, channel: String, detected: bool, stale := false) -> Dictionary:
	return {"pulse_id": 0 if stale else pulse_id, "channel": channel,
		"detected": detected and not stale, "sample_state": "STALE" if stale else "CURRENT"}

func conflicts(result: Dictionary) -> Array[String]:
	var differences: Array[String] = []
	for node in NODE_WITNESSES:
		var report: Dictionary = result.reports[node]
		if not matches_sample(result, report, NODE_WITNESSES[node], result.launch.channel):
			differences.append(node)
	if result.launch.family_id == "C":
		if not matches_sample(result, result.rail_reports.source, "RAIL_SOURCE", SECONDARY):
			if "A" not in differences:
				differences.append("A")
		if not matches_sample(result, result.rail_reports.receiver, "RAIL_C", SECONDARY) or witnessed(result, "C_CROSS"):
			if "C" not in differences:
				differences.append("C")
	return differences

func matches_sample(result: Dictionary, report: Dictionary, witness: String, channel: String) -> bool:
	return (report.pulse_id == result.launch.pulse_id and report.channel == channel
		and report.sample_state == "CURRENT" and report.detected == has_arrival(result, witness, channel))

func has_arrival(result: Dictionary, witness: String, channel := CHANNEL) -> bool:
	for entry in result.arrivals:
		if entry.kind == "EXPECTED" and entry.witness == witness and entry.pulse_id == result.launch.pulse_id and entry.channel == channel:
			return true
	return false

func witnessed(result: Dictionary, witness: String) -> bool:
	for entry in result.arrivals:
		if entry.witness == witness and entry.pulse_id == result.launch.pulse_id:
			return true
	return false

func confirms_service(result: Dictionary) -> bool:
	var snapshot: Dictionary = result.launch
	if snapshot.mode != "NORMAL" or snapshot.tap != "LIVE" or not conflicts(result).is_empty():
		return false
	if snapshot.family_id != "A" and snapshot.downstream_connection_state != "SEATED":
		return false
	for witness in WITNESSES:
		if not has_arrival(result, witness, snapshot.channel):
			return false
	if snapshot.family_id == "C":
		if not snapshot.dual_channel_normal_service or snapshot.isolation.values().has(true) or snapshot.cross_feed_state != "SEPARATED":
			return false
		for witness in SECONDARY_WITNESSES:
			if not has_arrival(result, witness, SECONDARY):
				return false
	for entry in result.arrivals:
		var primary: bool = entry.witness in WITNESSES and entry.channel == snapshot.channel
		var secondary: bool = snapshot.family_id == "C" and entry.witness in SECONDARY_WITNESSES and entry.channel == SECONDARY
		if entry.kind != "EXPECTED" or entry.pulse_id != snapshot.pulse_id or not (primary or secondary):
			return false
	return true

func is_previous(result: Dictionary) -> bool:
	return result.launch.revision != revision

func confirms_current_service(result: Dictionary) -> bool:
	return not is_previous(result) and confirms_service(result)
