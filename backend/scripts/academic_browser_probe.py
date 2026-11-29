"""Dependency-free Chromium DevTools smoke for a running local academic demo."""
import base64
import hashlib
import itertools
import json
import os
import re
from pathlib import Path
import socket
import struct
import subprocess
import tempfile
import time
import urllib.request
from urllib.parse import urlsplit

GUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"


class DevTools:
    def __init__(self, endpoint, api_port=5018, web_port=7357, functional=False):
        url = urlsplit(endpoint)
        if url.scheme != "ws" or url.hostname != "127.0.0.1" or not url.port:
            raise RuntimeError("Browser DevTools did not provide a local endpoint.")
        self.sock = socket.create_connection((url.hostname, url.port), timeout=10)
        self.reader = self.sock.makefile("rb")
        key = base64.b64encode(os.urandom(16)).decode("ascii")
        self.sock.sendall((f"GET {url.path} HTTP/1.1\r\n"
                          f"Host: {url.netloc}\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n"
                          f"Sec-WebSocket-Key: {key}\r\nSec-WebSocket-Version: 13\r\n\r\n").encode())
        status = self.reader.readline(4096)
        headers = {}
        for _ in range(32):
            line = self.reader.readline(4096)
            if line == b"\r\n":
                break
            name, value = line.split(b":", 1)
            headers[name.lower()] = value.strip()
        accept = base64.b64encode(hashlib.sha1((key + GUID).encode()).digest())
        if not status.startswith(b"HTTP/1.1 101 ") or headers.get(b"sec-websocket-accept") != accept:
            raise RuntimeError("Browser DevTools WebSocket upgrade failed.")
        self.ids = itertools.count(1)
        self.outside = set()
        self.decoded = {}
        self.api_responses = {}
        self.api_port = api_port
        self.web_port = web_port
        self.functional = functional

    def close(self):
        self.reader.close()
        self.sock.close()

    def send_frame(self, opcode, payload):
        length = len(payload)
        if length < 126:
            size = bytes([0x80 | length])
        elif length <= 65535:
            size = b"\xfe" + struct.pack("!H", length)
        else:
            size = b"\xff" + struct.pack("!Q", length)
        mask = os.urandom(4)
        body = bytes(value ^ mask[i % 4] for i, value in enumerate(payload))
        self.sock.sendall(bytes([0x80 | opcode]) + size + mask + body)

    def receive(self):
        chunks = []
        while True:
            header = self.reader.read(2)
            if len(header) != 2:
                raise RuntimeError("Browser disconnected before rendering the application.")
            flags, size = header
            if size & 0x80:
                raise RuntimeError("Unexpected masked frame from browser DevTools.")
            if size == 126:
                size = struct.unpack("!H", self.reader.read(2))[0]
            elif size == 127:
                size = struct.unpack("!Q", self.reader.read(8))[0]
            if size > 2_000_000:
                raise RuntimeError("Unexpected oversized browser DevTools frame.")
            opcode = flags & 0x0F
            body = self.reader.read(size)
            if opcode == 8:
                raise RuntimeError("Browser closed its DevTools connection before rendering.")
            if opcode == 9:
                self.send_frame(10, body)
                continue
            if opcode == 10:
                continue
            chunks.append(body)
            if flags & 0x80:
                return json.loads(b"".join(chunks))

    def send(self, method, params):
        number = next(self.ids)
        self.send_frame(1, json.dumps({"id": number, "method": method, "params": params}).encode())
        return number

    def command(self, method, **params):
        wanted = self.send(method, params)
        while True:
            row = self.receive()
            if row.get("id") == wanted:
                if "error" in row:
                    raise RuntimeError(f"Browser rejected DevTools command {method}.")
                return row.get("result", {})
            event, data = row.get("method"), row.get("params", {})
            if event == "Fetch.requestPaused":
                url = urlsplit(data["request"]["url"])
                local = (url.scheme == "https" and url.hostname == "localhost" and url.port == self.web_port
                         if self.functional else
                         url.scheme == "http" and url.hostname == "127.0.0.1" and url.port in (self.api_port, self.web_port))
                if local or url.scheme in ("data", "blob"):
                    self.send("Fetch.continueRequest", {"requestId": data["requestId"]})
                else:
                    self.outside.add((url.scheme, url.hostname))
                    self.send("Fetch.failRequest", {"requestId": data["requestId"], "errorReason": "BlockedByClient"})
            elif event == "Network.responseReceived":
                response = data.get("response", {})
                url = urlsplit(response.get("url", ""))
                api_host = "localhost" if self.functional else "127.0.0.1"
                if url.hostname == api_host and url.port == self.api_port:
                    self.api_responses[url.path.lower()] = response.get("status")
                if url.path.startswith("/canvaskit/"):
                    self.decoded[url.path] = (response.get("status"), response.get("mimeType"))

    def evaluate(self, expression):
        result = self.command("Runtime.evaluate", expression=expression, returnByValue=True)
        if "exceptionDetails" in result:
            raise RuntimeError("Browser could not inspect the accessibility tree.")
        return result.get("result", {}).get("value")


WALK = """
  const find = (selector, root = document) => {
    const result = [...root.querySelectorAll(selector)];
    for (const node of root.querySelectorAll('*')) {
      if (node.shadowRoot) result.push(...find(selector, node.shadowRoot));
    }
    return result;
  };
  const label = node => node.getAttribute('aria-label') || node.textContent || '';
"""


def start_browser(binary, client, profile, functional):
    attempts = (False, True) if functional else (False,)
    for fixed_debug_port in attempts:
        run_dir = profile / ("retry" if fixed_debug_port else "first") if functional else profile
        run_dir.mkdir(exist_ok=True)
        marker = run_dir / "DevToolsActivePort"
        if fixed_debug_port:
            # Use a fresh loopback-only DevTools endpoint if Chromium did not
            # write the ephemeral port file. Never attach to an existing tab.
            with socket.socket() as slot:
                slot.bind(("127.0.0.1", 0))
                port = slot.getsockname()[1]
        else:
            port = 0
        flags = ["--headless" if fixed_debug_port else "--headless=new",
                 f"--remote-debugging-port={port}", "--remote-debugging-address=127.0.0.1",
                 f"--user-data-dir={run_dir}", "--no-first-run", "--no-default-browser-check",
                 "--disable-background-networking", "--disable-component-update", "--disable-sync",
                 "--disable-dev-shm-usage", "--window-size=390,844", "about:blank"]
        if functional:
            flags[0:0] = ["--disable-gpu", "--no-proxy-server"]
        if os.name != "nt":
            flags.insert(0, "--no-sandbox")
        log = run_dir / "startup.log"
        with log.open("wb") as output:
            process = subprocess.Popen([str(binary), *flags], stdout=output, stderr=subprocess.STDOUT)
        deadline = time.monotonic() + (40 if functional else 20)
        while process.poll() is None and time.monotonic() < deadline:
            try:
                try:
                    actual_port = int(marker.read_text(encoding="ascii").splitlines()[0])
                except (OSError, IndexError, ValueError):
                    # Read only the launched process's own log for a fixed-format
                    # endpoint marker, then verify a new blank page on localhost.
                    output = log.read_text(encoding="utf-8", errors="replace")[-8192:]
                    advertised = re.search(r"DevTools listening on ws://127[.]0[.]0[.]1:([0-9]{1,5})/devtools/browser/", output)
                    if advertised is None:
                        time.sleep(0.15)
                        continue
                    actual_port = int(advertised.group(1))
                if not 1024 <= actual_port <= 65535 or fixed_debug_port and actual_port != port:
                    raise RuntimeError("Unexpected DevTools port advertised by the test browser.")
                with client.open(f"http://127.0.0.1:{actual_port}/json/list", timeout=2) as response:
                    pages = json.load(response)
                endpoint = next((page["webSocketDebuggerUrl"] for page in pages
                                 if page["type"] == "page" and page["url"] == "about:blank"), None)
                if endpoint and process.poll() is None:
                    return process, endpoint
            except (OSError, RuntimeError, ValueError, IndexError, KeyError):
                pass
            time.sleep(0.15)
        status = process.poll()
        stop_browser(process)
        # Never emit URLs or raw browser logs.
        lower = log.read_text(encoding="utf-8", errors="replace")[:8000].lower()
        known = [message for message in ("access is denied", "process singleton", "failed to create",
                 "remote debugging", "devtools listening", "gpu process", "crashpad") if message in lower]
        if functional:
            print(f"Windows Chromium launch attempt: exited={status}, detected={known}.", flush=True)
    raise RuntimeError(f"{binary.name} never exposed a local DevTools endpoint.")


def stop_browser(process):
    if process.poll() is None:
        if os.name == "nt":
            subprocess.run(["taskkill", "/PID", str(process.pid), "/T", "/F"],
                           capture_output=True, timeout=10)
        else:
            process.terminate()
        try:
            process.wait(timeout=10)
        except subprocess.TimeoutExpired:
            process.kill()
            process.wait(timeout=5)


def validate_browser(name, executable, api_port, web_port, password, *,
                     functional=False, identifier="school-patient@example.invalid", midnight=False):
    if midnight and not functional:
        raise ValueError("The Midnight browser probe requires the functional HTTPS package.")
    entry_label = json.dumps("Үргэлжлүүлэх" if midnight else "Цаг сонгох")
    binary = Path(executable).resolve(strict=True)
    client = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    with tempfile.TemporaryDirectory(prefix="suvddent-browser-") as profile:
        process, endpoint = start_browser(binary, client, Path(profile), functional)
        protocol = None
        try:
            protocol = DevTools(endpoint, api_port, web_port, functional)
            protocol.command("Page.enable")
            protocol.command("Network.enable")
            protocol.command("Emulation.setDeviceMetricsOverride", width=1280, height=960,
                             deviceScaleFactor=1, mobile=False)
            protocol.command("Fetch.enable", patterns=[{"urlPattern": "http*://*"}])
            origin = f"https://localhost:{web_port}" if functional else f"http://127.0.0.1:{web_port}"
            navigation = protocol.command("Page.navigate", url=f"{origin}/")
            if navigation.get("errorText"):
                error = navigation["errorText"]
                if not error.startswith("net::ERR_") or not error.replace("net::ERR_", "").replace("_", "").isalnum():
                    error = "navigation error"
                raise RuntimeError(f"{name} could not open the packaged application: {error}.")
            deadline = time.monotonic() + 25
            find_home = "(() => {" + WALK + """
              const activation = find('flt-semantics-placeholder')[0];
              if (activation) activation.click();
              const book = find('flt-semantics[role="button"]').find(n => label(n).trim() === """ + entry_label + """);
              if (!book || book.getAttribute('aria-disabled') === 'true') return null;
              const box = book.getBoundingClientRect();
              const x = box.left + box.width / 2;
              const y = box.top + box.height / 2;
              return x > 0 && x < innerWidth && y > 0 && y < innerHeight ? {x,y} : null;
            })()"""
            saw_login = "(() => {" + WALK + """
              return find('flt-semantics[role="button"]').some(n => label(n).trim() === 'Бүртгүүлэх');
            })()"""
            find_onboarding = find_home.replace(entry_label, json.dumps("Эхлэх"))

            def hit(location):
                protocol.command("Input.dispatchMouseEvent", type="mousePressed", button="left", clickCount=1, **location)
                protocol.command("Input.dispatchMouseEvent", type="mouseReleased", button="left", clickCount=1, **location)

            def expect_action(selector, deadline, description):
                while True:
                    point = protocol.evaluate(selector)
                    if point:
                        return point
                    if time.monotonic() >= deadline:
                        raise RuntimeError(f"{name}: {description}")
                    time.sleep(0.15)

            def expect_login():
                deadline = time.monotonic() + 10
                while not protocol.evaluate(saw_login):
                    if time.monotonic() >= deadline:
                        raise RuntimeError(f"{name} rendered Flutter, but its action did not open login.")
                    time.sleep(0.15)

            hit(expect_action(find_home, deadline, "Flutter welcome action was unavailable."))
            if midnight:
                hit(expect_action(find_onboarding, time.monotonic() + 10, "Midnight onboarding start was unavailable."))
            expect_login()

            if midnight:
                protocol.evaluate("(() => { history.back(); return true; })()")
                expect_action(find_onboarding, time.monotonic() + 10, "Browser Back from Midnight login did not restore onboarding.")
                protocol.evaluate("(() => { history.back(); return true; })()")
                hit(expect_action(find_home, time.monotonic() + 10, "Browser Back from Midnight onboarding did not restore welcome."))
                hit(expect_action(find_onboarding, time.monotonic() + 10, "Midnight onboarding did not reopen."))
                expect_login()
                print(f"{name}: Midnight welcome → onboarding → login → Browser Back twice → welcome → onboarding → login passed.")

            for field, value in (("Имэйл эсвэл утас", identifier), ("Нууц үг", password)):
                expression = "(() => {" + WALK + """
                  const input = find('input').find(n => n.getAttribute('aria-label') === FIELD);
                  if (!input) return null;
                  const r = input.getBoundingClientRect();
                  return r.width && r.height ? {x:r.x+r.width/2,y:r.y+r.height/2} : null;
                })()""".replace("FIELD", json.dumps(field))
                deadline = time.monotonic() + 10
                loc = None
                while loc is None and time.monotonic() < deadline:
                    loc = protocol.evaluate(expression)
                    if loc is None:
                        time.sleep(0.15)
                if loc is None:
                    raise RuntimeError(f"{name} did not render the expected login inputs.")
                hit(loc)
                # Let Flutter attach the editable input after the focus event.
                time.sleep(0.25)
                protocol.command("Input.insertText", text=value)
                time.sleep(0.20)

            submit = protocol.evaluate("(() => {" + WALK + """
              const candidates = find('flt-semantics[role="button"]').filter(n =>
                  label(n).trim() === 'Нэвтрэх' && n.getAttribute('aria-disabled') !== 'true');
              if (!candidates.length) return null;
              const r = candidates[candidates.length-1].getBoundingClientRect();
              return {x:r.x+r.width/2,y:r.y+r.height/2};
            })()""")
            if not submit:
                raise RuntimeError(f"{name} did not render a login action.")
            hit(submit)
            deadline = time.monotonic() + 15
            while protocol.api_responses.get("/api/auth/login") != 200:
                protocol.evaluate("true")
                if time.monotonic() >= deadline:
                    raise RuntimeError(f"{name} Flutter login did not reach the configured API port successfully: HTTP status={protocol.api_responses.get('/api/auth/login')}.")
                time.sleep(0.15)
            if not any(path.endswith(".js") and result == (200, "text/javascript")
                       for path, result in protocol.decoded.items()):
                raise RuntimeError(f"{name} did not use the packaged JavaScript MIME.")
            if not any(path.endswith(".wasm") and result == (200, "application/wasm")
                       for path, result in protocol.decoded.items()):
                raise RuntimeError(f"{name} did not use the packaged WebAssembly MIME.")
            if protocol.outside:
                raise RuntimeError(f"{name} attempted an external page request: {sorted(map(str, protocol.outside))}.")
            print(f"{name}: real Flutter home, CanvasKit MIME, and login on the configured API port passed; no external page requests.")
        finally:
            if protocol is not None:
                protocol.close()
            stop_browser(process)
