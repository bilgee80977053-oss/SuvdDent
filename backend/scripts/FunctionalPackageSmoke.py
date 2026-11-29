"""Check the exact extracted Windows functional package without external email."""
import argparse
import contextlib
import json
import os
from pathlib import Path
import queue
import re
import socket
import ssl
import subprocess
import tempfile
import threading
import urllib.request
from zipfile import ZipFile

from academic_browser_probe import validate_browser

USER_SECRETS_ID = "575b0623-3403-42ee-a115-4fe7c2a73491"
# Synthetic test identity; the hosted smoke only logs in and never submits a
# registration, consent, or booking to the real SMTP adapter.
DIRECTOR_PHONE = "00007483"
DIRECTOR_PASSWORD = "Synthetic-Windows-CI-0473!"
DEFAULT_PORT = 7235
ALTERNATE_PORT = 17235


def reject_writes_or_links(zip_file, parent):
    for item in zip_file.infolist():
        candidate = (parent / item.filename).resolve()
        if parent not in candidate.parents or (item.external_attr >> 16) & 0o170000 == 0o120000:
            raise ValueError("Invalid archive path.")
        forbidden = {"secrets.json", "local.db"}
        if candidate.name.lower() in forbidden or candidate.suffix.lower() in {".pfx", ".pem", ".key", ".sqlite", ".db"}:
            raise ValueError("User state, SQLite or certificate material must not ship in this package.")
    if zip_file.testzip() is not None:
        raise ValueError("Archive CRC failed.")


def run_rejected(command, directory, env, marker):
    result = subprocess.run(command, cwd=directory, env=env, stdin=subprocess.DEVNULL,
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, encoding="utf-8",
                            errors="replace", timeout=35)
    if result.returncode == 0 or marker not in result.stdout or "SUVDDENT FUNCTIONAL READY" in result.stdout:
        categories = re.findall(r"\[(?:[A-Z][A-Z_]+)\]", result.stdout)
        raise RuntimeError(f"Expected launcher rejection {marker} (exit {result.returncode}; tags {categories[:8]}).")


def main():
    args = argparse.ArgumentParser(description=__doc__)
    args.add_argument("package", type=Path)
    args.add_argument("revision")
    args.add_argument("--ca-file", type=Path, required=True)
    args.add_argument("--midnight", action="store_true",
                      help="Require Midnight's themed entry action before functional login.")
    args.add_argument("--browser", action="append", required=True, metavar="NAME=PATH")
    config = args.parse_args()
    if os.name != "nt" or not re.fullmatch(r"[0-9a-f]{40}", config.revision):
        raise SystemExit("This test requires a Windows runner and a complete verified revision.")
    if any(key in os.environ for key in ("NEXORA_PG_TEST_CONNECTION", "PGPASSWORD")):
        raise SystemExit("PostgreSQL opt-in variables are forbidden for this smoke.")
    browsers = []
    for value in config.browser:
        name, separator, path = value.partition("=")
        if not separator or not name or not Path(path).is_file():
            args.error("An actual browser executable is required.")
        browsers.append((name, path))
    if {item[0] for item in browsers} != {"Chrome", "Edge"}:
        args.error("Pass actual Chrome and Edge executables.")

    with tempfile.TemporaryDirectory(prefix="suvddent-functional-smoke-") as folder, \
         tempfile.TemporaryDirectory(prefix="suvddent-functional-data-") as data:
        parent = Path(folder).resolve()
        with ZipFile(config.package) as zip_file:
            reject_writes_or_links(zip_file, parent)
            zip_file.extractall(parent)
        demo = parent / "SuvdDent_Functional"
        info = json.loads((demo / "BUILD-METADATA.json").read_text(encoding="utf-8"))
        if info.get("revision") != config.revision:
            raise ValueError("Package revision did not match the GitHub candidate.")

        private_appdata = parent / "ci-appdata"
        secret_path = private_appdata / "Microsoft" / "UserSecrets" / USER_SECRETS_ID / "secrets.json"
        secret_path.parent.mkdir(parents=True)
        secret_path.write_text(json.dumps({
            "Email:Host": "smtp.gmail.com", "Email:Port": "587",
            "Email:Username": "functional-smoke@example.invalid",
            "Email:Password": "Synthetic-Not-An-SMTP-Credential",
            "Email:From": "functional-smoke@example.invalid",
            "Seed:AdminPhone": DIRECTOR_PHONE,
            "Seed:AdminPassword": DIRECTOR_PASSWORD,
        }), encoding="utf-8")
        env = {**os.environ, "APPDATA": str(private_appdata), "PYTHONUTF8": "1"}
        command = ["cmd.exe", "/d", "/c", "START_FUNCTIONAL.cmd",
                   "-NoBrowser", "-DataDirectory", data]
        run_rejected(command + ["-Port", str(ALTERNATE_PORT)], demo,
                     {**env, "APPDATA": str(parent / "ci-no-secrets")}, "[GMAIL_CONFIG]")
        with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as bystander:
            bystander.setsockopt(socket.SOL_SOCKET, socket.SO_EXCLUSIVEADDRUSE, 1)
            bystander.bind(("127.0.0.1", DEFAULT_PORT))
            bystander.listen(1)
            run_rejected(command + ["-Port", str(DEFAULT_PORT)], demo, env, "[PORT_IN_USE]")

            app = subprocess.Popen(command + ["-Port", str(ALTERNATE_PORT), "-DemoCatalog"],
                                   cwd=demo, env=env, stdin=subprocess.DEVNULL,
                                   stdout=subprocess.PIPE, stderr=subprocess.STDOUT, encoding="utf-8",
                                   errors="replace", creationflags=subprocess.CREATE_NEW_PROCESS_GROUP)
            events = queue.Queue()
            markers = []
            try:
                def capture():
                    for line in app.stdout:
                        if line.startswith(f"SuvdDent Functional: https://localhost:{ALTERNATE_PORT}/"):
                            events.put(True)
                        markers.extend(re.findall(r"\[(?:[A-Z][A-Z_]+)\]", line))
                    events.put(False)

                threading.Thread(target=capture, daemon=True).start()
                try:
                    success = events.get(timeout=45)
                except queue.Empty:
                    success = False
                if not success:
                    raise RuntimeError(f"Functional launcher did not reach trusted HTTPS readiness (exit {app.poll()}; tags {markers[:8]}).")
                run_rejected(command + ["-Port", "18235"], demo, env, "[ALREADY_RUNNING]")

                tls = ssl.create_default_context(cafile=str(config.ca_file.resolve()))
                fetch = urllib.request.build_opener(urllib.request.ProxyHandler({}), urllib.request.HTTPSHandler(context=tls))
                base = f"https://localhost:{ALTERNATE_PORT}"
                for route, token, mime in (
                    ("/health", b"Healthy", None), ("/", b"flutter_bootstrap.js", "text/html"),
                    ("/main.dart.js", b"SUVDDENT_FUNCTIONAL_LOCAL_HTTPS", "text/javascript"),
                    ("/canvaskit/chromium/canvaskit.js", None, "text/javascript"),
                    ("/canvaskit/chromium/canvaskit.wasm", b"\0asm", "application/wasm"),
                ):
                    with fetch.open(base + route, timeout=10) as res:
                        data_bytes = res.read()
                        if res.status != 200 or not data_bytes or (token and token not in data_bytes):
                            raise RuntimeError(f"Invalid HTTPS application response for {route}.")
                        if mime and res.headers.get_content_type() != mime:
                            raise RuntimeError(f"Incorrect application asset MIME at {route}.")
                for name, path in browsers:
                    validate_browser(name, path, ALTERNATE_PORT, ALTERNATE_PORT, DIRECTOR_PASSWORD,
                                     functional=True, identifier=DIRECTOR_PHONE, midnight=config.midnight)
                print("Windows functional ZIP: busy port preserved, duplicate rejected, HTTPS health and genuine Chrome/Edge UI + login passed. No external email sent.")
            finally:
                if app.poll() is None:
                    subprocess.run(["taskkill", "/PID", str(app.pid), "/T", "/F"],
                                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=10)
                    with contextlib.suppress(subprocess.TimeoutExpired):
                        app.wait(timeout=12)


if __name__ == "__main__":
    main()
