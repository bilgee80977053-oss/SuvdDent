"""Check the full extracted academic ZIP, using START_WINDOWS.cmd on Windows."""
import argparse
import json
import os
from pathlib import Path
import queue
import re
import signal
import subprocess
import sys
import tempfile
import threading
import time
import urllib.request
import zipfile


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("package", type=Path)
    parser.add_argument("revision")
    args = parser.parse_args()
    if not re.fullmatch("[0-9a-f]{40}", args.revision):
        raise SystemExit("Expected a full revision.")
    if any(key in os.environ for key in ("NEXORA_PG_TEST_CONNECTION", "PGPASSWORD")):
        raise SystemExit("PostgreSQL environment opt-in is forbidden.")
    windows = os.name == "nt"
    with tempfile.TemporaryDirectory(prefix="suvddent-packaged-") as storage:
        parent = Path(storage).resolve()
        with zipfile.ZipFile(args.package) as package:
            for entry in package.infolist():
                candidate = (parent / entry.filename).resolve()
                if parent not in candidate.parents:
                    raise ValueError("Archive entry would leave the extraction directory.")
            if package.testzip() is not None:
                raise ValueError("Archive CRC failed.")
            package.extractall(parent)
        demo = parent / "SuvdDent_Academic_Demo"
        metadata = json.loads((demo / "BUILD-METADATA.json").read_text(encoding="utf-8"))
        if metadata["revision"] != args.revision:
            raise ValueError("Unexpected release revision.")
        command = (["cmd.exe", "/d", "/c", "START_WINDOWS.cmd", "--no-browser"] if windows else
                   [sys.executable, str(demo / "run-school-demo.py"), "--no-browser"])
        events = queue.Queue()
        spawn = {"creationflags": subprocess.CREATE_NEW_PROCESS_GROUP} if windows else {"start_new_session": True}
        process = subprocess.Popen(command, cwd=demo, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                   encoding="utf-8", errors="replace", **spawn)
        try:
            def read_markers():
                for line in process.stdout:
                    # Intentionally do not record classroom passwords or codes.
                    if line.startswith("School demo: http://127.0.0.1:7357/"):
                        events.put(True)
                events.put(False)
            threading.Thread(target=read_markers, daemon=True).start()
            try:
                if not events.get(timeout=45):
                    raise RuntimeError("Extracted launcher exited before its readiness marker.")
            except queue.Empty as error:
                raise RuntimeError("Extracted launcher did not become ready.") from error
            client = urllib.request.build_opener(urllib.request.ProxyHandler({}))
            for url, marker in (
                ("http://127.0.0.1:5018/health", b"Healthy"),
                ("http://127.0.0.1:7357/", b"flutter_bootstrap.js"),
                ("http://127.0.0.1:7357/canvaskit/canvaskit.wasm", b"\0asm"),
            ):
                with client.open(url, timeout=8) as response:
                    if response.status != 200 or marker not in response.read(16_384):
                        raise RuntimeError("Extracted service response did not match package expectations.")
            print(f"Extracted academic package: launcher, health, Web entry and WebAssembly passed on {sys.platform}.")
        finally:
            if process.poll() is None:
                if windows:
                    subprocess.run(["taskkill", "/PID", str(process.pid), "/T", "/F"],
                                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=10)
                else:
                    os.killpg(process.pid, signal.SIGINT)
            try:
                process.wait(timeout=12)
            except subprocess.TimeoutExpired:
                if windows:
                    process.kill()
                else:
                    os.killpg(process.pid, signal.SIGKILL)
                process.wait(timeout=5)


if __name__ == "__main__":
    main()
