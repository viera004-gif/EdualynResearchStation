"""Verify MB06 return, replay, and window close against the isolated station API."""

import json
from pathlib import Path
import runpy
import socket
import subprocess
import sys
from tempfile import TemporaryDirectory

ROOT = Path(__file__).resolve().parents[2]
OUTPUT = ROOT / ".cache" / "mb06_phase3"
FIXTURE = ROOT / "verification" / "mb04_phase3" / "verify_transport.py"


def check_session(connect, database, filename, last_event):
    trace = json.loads((OUTPUT / filename).read_text(encoding="utf-8"))
    with connect(database) as connection:
        session = connection.execute(
            "SELECT * FROM research_station_sessions WHERE session_uuid=?", (trace["session_uuid"],)
        ).fetchone()
        assert session["status"] == "completed" and session["session_purpose"] == "intervention"
        stored = connection.execute(
            "SELECT * FROM research_station_events WHERE session_id=? ORDER BY event_index", (session["id"],)
        ).fetchall()
    assert trace["completed"] and len(stored) == len(trace["events"]) == trace["acknowledged"]
    assert not trace["pending"] and not trace["quarantined"]
    assert stored[-1]["event_type"] == last_event
    for row, event in zip(stored, trace["events"]):
        for field in ("event_uuid", "event_type", "event_index", "mission_id"):
            assert row[field] == event[field]
        assert json.loads(row["metadata_json"]) == event["metadata"]
    print(f"{filename}: {len(stored)} events matched and session closed.", flush=True)


def verify(engine):
    fixture = runpy.run_path(str(FIXTURE))
    OUTPUT.mkdir(parents=True, exist_ok=True)
    with socket.socket() as reservation:
        reservation.bind(("127.0.0.1", 0))
        port = reservation.getsockname()[1]
    with TemporaryDirectory(dir=OUTPUT, prefix="router_") as folder:
        database = Path(folder) / "test.sqlite"
        with (OUTPUT / "api_server.log").open("w", encoding="utf-8") as log:
            server = subprocess.Popen(
                [sys.executable, "-B", str(FIXTURE), "serve", str(database), str(port)],
                stdout=log, stderr=log,
                creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0),
            )
            try:
                fixture["wait_for_server"](server, port)
                for scenario, flags, checks in [
                    ("return", ["--supported"], [
                        ("en_A_supported_trace.json", "mission_left"),
                        ("en_A_supported_replay_trace.json", "mission_left"),
                    ]),
                    ("unfinished_exit", ["--exit-unfinished"], [("en_A_unfinished_exit.json", "chapter_exit")]),
                    ("completed_exit", ["--exit-completed"], [("en_A_completed_exit.json", "chapter_exit")]),
                ]:
                    subprocess.run([
                        engine, "--headless", "--path", str(ROOT), "--log-file", str(OUTPUT / f"api_{scenario}.log"),
                        "--script", "res://verification/mb06_phase3/chapter_probe.gd", "--",
                        "--transport", "--locale=en", f"--api-base=http://127.0.0.1:{port}{fixture['API_PREFIX']}", *flags,
                    ], cwd=ROOT, check=True, timeout=140)
                    for filename, last_event in checks:
                        check_session(fixture["connect"], database, filename, last_event)
            finally:
                server.terminate()
                server.wait(timeout=10)


if __name__ == "__main__":
    verify(sys.argv[1])
