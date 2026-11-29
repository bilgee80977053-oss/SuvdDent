"""Local launcher included in the explicitly synthetic academic demo ZIP."""

import argparse
from contextlib import contextmanager
import csv
import errno
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
import io
import json
import os
import re
from pathlib import Path
import shutil
import socket
import stat
import subprocess
import sys
import tempfile
from threading import Event, Thread
import time
from urllib.error import URLError
from urllib.request import ProxyHandler, build_opener
import webbrowser


ROOT = Path(__file__).resolve().parent
HOST = "127.0.0.1"
API_PORT = 5018
WEB_PORT = 7357
CONFIG_PATH = "/suvddent-academic-config.json"
FIXTURE = ROOT / "fixture" / "DentalApi.SchoolFixture.dll"


class LocalFiles(SimpleHTTPRequestHandler):
    # Do not rely on host MIME tables: Windows can register .js as text/plain,
    # which Chromium rejects when CanvasKit loads it as an ES module.
    extensions_map = {
        **SimpleHTTPRequestHandler.extensions_map,
        ".js": "text/javascript",
        ".mjs": "text/javascript",
        ".wasm": "application/wasm",
    }

    def __init__(self, *args, api_port=API_PORT, web_port=WEB_PORT, **kwargs):
        self.academic_config = json.dumps({"apiPort": api_port, "webPort": web_port}).encode("ascii")
        self.web_port = web_port
        super().__init__(*args, **kwargs)

    def send_head(self):
        if self.path.partition("?")[0] != CONFIG_PATH:
            return super().send_head()
        if self.headers.get("Host", "").lower() not in {
            f"{HOST}:{self.web_port}", f"localhost:{self.web_port}",
        }:
            self.send_error(400)
            return None
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(self.academic_config)))
        self.end_headers()
        return io.BytesIO(self.academic_config)

    def list_directory(self, path):
        self.send_error(404)
        return None

    def end_headers(self):
        self.send_header("Cache-Control", "no-store")
        super().end_headers()


class LoopbackWebServer(ThreadingHTTPServer):
    # Windows SO_REUSEADDR can allow another socket to take over an existing
    # listener. Keep POSIX restart behavior, but explicitly claim Windows ports.
    allow_reuse_address = os.name != "nt"
    allow_reuse_port = False

    def server_bind(self):
        if os.name == "nt":
            self.socket.setsockopt(socket.SOL_SOCKET, socket.SO_EXCLUSIVEADDRUSE, 1)
        super().server_bind()


def strict_port(value):
    if not re.fullmatch(r"[0-9]{1,5}", value) or not 1024 <= int(value) <= 65535:
        raise argparse.ArgumentTypeError("Порт 1024–65535 хоорондох бүхэл тоо байх ёстой.")
    return int(value)


def windows_tool(name, *arguments):
    system_root = Path(os.environ.get("SystemRoot", r"C:\Windows"))
    if not system_root.is_absolute():
        return ""
    executable = system_root / "System32" / (name + ".exe")
    try:
        result = subprocess.run([str(executable), *arguments], capture_output=True, text=True,
                                errors="replace", timeout=3, check=False)
        return result.stdout if result.returncode == 0 else ""
    except (OSError, subprocess.TimeoutExpired):
        return ""


def listening_pids(netstat, port):
    owners = set()
    for row in netstat.splitlines():
        parts = row.split()
        if len(parts) != 5 or parts[0].upper() != "TCP":
            continue
        local, remote, pid = parts[1], parts[2], parts[-1]
        host, _, raw_port = local.rpartition(":")
        # A passive TCP listener has no peer/foreign port. This avoids
        # depending on the localized LISTENING label or counting TIME_WAIT.
        if (raw_port == str(port) and remote in ("0.0.0.0:0", "[::]:0")
                and host.lower() in ("127.0.0.1", "0.0.0.0", "[::]", "[::ffff:127.0.0.1]")
                and re.fullmatch(r"[0-9]{1,10}", pid) and int(pid) > 0):
            owners.add(int(pid))
    return sorted(owners)


def windows_port_owners(port):
    if os.name != "nt":
        return ""
    owners = []
    for pid in listening_pids(windows_tool("netstat", "-ano"), port)[:3]:
        name = ""
        rows = csv.reader(windows_tool("tasklist", "/FO", "CSV", "/NH", "/FI", f"PID eq {pid}").splitlines())
        for row in rows:
            if len(row) >= 2 and row[1].strip() == str(pid):
                image = row[0].strip()
                if re.fullmatch(r"[A-Za-z0-9_. ()+-]{1,64}", image):
                    name = image
                break
        owners.append(f"PID {pid}" + (f" ({name})" if name else ""))
    return " Илэрсэн сонсогч: " + ", ".join(owners) + "." if owners else ""


def busy_port_error(which, port, owners=None):
    other = "--web-port 7360" if which == "Web" else "--api-port 5021"
    return RuntimeError(
        f"[PORT_IN_USE] {which} порт {port}-ыг өөр програм ашиглаж байна."
        f"{windows_port_owners(port) if owners is None else owners} Тэр програмыг автоматаар хаахгүй. "
        f"Өөр сул порт сонгоно уу. Жишээ: START_WINDOWS.cmd {other}"
    )


@contextmanager
def instance_lock():
    if os.name == "nt":
        private_root = Path(os.environ.get("LOCALAPPDATA") or Path.home() / "AppData" / "Local")
        directory = private_root / "SuvdDentAcademic"
    else:
        directory = Path(tempfile.gettempdir()) / f"suvddent-academic-{os.getuid()}"

    if not directory.is_absolute():
        raise RuntimeError("Академик багцын түгжээ хадгалах хэрэглэгчийн хавтас буруу байна.")
    try:
        directory.mkdir(mode=0o700, parents=os.name == "nt", exist_ok=True)
        info = directory.lstat()
        if (not stat.S_ISDIR(info.st_mode)
                or getattr(info, "st_file_attributes", 0) & getattr(stat, "FILE_ATTRIBUTE_REPARSE_POINT", 0)
                or (os.name != "nt" and (info.st_uid != os.getuid() or info.st_mode & 0o077))):
            raise RuntimeError("Академик багцын түгжээ хадгалах хэрэглэгчийн хавтас аюулгүй биш байна.")
        path = directory / "launcher.lock"
        if path.exists() or path.is_symlink():
            prior = path.lstat()
            if (not stat.S_ISREG(prior.st_mode)
                    or getattr(prior, "st_file_attributes", 0) & getattr(stat, "FILE_ATTRIBUTE_REPARSE_POINT", 0)):
                raise RuntimeError("Академик багцын түгжээний файл аюулгүй биш байна.")
        flags = os.O_RDWR | os.O_CREAT | getattr(os, "O_NOFOLLOW", 0) | getattr(os, "O_BINARY", 0)
        descriptor = os.open(path, flags, 0o600)
    except OSError as error:
        raise RuntimeError("Академик багцын түгжээ хадгалах хавтсыг нээж чадсангүй.") from error

    try:
        info = os.fstat(descriptor)
        if (not stat.S_ISREG(info.st_mode)
                or (os.name != "nt" and (info.st_uid != os.getuid() or info.st_mode & 0o077))):
            raise RuntimeError("Академик багцын түгжээний файл аюулгүй биш байна.")
        try:
            if os.name == "nt":
                import msvcrt
                msvcrt.locking(descriptor, msvcrt.LK_NBLCK, 1)
            else:
                import fcntl
                fcntl.flock(descriptor, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except OSError as error:
            if error.errno in (errno.EACCES, errno.EAGAIN, errno.EDEADLK):
                raise RuntimeError("[ALREADY_RUNNING] SuvdDent-ийн сургалтын багц энэ хэрэглэгчээр "
                                   "аль хэдийн ажиллаж байна. Өмнөх багцын цонх руу шилжих эсвэл "
                                   "тэнд Ctrl+C дараад дахин ажиллуулна уу.") from error
            raise RuntimeError("Академик багцын ганц хувилбарын түгжээг авч чадсангүй.") from error
        yield
    finally:
        # Closing the descriptor releases the OS lock even after a crash.
        # Do not unlink the file; another process may have opened it already.
        os.close(descriptor)


def demo_environment():
    blocked = (
        "ASPNETCORE_", "DOTNET_", "PG", "NEXORA_", "EMAIL", "JWT", "PLATFORMJWT",
        "DATABASE", "CONNECTIONSTRINGS", "URLS", "ALLOWEDHOSTS", "CORS", "FORWARDEDHEADERS",
        "NOTIFICATIONS", "APPOINTMENTEMAIL",
    )
    return {
        key: value for key, value in os.environ.items()
        if key.upper() in ("DOTNET_ROOT", "DOTNET_ROOT_X64", "DOTNET_ROOT_ARM64",
                           "PATH", "HOME", "USERPROFILE", "APPDATA", "LOCALAPPDATA")
        or not key.upper().startswith(blocked)
    }


def relay(child, ready, address_in_use, bind_denied):
    for line in child.stdout:
        print(line, end="", flush=True)
        if ("AddressInUseException" in line or "address already in use" in line.lower()
                or re.search(r"SocketException\s*\(10048\)", line)):
            address_in_use.set()
        if re.search(r"SocketException\s*\(10013\)", line):
            bind_denied.set()
        if line.strip() == "SUVDDENT ACADEMIC READY":
            ready.set()


def wait_for_api(child, ready, api_port, address_in_use, bind_denied, output_thread, check):
    opener = build_opener(ProxyHandler({}))
    end = time.monotonic() + 25
    while time.monotonic() < end and child.poll() is None:
        if not ready.wait(0.15):
            continue
        try:
            with opener.open(f"http://{HOST}:{api_port}/health", timeout=0.7) as response:
                if response.status == 200 and response.read(64).strip() == b"Healthy" and child.poll() is None:
                    return
        except (URLError, TimeoutError, OSError):
            time.sleep(0.15)
    exit_code = child.poll()
    if exit_code is not None:
        output_thread.join(timeout=1)
        if address_in_use.is_set():
            check("API port in use.")
            raise busy_port_error("API", api_port)
        if bind_denied.is_set():
            owners = windows_port_owners(api_port)
            if owners:
                check("API port in use.")
                raise busy_port_error("API", api_port, owners)
            raise RuntimeError(f"API порт {api_port}-ыг Windows нээхийг зөвшөөрсөнгүй (10013). "
                               "Эзэмшигч процесс олдоогүй тул өөр сул порт сонгоно уу.")
        raise RuntimeError(f"Сургалтын API эхлэхээс өмнө зогслоо (код {exit_code}). "
                           "Дээрх консолоос шалтгааныг шалгана уу.")
    raise RuntimeError("Сургалтын API хугацаандаа бэлэн болсонгүй. Дээрх консолоос алдааг шалгана уу.")


def run(no_browser, diagnostics=False, api_port=API_PORT, web_port=WEB_PORT):
    url = f"http://{HOST}:{web_port}/"
    def check(message):
        if diagnostics:
            print(f"Academic launcher check: {message}", flush=True)

    check("Python started; checking extracted files.")
    if not (ROOT / "web" / "index.html").is_file() or not FIXTURE.is_file():
        raise RuntimeError("ZIP багцыг бүхэлд нь задлаад START_WINDOWS.cmd-ийг ажиллуулна уу.")
    dotnet = shutil.which("dotnet")
    if not dotnet:
        raise RuntimeError(".NET 10 ASP.NET Core Runtime суулгаад START_WINDOWS.cmd-ийг дахин ажиллуулна уу.")
    try:
        runtimes = subprocess.run([dotnet, "--list-runtimes"], capture_output=True, text=True,
                                  errors="replace", timeout=10, env=demo_environment())
    except (OSError, subprocess.TimeoutExpired) as error:
        raise RuntimeError(".NET runtime шалгаж чадсангүй. dotnet --list-runtimes командыг ажиллуулна уу.") from error
    if runtimes.returncode != 0 or not re.search(r"^Microsoft\.AspNetCore\.App 10\.0\.[0-9]+ ",
                                                 runtimes.stdout, re.MULTILINE):
        raise RuntimeError(".NET 10 ASP.NET Core Runtime шаардлагатай. Зөвхөн .NET Runtime хангалтгүй.")
    check("ASP.NET Core Runtime found; checking local ports.")
    # On Windows a positive listener snapshot is a useful early diagnostic.
    # An empty/failed snapshot is not proof of availability; bind is still authoritative.
    if os.name == "nt":
        for kind, port in (("API", api_port), ("Web", web_port)):
            owners = windows_port_owners(port)
            if owners:
                check(f"{kind} port in use.")
                raise busy_port_error(kind, port, owners)
    handler = partial(LocalFiles, directory=ROOT / "web", api_port=api_port, web_port=web_port)
    try:
        server = LoopbackWebServer((HOST, web_port), handler)
    except OSError as error:
        codes = {error.errno, getattr(error, "winerror", None)}
        if codes & {errno.EADDRINUSE, 10048}:
            check("Web port in use.")
            raise busy_port_error("Web", web_port) from error
        if 10013 in codes:
            owners = windows_port_owners(web_port)
            if owners:
                check("Web port in use.")
                raise busy_port_error("Web", web_port, owners) from error
            raise RuntimeError(f"Web порт {web_port}-ыг Windows нээхийг зөвшөөрсөнгүй (10013). "
                               "Эзэмшигч процесс олдоогүй тул өөр сул порт сонгоно уу.") from error
        raise RuntimeError(f"Web порт {web_port}-ыг нээж чадсангүй (код {error.errno}).") from error
    with server:
        check("Local web port bound; starting the isolated API.")
        # Only the fixture's own Kestrel listener can produce the ready marker.
        # Do not infer that a Windows port is free from a timed socket probe.
        child = subprocess.Popen([dotnet, str(FIXTURE), "serve-memory",
                                  "--api-port", str(api_port), "--web-port", str(web_port)], cwd=FIXTURE.parent,
                                 env=demo_environment(), stdout=subprocess.PIPE,
                                 stderr=subprocess.STDOUT, text=True, encoding="utf-8", errors="replace")
        ready, address_in_use, bind_denied = Event(), Event(), Event()
        output_thread = Thread(target=relay, args=(child, ready, address_in_use, bind_denied), daemon=True)
        output_thread.start()
        try:
            wait_for_api(child, ready, api_port, address_in_use, bind_denied, output_thread, check)
            check("Isolated API health passed.")
            print(f"School demo: {url} (synthetic data only)", flush=True)
            if not no_browser:
                webbrowser.open(url)
            server.timeout = 0.3
            while child.poll() is None:
                server.handle_request()
            return child.returncode
        finally:
            if child.poll() is None:
                child.terminate()
                try:
                    child.wait(timeout=4)
                except subprocess.TimeoutExpired:
                    child.kill()
                    child.wait()


def main():
    if os.name == "nt":
        # Also covers direct Python invocation when redirected to a pipe.
        for stream in (sys.stdout, sys.stderr):
            if hasattr(stream, "reconfigure"):
                stream.reconfigure(encoding="utf-8", errors="backslashreplace")
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--no-browser", action="store_true")
    parser.add_argument("--diagnostics", action="store_true", help="Show safe startup stages.")
    parser.add_argument("--api-port", type=strict_port, default=API_PORT)
    parser.add_argument("--web-port", type=strict_port, default=WEB_PORT)
    args = parser.parse_args()
    if args.api_port == args.web_port:
        parser.error("API болон Web порт өөр өөр байх ёстой.")
    try:
        with instance_lock():
            return run(args.no_browser, args.diagnostics, args.api_port, args.web_port)
    except KeyboardInterrupt:
        return 0
    except (RuntimeError, OSError) as error:
        print(f"School demo stopped: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
