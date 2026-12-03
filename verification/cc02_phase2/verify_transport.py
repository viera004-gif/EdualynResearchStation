"""Exercise CC02 against the existing production API router with a synthetic roster."""

import json
from pathlib import Path
import runpy
import socket
import subprocess
import sys
from tempfile import TemporaryDirectory

ROOT = Path(__file__).resolve().parents[2]
OUTPUT = ROOT / ".cache" / "cc02_phase2"
FIXTURE = ROOT / "verification" / "mb04_phase3" / "verify_transport.py"


def match_session(connect, database, filename, completed, destination, replay):
    trace = json.loads((OUTPUT / filename).read_text(encoding="utf-8"))
    assert trace["completed"] and not trace["pending"] and not trace["quarantined"]
    with connect(database) as connection:
        session = connection.execute(
            "SELECT * FROM research_station_sessions WHERE session_uuid=?",
            (trace["session_uuid"],),
        ).fetchone()
        assert session["status"] == "completed" and session["game_version"] == "cc02_v0_2"
        assert session["session_purpose"] == "intervention"
        rows = connection.execute(
            "SELECT * FROM research_station_events WHERE session_id=? ORDER BY event_index",
            (session["id"],),
        ).fetchall()
    assert len(rows) == len(trace["events"]) == trace["acknowledged"]
    for row, event in zip(rows, trace["events"]):
        assert row["mission_id"] == "CONTROL_CORE_CC02_RECEIVER_REASSIGNMENT"
        for field in ("event_uuid", "event_type", "event_index", "mission_id"):
            assert row[field] == event[field]
        assert json.loads(row["metadata_json"]) == event["metadata"]
        assert event["metadata"]["criterion"] == "service_class"
    last = trace["events"][-1]
    assert last["event_type"] == "chapter_exited"
    assert last["metadata"].get("destination_slot") == destination
    assert last["metadata"]["completed"] == completed
    assert last["metadata"]["replay"] == replay
    print(f"{filename}: {len(rows)} events matched and session closed.", flush=True)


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
                for cursor, case, checks in (
                    (0, "supported", [
                        ("chapter", True, "CC02", False),
                        ("replay", False, "MB01", True),
                    ]),
                    (1, "close", [("chapter", False, None, False)]),
                    (2, "world", [("chapter", True, "MB01", False)]),
                ):
                    prefix = f"en_{cursor}_{case}_online"
                    with (OUTPUT / f"{prefix}.log").open("w", encoding="utf-8") as log:
                        subprocess.run([
                            engine, "--path", str(ROOT), "--log-file", str(OUTPUT / f"{prefix}_engine.log"),
                            "--script", "res://verification/cc02_phase2/production_probe.gd", "--",
                            "--locale=en", f"--cursor={cursor}", f"--case={case}", "--online",
                            f"--api-base=http://127.0.0.1:{port}{fixture['API_PREFIX']}",
                        ], cwd=ROOT, check=True, timeout=100, stdout=log, stderr=log)
                    for name, completed, destination, replay in checks:
                        match_session(fixture["connect"], database, f"{prefix}_{name}_transport.json",
                                      completed, destination, replay)
            finally:
                server.terminate()
                server.wait(timeout=10)


if __name__ == "__main__":
    verify(sys.argv[1])
