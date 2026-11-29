"""Assemble a separate Mobile Windows Demo ZIP from Release build directories."""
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
parser.add_argument("--fixed", action="store_true", help="Write the emergency-fixed ZIP under its distinct filename.")
args = parser.parse_args()
here = Path(__file__).resolve().parent
repo = here.parents[1]
root_name = "SuvdDent_Mobile"
filename = "SuvdDent_Mobile_FIXED.zip" if args.fixed else "SuvdDent_Mobile.zip"
args.output.mkdir(parents=True, exist_ok=True)
if not (args.web / "main.dart.js").is_file() or not all(
    (args.runtime / name).is_file() for name in ("DentalApi.SchoolFixture.dll", "MvcTestingAppManifest.json")
):
    raise SystemExit("Missing release mobile web or isolated backend.")
def runtime_filter(path, names):
    if Path(path).name == "runtimes":
        return set(names) - {"win-x64", "win-arm64", "linux-x64"}
    return {name for name in names if name.endswith(".pdb") or
            (name.startswith("appsettings") and name.endswith(".json"))}
with tempfile.TemporaryDirectory(prefix="suvd-mobile-pack-", dir=args.output) as staging:
    root = Path(staging) / root_name
    shutil.copytree(args.web, root / "web", ignore=shutil.ignore_patterns("*.symbols", ".last_build_id", "flutter_service_worker.js"))
    shutil.copytree(repo / "mobile" / "pwa_web", root / "web", dirs_exist_ok=True)
    shutil.copytree(args.runtime, root / "runtime", ignore=runtime_filter)
    script_root = root / "scripts" / "mobile-demo"
    script_root.mkdir(parents=True)
    for name in ("gateway.mjs", "Start-Mobile.ps1", "START_MOBILE.cmd", "OwnedJob.cs", "write-qr.mjs"):
        shutil.copyfile(here / name, script_root / name)
    shutil.copytree(here / "vendor", script_root / "vendor")
    shutil.copyfile(here / "START_MOBILE.cmd", root / "START_MOBILE.cmd")
    shutil.copyfile(repo / "MOBILE_PWA_MN.md", root / "README_MN.md")
    paths = [p for p in sorted(root.rglob("*")) if p.is_file()]
    for p in paths:
        bad = (".sqlite", ".db", ".pfx", ".pem", ".key", "secrets.json", ".env")
        if p.is_symlink() or p.name.lower().endswith(bad):
            raise SystemExit("Unexpected private file or link in Mobile package.")
    archive = args.output / filename
    with zipfile.ZipFile(archive, "w", zipfile.ZIP_DEFLATED, compresslevel=6) as z:
        for p in paths:
            z.write(p, p.relative_to(root.parent).as_posix())
    with zipfile.ZipFile(archive) as z:
        assert z.testzip() is None and len({p.lower() for p in z.namelist()}) == len(z.namelist())
    with archive.open("rb") as binary:
        digest = hashlib.file_digest(binary, "sha256").hexdigest()
    (args.output / "SHA256SUMS.txt").write_text(f"{digest}  {filename}\n", encoding="ascii")
    print(f"{filename}: {archive.stat().st_size:,} bytes, SHA256 {digest}")
