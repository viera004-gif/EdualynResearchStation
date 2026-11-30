"""Verify MB04's production telemetry router against a temporary synthetic roster."""

from contextlib import closing, contextmanager
import json
from pathlib import Path
import socket
import sqlite3
import subprocess
import sys
from tempfile import TemporaryDirectory
import time

ROOT = Path(__file__).resolve().parents[2]
API_PREFIX = "/api/v2/research-station"


@contextmanager
def connect(database):
    with closing(sqlite3.connect(database)) as connection:
        connection.row_factory = sqlite3.Row
        with connection:
            yield connection


def serve(database, port):
    from fastapi import FastAPI
    import uvicorn

    sys.path.insert(0, str(ROOT.parent / "StudentPlanner" / "backend"))
    from research_station import create_research_station_router, init_research_station_schema

    with connect(database) as connection:
        connection.execute("CREATE TABLE students (id INTEGER PRIMARY KEY)")
        connection.execute("INSERT INTO students VALUES (1)")
        init_research_station_schema(connection)
    app = FastAPI()
    app.include_router(create_research_station_router(lambda: connect(database)))
    uvicorn.run(app, host="127.0.0.1", port=port, log_level="warning")


def wait_for_server(server, port):
    for _ in range(80):
        try:
            with socket.create_connection(("127.0.0.1", port), timeout=.2):
                return
        except OSError:
            if server.poll() is not None:
                break
            time.sleep(.15)
    raise RuntimeError("Isolated API did not listen")


def verify(engine):
    with socket.socket() as reservation:
        reservation.bind(("127.0.0.1", 0))
        port = reservation.getsockname()[1]
    with TemporaryDirectory(dir=ROOT / ".cache", prefix="mb04_p3_api_") as folder:
        database = Path(folder) / "test.sqlite"
        with (ROOT / ".cache" / "mb04_p3_api.log").open("w", encoding="utf-8") as log:
            server = subprocess.Popen(
                [sys.executable, "-B", __file__, "serve", str(database), str(port)],
                stdout=log, stderr=log,
                creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0),
            )
            try:
                wait_for_server(server, port)
                subprocess.run([
                    engine, "--path", str(ROOT), "--log-file", ".cache/mb04_p3_online_engine.log",
                    "--script", "res://verification/mb04_phase3/chapter_probe.gd", "--",
                    "--mb04-transport-only", "--locale=en", "--coolant-config=C",
                    "--progress-file=res://.cache/mb04_p3_online_progress.json",
                    f"--api-base=http://127.0.0.1:{port}{API_PREFIX}",
                ], cwd=ROOT, check=True, timeout=140)
                trace = json.loads((ROOT / ".cache/mb04_p3_A_en_supported_online_trace.json").read_text(encoding="utf-8"))
                with connect(database) as connection:
                    session = connection.execute(
                        "SELECT * FROM research_station_sessions WHERE session_uuid=?", (trace["session_uuid"],)
                    ).fetchone()
                    assert session["status"] == "completed" and session["session_purpose"] == "intervention"
                    stored = connection.execute(
                        "SELECT * FROM research_station_events WHERE session_id=? ORDER BY event_index", (session["id"],)
                    ).fetchall()
                    assert len(stored) == len(trace["events"]) == trace["acknowledged"]
                    for row, event in zip(stored, trace["events"]):
                        assert row["event_uuid"] == event["event_uuid"] and row["event_type"] == event["event_type"]
                        assert row["event_index"] == event["event_index"] and row["mission_id"] == event["mission_id"]
                        assert json.loads(row["metadata_json"]) == event["metadata"]
                print(f"Isolated router persisted all {len(stored)} MB04 events with matching metadata and completed the session.")
            finally:
                server.terminate()
                server.wait(timeout=10)


if __name__ == "__main__":
    if sys.argv[1] == "serve":
        serve(sys.argv[2], int(sys.argv[3]))
    else:
        verify(sys.argv[1])
