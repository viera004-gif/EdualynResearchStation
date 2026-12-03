"""Verify CC01 with the existing station API and a temporary synthetic roster."""

import json
from pathlib import Path
import runpy
import socket
import subprocess
import sys
from tempfile import TemporaryDirectory

ROOT = Path(__file__).resolve().parents[2]
OUTPUT = ROOT / ".cache" / "cc01_phase2"
FIXTURE = ROOT / "verification" / "mb04_phase3" / "verify_transport.py"


def check_session(connect, database, filename, completed, destination):
    trace = json.loads((OUTPUT / filename).read_text(encoding="utf-8"))
    with connect(database) as connection:
        session = connection.execute(
            "SELECT * FROM research_station_sessions WHERE session_uuid=?",
            (trace["session_uuid"],),
        ).fetchone()
        assert session["status"] == "completed"
        assert session["session_purpose"] == "intervention"
        assert session["game_version"] == "cc01_v0_2"
        stored = connection.execute(
            "SELECT * FROM research_station_events WHERE session_id=? ORDER BY event_index",
            (session["id"],),
        ).fetchall()
    assert trace["completed"] and not trace["pending"] and not trace["quarantined"]
    assert len(stored) == len(trace["events"]) == trace["acknowledged"]
    for row, event in zip(stored, trace["events"]):
        for field in ("event_uuid", "event_type", "event_index", "mission_id"):
            assert row[field] == event[field]
        assert json.loads(row["metadata_json"]) == event["metadata"]
    last = trace["events"][-1]
    assert last["event_type"] == "chapter_exited"
    assert last["metadata"]["completed"] == completed
    assert last["metadata"].get("destination_slot") == destination
    assert all(event["mission_id"] == "CONTROL_CORE_CC01_DISPATCH_PROTOCOL_SHIFT"
               for event in trace["events"])
    print(f"{filename}: {len(stored)} events matched and session closed.", flush=True)


def verify(engine):
    fixture = runpy.run_path(str(FIXTURE))
    OUTPUT.mkdir(parents=True, exist_ok=True)
    with socket.socket() as reservation:
        reservation.bind(("127.0.0.1", 0))
        port = reservation.getsockname()[1]
    with TemporaryDirectory(dir=OUTPUT, prefix="router_") as directory:
        database = Path(directory) / "test.sqlite"
        with (OUTPUT / "api.log").open("w", encoding="utf-8") as log:
            server = subprocess.Popen(
                [sys.executable, "-B", str(FIXTURE), "serve", str(database), str(port)],
                stdout=log, stderr=log,
                creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0),
            )
            try:
                fixture["wait_for_server"](server, port)
                for cursor, scenario, flags, checks in (
                    (0, "replay", ["--supported"], [
                        ("en_0_supported_online_completed_trace.json", True, "CC01"),
                        ("en_0_supported_online_replay_trace.json", False, "MB01"),
                    ]),
                    (1, "close", ["--close"], [
                        ("en_1_world_online_completed_trace.json", False, None),
                    ]),
                    (2, "return", ["--completed-return"], [
                        ("en_2_world_online_completed_trace.json", True, "MB01"),
                    ]),
                ):
                    with (OUTPUT / f"api_{scenario}_probe.log").open("w", encoding="utf-8") as report:
                        subprocess.run([
                            engine, "--path", str(ROOT), "--log-file", str(OUTPUT / f"api_{scenario}_engine.log"),
                            "--script", "res://verification/cc01_phase2/production_probe.gd", "--",
                            "--locale=en", f"--cursor={cursor}", "--online",
                            f"--api-base=http://127.0.0.1:{port}{fixture['API_PREFIX']}", *flags,
                        ], cwd=ROOT, check=True, timeout=100, stdout=report, stderr=report)
                    for filename, completed, destination in checks:
                        check_session(fixture["connect"], database, filename, completed, destination)
            finally:
                server.terminate()
                server.wait(timeout=10)


if __name__ == "__main__":
    verify(sys.argv[1])
