#!/usr/bin/env python3
"""Produce a separate SuvdDent Windows functional-local HTTPS release."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import tempfile
import zipfile

ROOT = "SuvdDent_Functional"
TOOL = Path(__file__).resolve().parent
NO_DATA = {".db", ".db3", ".sqlite", ".sqlite3", ".pfx", ".p12", ".pem", ".key", ".env"}
NO_NAMES = {"secrets.json", ".git", "usersecrets", "backups"}
WEB_FILES = {"index.html", "flutter_bootstrap.js", "main.dart.js", "canvaskit/canvaskit.wasm"}
WEB_MARKER = b"SUVDDENT_FUNCTIONAL_LOCAL_HTTPS"


def collect(source, component):
    result = []
    for item in sorted(source.rglob("*")):
        relative = item.relative_to(source)
        name = relative.as_posix()
        if item.is_symlink():
            raise ValueError(f"Symlink is not permitted in {component}: {name}")
        if item.is_dir():
            continue
        if not item.is_file():
            raise ValueError(f"Unrecognized archive entry in {component}: {name}")
        lower = [part.lower() for part in relative.parts]
        if any(part in NO_NAMES for part in lower) or item.suffix.lower() in NO_DATA or lower[-1].endswith(("-shm", "-wal")):
            raise ValueError(f"Possible local data or credential file in {component}: {name}")
        if component == "runtime" and lower[0] == "wwwroot":
            continue  # Static payload comes only from the dedicated Flutter Web build.
        if component == "runtime" and (lower[-1].startswith("appsettings") or lower[-1] == "web.config"):
            continue  # Functional host builds its configuration internally or reads existing User Secrets.
        if item.suffix.lower() == ".pdb":
            continue
        if component == "web" and name == ".last_build_id":
            continue
        if any(part.startswith(".") for part in relative.parts):
            raise ValueError(f"Unexpected hidden path in {component}: {name}")
        result.append((item, name))
    return result


def required_framework(directory, name):
    dll = directory / (name + ".dll")
    deps = directory / (name + ".deps.json")
    config = directory / (name + ".runtimeconfig.json")
    if not all(p.is_file() and not p.is_symlink() for p in (dll, deps, config)):
        raise ValueError(f"Missing framework-dependent publish outputs for {name}.")
    runtime = json.loads(config.read_text(encoding="utf8"))["runtimeOptions"]
    frameworks = [runtime.get("framework") or {}, *runtime.get("frameworks", [])]
    if ("includedFrameworks" in runtime
            or not any(x.get("name") == "Microsoft.AspNetCore.App" and
                       str(x.get("version", "")).startswith("10.") for x in frameworks)):
        raise ValueError(f"{name} must be a framework-dependent .NET 10 ASP.NET Core application.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--web", type=Path, required=True)
    parser.add_argument("--runtime", type=Path, required=True)
    parser.add_argument("--launcher-runtime", type=Path, required=True)
    parser.add_argument("--revision", required=True)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument('--midnight-guide', action='store_true',
                        help='Include the source-controlled Midnight Windows guide.')
    args = parser.parse_args()
    if not re.fullmatch(r"[0-9a-f]{40}", args.revision):
        parser.error("--revision requires the exact, full source SHA.")
    if args.out.suffix.lower() != ".zip" or args.out.exists():
        parser.error("--out must be a fresh ZIP filename.")
    for directory in (args.web, args.runtime, args.launcher_runtime):
        if not directory.is_dir() or directory.is_symlink():
            parser.error("Each input must be a local build directory, not a symlink.")
    try:
        web = collect(args.web, "web")
        runtime = collect(args.runtime, "runtime")
        launcher = collect(args.launcher_runtime, "launcher")
        if not WEB_FILES.issubset(name for _, name in web):
            raise ValueError("Functional Flutter Web publish is incomplete.")
        if WEB_MARKER not in (args.web / "main.dart.js").read_bytes():
            raise ValueError("This was not built from lib/functional_main.dart.")
        bootstrap = (args.web / "flutter_bootstrap.js").read_text(encoding="utf8")
        if not re.search(r'"useLocalCanvasKit"\s*:\s*true', bootstrap):
            raise ValueError("Build Flutter with --no-web-resources-cdn.")
        required_framework(args.runtime, "DentalApi")
        required_framework(args.launcher_runtime, "SuvdDent.FunctionalLauncher")
        if "--functional-local".encode("utf-16le") not in (args.runtime / "DentalApi.dll").read_bytes():
            raise ValueError("This DentalApi build does not contain the functional-local entry point.")
    except (OSError, ValueError, KeyError) as error:
        parser.error(str(error))

    args.out.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="suvddent-package-", dir=args.out.parent) as staging:
        temporary = Path(staging) / "functional.zip"
        with zipfile.ZipFile(temporary, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=6) as package:
            package.writestr(f"{ROOT}/BUILD-METADATA.json", json.dumps({
                "revision": args.revision, "purpose": "functional-local-https"
            }, indent=2) + "\n")
            for name in ("START_FUNCTIONAL.cmd", "README_MN.txt"):
                package.write(TOOL / name, f"{ROOT}/{name}")
            if args.midnight_guide:
                guide = TOOL.parents[2] / "MIDNIGHT_WINDOWS_MN.md"
                package.write(guide, f"{ROOT}/MIDNIGHT_WINDOWS_MN.md")
            for base, files in (("runtime/wwwroot", web), ("runtime", runtime), ("launcher", launcher)):
                for item, relative in files:
                    package.write(item, f"{ROOT}/{base}/{relative}")
        with zipfile.ZipFile(temporary) as package:
            if package.testzip() is not None:
                raise RuntimeError("Generated package failed CRC verification.")
        if args.out.exists():
            raise FileExistsError("Output appeared while packaging.")
        temporary.replace(args.out)

    with args.out.open("rb") as artifact:
        digest = hashlib.sha256()
        for block in iter(lambda: artifact.read(2 ** 20), b""):
            digest.update(block)
    print(f"SHA-256 {digest.hexdigest()}  {args.out.name}")


if __name__ == "__main__":
    main()
