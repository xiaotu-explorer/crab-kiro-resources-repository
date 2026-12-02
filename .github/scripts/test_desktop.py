"""Export the game and exercise the extracted Release binary on its native OS."""
import hashlib
import os
from pathlib import Path
import platform
import re
import shutil
import subprocess
import sys
import tempfile
from urllib.request import urlopen
from zipfile import ZipFile, ZIP_DEFLATED

ROOT = Path(__file__).resolve().parents[2]
PROJECT = ROOT / "CrabKiro"
VERSION = re.search(r'(?m)^config/version="([^"]+)"', (PROJECT / "project.godot").read_text(encoding="utf-8")).group(1)
ENGINE = "4.5.1-stable"
MAC = sys.platform == "darwin"
SUITES = [
    ("first_shift", []), ("first_shift", ["--", "--mouse"]),
    ("chapter_one", []), ("buffs", []), ("m5_integration", []),
    ("motion", []), ("soak", []),
]
FILES = {
    "macos.universal.zip": "65c27959d02aaacfc131ec7ecb90179ba8045200cb02982bf2be96d117010b8a",
    "win64.exe.zip": "defccc78669e644861b4247626b01ae362cd9f23975edf19c8bfd2eb1f6a1783",
    "export_templates.tpz": "1998af37f1387684e2c211cdb483daf492fc64dc6b12096bddcdca25b6910c86",
}


def download(directory, suffix):
    name = f"Godot_v{ENGINE}_{suffix}"
    path = directory / name
    url = f"https://github.com/godotengine/godot-builds/releases/download/{ENGINE}/{name}"
    with urlopen(url, timeout=120) as response, path.open("wb") as out:
        shutil.copyfileobj(response, out)
    with path.open("rb") as source:
        assert hashlib.file_digest(source, "sha256").hexdigest() == FILES[suffix], name
    return path


def run(binary, *args, cwd=PROJECT, expect=None, record=None):
    with tempfile.TemporaryDirectory() as temp:
        log = Path(temp) / "godot.log"
        result = subprocess.run([str(binary), "--log-file", str(log), *map(str, args)],
                                cwd=cwd, timeout=300, stdout=subprocess.PIPE,
                                stderr=subprocess.STDOUT)
        output = result.stdout.decode("utf-8", "replace")
        if log.exists():
            output += "\n" + log.read_text(encoding="utf-8", errors="replace")
    print(output, flush=True)
    if record is not None:
        record.write_text(output, encoding="utf-8")
    bad = ("SCRIPT ERROR:", "FAIL:", "Failed loading resource:", "Unable to open file: res://", "ObjectDB instances leaked at exit", "resources still in use at exit")
    if result.returncode or any(marker in output for marker in bad) or (expect and expect not in output):
        raise RuntimeError(f"{binary.name} failed with {result.returncode}")


def check_build(work):
    out = ROOT / "dist"
    out.mkdir(exist_ok=True)
    logs = out / "logs"
    logs.mkdir(exist_ok=True)
    editor_archive = download(work, "macos.universal.zip" if MAC else "win64.exe.zip")
    if MAC:
        subprocess.run(["ditto", "-xk", editor_archive, work], check=True)
        editor = next(work.glob("*.app/Contents/MacOS/Godot"))
        data = Path.home() / "Library/Application Support/Godot"
        template = "macos.zip"
    else:
        with ZipFile(editor_archive) as z:
            z.extractall(work)
        editor = next(work.glob("*_console.exe"))
        data = Path(os.environ["APPDATA"]) / "Godot"
        template = "windows_release_x86_64.exe"
    templates = data / "export_templates/4.5.1.stable"
    templates.mkdir(parents=True, exist_ok=True)
    with ZipFile(download(work, "export_templates.tpz")) as z:
        for name in (template, "version.txt"):
            with z.open("templates/" + name) as source, (templates / name).open("wb") as target:
                shutil.copyfileobj(source, target)
    run(editor, "--headless", "--import", record=logs / "import.log")
    # Source and exported-binary checks are distinct evidence.
    for suite, extra in SUITES:
        label = suite + ("-mouse" if extra else "")
        run(editor, "--headless", "--script", "res://tests/" + suite + ".gd", *extra,
            expect="checks, 0 failures", record=logs / ("source-" + label + ".log"))
    extracted = work / "cold-start"
    extracted.mkdir()
    if MAC:
        zip_path = work / "敢蟹有你.zip"
        run(editor, "--headless", "--export-release", "macOS", zip_path, record=logs / "export.log")
        archive = out / f"CrabKiro-{VERSION}-macOS.zip"
        zip_path.replace(archive)
        subprocess.run(["ditto", "-xk", archive, extracted], check=True)
        app = next(extracted.glob("*.app"))
        subprocess.run(["codesign", "--verify", "--deep", "--strict", app], check=True)
        binary = next((app / "Contents/MacOS").iterdir())
    else:
        exe = work / "CrabKiro.exe"
        run(editor, "--headless", "--export-release", "Windows Desktop", exe, record=logs / "export.log")
        archive = out / f"CrabKiro-{VERSION}-Windows-x64.zip"
        with ZipFile(archive, "w", ZIP_DEFLATED) as z:
            z.write(exe, exe.name)
        with ZipFile(archive) as z:
            z.extractall(extracted)
        binary = extracted / exe.name
    print(f"Native cold start: {platform.platform()} {platform.machine()}", flush=True)
    run(binary, "--headless", "--quit-after", "4", cwd=extracted, expect="Godot Engine", record=logs / "native-cold-start.log")
    for suite, extra in SUITES:
        script = work / f"{suite}.gd"
        shutil.copyfile(PROJECT / "tests" / script.name, script)
        label = suite + ("-mouse" if extra else "")
        run(binary, "--headless", "--script", script, *extra, cwd=extracted,
            expect="checks, 0 failures", record=logs / ("native-" + label + ".log"))
    with archive.open("rb") as file:
        digest = hashlib.file_digest(file, "sha256").hexdigest()
    (out / (archive.name + ".sha256")).write_text(f"{digest}  {archive.name}\n", encoding="ascii")
    (logs / "platform.txt").write_text(f"{platform.platform()} {platform.machine()}\n", encoding="utf-8")
    print(archive.name, archive.stat().st_size, digest)


if __name__ == "__main__":
    if sys.platform not in ("darwin", "win32"):
        raise SystemExit("Run on macOS or Windows.")
    with tempfile.TemporaryDirectory() as tmp:
        check_build(Path(tmp))
