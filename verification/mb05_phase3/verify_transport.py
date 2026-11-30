"""Run the production MB05 transport against an isolated synthetic roster."""

import json
from pathlib import Path
import runpy
import socket
import subprocess
import sys
from tempfile import TemporaryDirectory


ROOT = Path(__file__).resolve().parents[2]
FIXTURE = ROOT / "verification" / "mb04_phase3" / "verify_transport.py"


def verify(engine):
    fixture = runpy.run_path(str(FIXTURE))
    with socket.socket() as reservation:
        reservation.bind(("127.0.0.1", 0))
        port = reservation.getsockname()[1]
    with TemporaryDirectory(dir=ROOT / ".cache", prefix="mb05_api_") as folder:
        database = Path(folder) / "test.sqlite"
        with (ROOT / ".cache" / "mb05_p3_api_server.log").open("w", encoding="utf-8") as log:
            server = subprocess.Popen(
                [sys.executable, "-B", str(FIXTURE), "serve", str(database), str(port)],
                stdout=log, stderr=log,
                creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0),
            )
            try:
                fixture["wait_for_server"](server, port)
                subprocess.run(
                    [engine, "--path", str(ROOT), "--log-file", ".cache/mb05_p3_api_engine.log",
                     "--script", "res://verification/mb05_phase3/chapter_probe.gd", "--",
                     "--mb05-transport-only", "--locale=en",
                     "--progress-file=res://.cache/mb05_p3_api_progress.json",
                     f"--api-base=http://127.0.0.1:{port}{fixture['API_PREFIX']}"],
                    cwd=ROOT, check=True, timeout=140,
                )
                path = ROOT / ".cache" / "mb05_phase3" / "en_A_supported_online_trace.json"
                trace = json.loads(path.read_text(encoding="utf-8"))
                with fixture["connect"](database) as connection:
                    session = connection.execute(
                        "SELECT * FROM research_station_sessions WHERE session_uuid=?", (trace["session_uuid"],)
                    ).fetchone()
                    assert session["status"] == "completed" and session["session_purpose"] == "intervention"
                    stored = connection.execute(
                        "SELECT * FROM research_station_events WHERE session_id=? ORDER BY event_index", (session["id"],)
                    ).fetchall()
                assert len(stored) == len(trace["events"]) == trace["acknowledged"]
                assert not trace["pending"] and not trace["quarantined"]
                for row, event in zip(stored, trace["events"]):
                    for field in ("event_uuid", "event_type", "event_index", "mission_id"):
                        assert row[field] == event[field]
                    assert json.loads(row["metadata_json"]) == event["metadata"]
                print(f"Isolated API persisted and acknowledged {len(stored)} MB05 events and closed the session.")
            finally:
                server.terminate()
                server.wait(timeout=10)


if __name__ == "__main__":
    verify(sys.argv[1])
