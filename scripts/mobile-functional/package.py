"""Build an isolated SuvdDent Functional Mobile Windows package; never read local user configuration."""
import argparse
import hashlib
from pathlib import Path
import shutil
import tempfile
import zipfile

parser = argparse.ArgumentParser()
parser.add_argument("--web", type=Path, required=True)
parser.add_argument("--runtime", type=Path, required=True)
parser.add_argument("--output", type=Path, required=True)
args = parser.parse_args()
here = Path(__file__).resolve().parent
repo = here.parents[1]
shared = here.parent / "mobile-demo"
filename = "SuvdDent_Mobile_Functional_FINAL.zip"

if not all((args.runtime / name).is_file() for name in ("DentalApi.dll", "DentalApi.runtimeconfig.json", "DentalApi.deps.json")):
    raise SystemExit("Functional Mobile API publish output incomplete")
script_source = (args.web / "main.dart.js").read_bytes()
if b"SUVDDENT_MIDNIGHT_PUBLIC_EMAIL" not in script_source or b"SUVDDENT_MIDNIGHT_PUBLIC_SYNTHETIC" in script_source:
    raise SystemExit("Expected Functional Mobile Flutter entry, not the synthetic demo")
args.output.mkdir(parents=True, exist_ok=True)

def runtime_filter(path, names):
    if Path(path).name == "runtimes":
        return set(names) - {"win-x64", "win-arm64", "win-x86", "linux-x64"}
    return {name for name in names if name.endswith(".pdb") or name == "web.config" or name.startswith("appsettings")}

with tempfile.TemporaryDirectory(prefix="suvd-functional-mobile-pack-", dir=args.output) as staging:
    root = Path(staging) / "SuvdDent_Mobile_Functional"
    shutil.copytree(args.web, root / "web", ignore=shutil.ignore_patterns("*.symbols", ".last_build_id", "flutter_service_worker.js"))
    for assets in ("pwa_web", "pwa_email_web"):
        shutil.copytree(repo / "mobile" / assets, root / "web", dirs_exist_ok=True)
    shutil.copytree(args.runtime, root / "runtime", ignore=runtime_filter)
    script_root = root / "scripts" / "mobile-functional"
    script_root.mkdir(parents=True)
    for name in ("gateway.mjs", "OwnedJob.cs", "write-qr.mjs"):
        shutil.copyfile(shared / name, script_root / name)
    shutil.copytree(shared / "vendor", script_root / "vendor")
    shutil.copyfile(here / "Start-Mobile-Functional.ps1", script_root / "Start-Mobile-Functional.ps1")
    shutil.copyfile(here / "START_MOBILE_FUNCTIONAL.cmd", root / "START_MOBILE_FUNCTIONAL.cmd")
    shutil.copyfile(here / "README_MN.md", root / "README_MN.md")
    if not (root / "runtime" / "runtimes" / "win-x64" / "native" / "e_sqlite3.dll").is_file():
        raise SystemExit("Missing Windows x64 SQLite runtime")
    files = sorted(p for p in root.rglob("*") if p.is_file())
    protected = (".db", ".sqlite", ".sqlite3", "-wal", "-shm", ".pfx", ".pem", ".key", "secrets.json", ".env")
    if any(p.is_symlink() or p.name.lower().endswith(protected) for p in files):
        raise SystemExit("Unexpected private file or link in Functional Mobile output")
    archive = args.output / filename
    with zipfile.ZipFile(archive, "w", zipfile.ZIP_DEFLATED, compresslevel=6) as output:
        for p in files:
            output.write(p, p.relative_to(root.parent).as_posix())
    with zipfile.ZipFile(archive) as output:
        if output.testzip() or len({p.lower() for p in output.namelist()}) != len(files):
            raise SystemExit("Functional Mobile ZIP integrity failed")
    with archive.open("rb") as contents:
        digest = hashlib.file_digest(contents, "sha256").hexdigest()
    (args.output / "SHA256SUMS.txt").write_text(f"{digest}  {filename}\n", encoding="ascii")
    print(f"{filename}: {archive.stat().st_size:,} bytes, SHA-256 {digest}")
