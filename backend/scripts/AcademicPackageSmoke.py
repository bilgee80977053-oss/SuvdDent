"""Check the full extracted academic ZIP, using START_WINDOWS.cmd on Windows."""
import argparse
import json
import os
from pathlib import Path
import queue
import re
import signal
import socket
import subprocess
import sys
import tempfile
import threading
import time
import urllib.request
import zipfile

from academic_browser_probe import validate_browser


def diagnostic(line):
    """Emit progress, safe launcher errors and exception types, never child payloads."""
    value = line.strip()
    if value.startswith("Academic launcher check: "):
        return value[:170]
    if value.startswith((
        "School demo stopped: Install ", "School demo stopped: Port ",
        "School demo stopped: Could not verify loopback port ",
        "School demo stopped: The synthetic API did not become healthy.",
        "School demo stopped: The synthetic API exited before readiness",
        "School demo stopped: Unzip the entire school package ",
        "School demo stopped: Could not check .NET runtimes",
        "Python 3.8+ is required.",
    )):
        return value[:210]
    found = re.match(r"^(?:Unhandled exception\. )?((?:System|Microsoft|SQLitePCL)\.[A-Za-z0-9_.]+Exception)\b", value)
    if found:
        return "Backend exception type: " + found.group(1)
    if value.startswith("at ") and re.match(r"at [A-Za-z0-9_.<>+]+\(", value):
        return "Backend stack method: " + value[3:].split("(", 1)[0]
    if "not recognized as an internal or external command" in value:
        return "Windows CMD reported an unrecognized command."
    if value.startswith(("You must install or update .NET", "The application to execute does not exist")):
        return "Dotnet host prerequisite error."
    return None


def assert_busy_api_is_rejected(command, demo, windows):
    # Hold a private test listener. Don't connect to or terminate an unrelated
    # process. The launcher must fail closed and its own child must never announce READY.
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as reserved:
        if windows:
            reserved.setsockopt(socket.SOL_SOCKET, socket.SO_EXCLUSIVEADDRUSE, 1)
        else:
            # Ignore TIME_WAIT left by the preceding API fixture. A live TCP
            # listener still owns the port; deliberately do not use SO_REUSEPORT.
            reserved.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        reserved.bind(("127.0.0.1", 5018))
        reserved.listen(1)
        result = subprocess.run(command, cwd=demo, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                                stderr=subprocess.STDOUT, encoding="utf-8", errors="replace", timeout=40)
        if result.returncode == 0 or "SUVDDENT ACADEMIC READY" in result.stdout:
            raise RuntimeError("Launcher accepted a port held by a separate listener.")
        if "The synthetic API exited before readiness" not in result.stdout:
            raise RuntimeError("Busy-port rejection did not come from the isolated API readiness check.")
    print("Extracted academic package: a separately held API port was rejected.", flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("package", type=Path)
    parser.add_argument("revision")
    parser.add_argument("--browser", action="append", default=[], metavar="NAME=PATH",
                        help="Require an actual Chromium-family browser check; repeat for Chrome and Edge.")
    args = parser.parse_args()
    if not re.fullmatch("[0-9a-f]{40}", args.revision):
        raise SystemExit("Expected a full revision.")
    if any(key in os.environ for key in ("NEXORA_PG_TEST_CONNECTION", "PGPASSWORD")):
        raise SystemExit("PostgreSQL environment opt-in is forbidden.")
    browsers = []
    for browser in args.browser:
        name, sep, path = browser.partition("=")
        if not sep or not name or not Path(path).is_file():
            parser.error("--browser must identify an installed browser executable as NAME=PATH.")
        browsers.append((name, path))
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
        command = (["cmd.exe", "/d", "/c", "START_WINDOWS.cmd", "--no-browser", "--diagnostics"] if windows else
                   [sys.executable, str(demo / "run-school-demo.py"), "--no-browser", "--diagnostics"])
        assert_busy_api_is_rejected(command, demo, windows)
        events = queue.Queue()
        diagnostics = []
        spawn = {"creationflags": subprocess.CREATE_NEW_PROCESS_GROUP} if windows else {"start_new_session": True}
        process = subprocess.Popen(command, cwd=demo, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                   encoding="utf-8", errors="replace", **spawn)
        try:
            def read_markers():
                for line in process.stdout:
                    # Intentionally do not record classroom passwords or codes.
                    if line.startswith("School demo: http://127.0.0.1:7357/"):
                        events.put(True)
                    marker = diagnostic(line)
                    if marker and len(diagnostics) < 18:
                        diagnostics.append(marker)
                events.put(False)
            threading.Thread(target=read_markers, daemon=True).start()
            try:
                if not events.get(timeout=45):
                    raise RuntimeError(f"Extracted launcher exited before its readiness marker (exit={process.poll()}).")
            except queue.Empty as error:
                raise RuntimeError("Extracted launcher did not become ready.") from error
            finally:
                for marker in diagnostics:
                    print(marker, flush=True)
            client = urllib.request.build_opener(urllib.request.ProxyHandler({}))
            expected = [
                ("http://127.0.0.1:5018/health", b"Healthy", None),
                ("http://127.0.0.1:7357/", b"flutter_bootstrap.js", "text/html"),
                ("http://127.0.0.1:7357/flutter_bootstrap.js", None, "text/javascript"),
                ("http://127.0.0.1:7357/main.dart.js", None, "text/javascript"),
                ("http://127.0.0.1:7357/canvaskit/canvaskit.js", None, "text/javascript"),
                ("http://127.0.0.1:7357/canvaskit/canvaskit.wasm", b"\0asm", "application/wasm"),
                ("http://127.0.0.1:7357/canvaskit/chromium/canvaskit.js", None, "text/javascript"),
                ("http://127.0.0.1:7357/canvaskit/chromium/canvaskit.wasm", b"\0asm", "application/wasm"),
            ]
            for url, marker, mime in expected:
                with client.open(url, timeout=8) as response:
                    body = response.read(16_384)
                    actual = response.headers.get_content_type()
                    if response.status != 200 or not body or (marker is not None and marker not in body):
                        raise RuntimeError("Extracted service response did not match package expectations.")
                    if mime is not None and actual != mime:
                        raise RuntimeError(f"Unexpected Content-Type for {url}: {actual}, expected {mime}.")
            print(f"Extracted academic package: launcher, health and Web/CanvasKit MIME passed on {sys.platform}.")
            for name, path in browsers:
                validate_browser(name, path)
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
