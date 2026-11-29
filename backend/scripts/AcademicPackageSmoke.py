"""Check the full extracted academic ZIP, using START_WINDOWS.cmd on Windows."""
import argparse
from contextlib import ExitStack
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
    if value.startswith("School demo stopped: "):
        # Emit only the known status/error categories from the runner. Do not
        # emit arbitrary exception text or console output containing test codes.
        if value.startswith(("School demo stopped: [PORT_IN_USE]", "School demo stopped: [ALREADY_RUNNING]")):
            return value[:210]
        stderr = value[len("School demo stopped: "):]
        categories = {
            "түгжээ": "launcher lock",
            "код ": "launcher/API startup error",
            "10013": "Windows access denied 10013",
            ".NET": "runtime prerequisite",
            "ZIP": "archive prerequisite",
        }
        return "Launcher failure: " + next((label for key, label in categories.items() if key in stderr), "unclassified")
    if value.startswith("UnicodeEncodeError:"):
        return "Launcher output encoding error (UnicodeEncodeError)."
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


def reserve(port, windows):
    handle = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    try:
        if windows:
            handle.setsockopt(socket.SOL_SOCKET, socket.SO_EXCLUSIVEADDRUSE, 1)
        else:
            # TIME_WAIT is not a live listener; never allow SO_REUSEPORT.
            handle.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        handle.bind(("127.0.0.1", port))
        handle.listen(1)
    except BaseException:
        handle.close()
        raise
    return handle


def assert_rejected(command, demo, reason, port=None, require_owner=False):
    result = subprocess.run(command, cwd=demo, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                            stderr=subprocess.STDOUT, encoding="utf-8", errors="replace", timeout=40)
    line = next((line for line in result.stdout.splitlines() if reason in line), "")
    if result.returncode == 0 or "SUVDDENT ACADEMIC READY" in result.stdout or not line:
        notes = [marker for entry in result.stdout.splitlines() if (marker := diagnostic(entry))]
        raise RuntimeError(f"Launcher did not reject startup for {reason} "
                           f"(exit={result.returncode}, diagnostics={notes[:12]}).")
    if port is not None and not re.search(rf"\b{port}\b", line):
        raise RuntimeError("Launcher did not identify the occupied port.")
    if require_owner and not re.search(rf"\bPID {os.getpid()}\b", line):
        raise RuntimeError("Launcher did not report the Windows test listener's owner PID.")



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
        api_port, web_port = 2518, 9357
        api = f"http://127.0.0.1:{api_port}"
        web = f"http://127.0.0.1:{web_port}"
        with ExitStack() as held:
            existing_api = held.enter_context(reserve(5018, windows))
            assert_rejected(command, demo, "[PORT_IN_USE]", 5018, windows)
            existing_web = held.enter_context(reserve(7357, windows))
            assert_rejected(command + ["--api-port", str(api_port), "--web-port", "7357"],
                            demo, "[PORT_IN_USE]", 7357, windows)
            print("Default API and web port conflicts rejected; their listeners remain running.", flush=True)

            candidate = command + ["--api-port", str(api_port), "--web-port", str(web_port)]
            events = queue.Queue()
            diagnostics = []
            spawn = {"creationflags": subprocess.CREATE_NEW_PROCESS_GROUP} if windows else {"start_new_session": True}
            process = subprocess.Popen(candidate, cwd=demo, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                                       stderr=subprocess.STDOUT, encoding="utf-8", errors="replace", **spawn)
            try:
                def read_markers():
                    password = None
                    for line in process.stdout:
                        # Keep synthetic login material in memory; never emit it to the CI log.
                        captured = re.fullmatch(r"This run's synthetic password: (Demo-[0-9A-F]+!)", line.strip())
                        if captured:
                            password = captured.group(1)
                        if line.startswith(f"School demo: {web}/"):
                            events.put(password)
                        marker = diagnostic(line)
                        if marker and len(diagnostics) < 18:
                            diagnostics.append(marker)
                    events.put(None)
                threading.Thread(target=read_markers, daemon=True).start()
                try:
                    password = events.get(timeout=45)
                    if not password:
                        raise RuntimeError(f"Extracted launcher exited before readiness (exit={process.poll()}).")
                except queue.Empty as error:
                    raise RuntimeError("Extracted launcher did not become ready.") from error
                finally:
                    for marker in diagnostics:
                        print(marker, flush=True)
                assert_rejected(command + ["--api-port", "3518", "--web-port", "8357"], demo, "[ALREADY_RUNNING]")
                assert existing_api.getsockname()[1] == 5018 and existing_web.getsockname()[1] == 7357
                client = urllib.request.build_opener(urllib.request.ProxyHandler({}))
                expected = [
                    (f"{api}/health", b"Healthy", None),
                    (f"{web}/", b"flutter_bootstrap.js", "text/html"),
                    (f"{web}/flutter_bootstrap.js", None, "text/javascript"),
                    (f"{web}/main.dart.js", None, "text/javascript"),
                    (f"{web}/canvaskit/canvaskit.js", None, "text/javascript"),
                    (f"{web}/canvaskit/canvaskit.wasm", b"\0asm", "application/wasm"),
                    (f"{web}/canvaskit/chromium/canvaskit.js", None, "text/javascript"),
                    (f"{web}/canvaskit/chromium/canvaskit.wasm", b"\0asm", "application/wasm"),
                ]
                for url, marker, mime in expected:
                    with client.open(url, timeout=8) as response:
                        body = response.read(16_384)
                        actual = response.headers.get_content_type()
                        if response.status != 200 or not body or (marker is not None and marker not in body):
                            raise RuntimeError("Extracted service response did not match package expectations.")
                        if mime is not None and actual != mime:
                            raise RuntimeError(f"Unexpected Content-Type for {url}: {actual}, expected {mime}.")
                with client.open(f"{web}/suvddent-academic-config.json", timeout=8) as response:
                    if (response.headers.get_content_type() != "application/json"
                            or response.headers.get("Cache-Control") != "no-store"
                            or json.load(response) != {"apiPort": api_port, "webPort": web_port}):
                        raise RuntimeError("Runtime web-to-API port configuration failed.")
                for origin, allowed in ((web, True), ("http://127.0.0.1:7357", False)):
                    request = urllib.request.Request(f"{api}/api/Auth/login", method="OPTIONS", headers={
                        "Origin": origin, "Access-Control-Request-Method": "POST",
                        "Access-Control-Request-Headers": "content-type"})
                    with client.open(request, timeout=8) as response:
                        if (response.headers.get("Access-Control-Allow-Origin") == origin) != allowed:
                            raise RuntimeError("Backend did not scope CORS to the selected frontend port.")
                print(f"Alternate ports {api_port}/{web_port}, duplicate-instance guard, health, CORS and CanvasKit passed on {sys.platform}.")
                for name, path in browsers:
                    validate_browser(name, path, api_port, web_port, password)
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
