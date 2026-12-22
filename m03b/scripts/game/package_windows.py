"""Build in a disposable workspace. Requires Python 3 and Godot 4.8 stable."""
from pathlib import Path
import hashlib
import json
import os
import shutil
import subprocess
import sys
import tempfile
import urllib.request
import zipfile

SOURCE = Path(__file__).resolve().parents[2]
VERSION = "4.8-stable"
PRESET = """[preset.0]
name="Windows Desktop"
platform="Windows Desktop"
runnable=true
export_filter="all_resources"
include_filter=""
exclude_filter=""
export_path="SPIN-ARENA.exe"
script_export_mode=2
[preset.0.options]
binary_format/architecture="x86_64"
binary_format/embed_pck=false
application/modify_resources=false
debug/export_console_wrapper=0
texture_format/s3tc_bptc=true
"""

# M6.8: the release build of the C++ contact solver (SpinNative) ships with
# the game. The editor that imports and exports the project loads the debug
# build, so it is staged too; the release export copies only the release DLL.
NATIVE = ("spin_native.gdextension", "spin_native.windows.template_release.x86_64.dll")
EDITOR_NATIVE = "spin_native.windows.template_debug.x86_64.dll"

def _skip(directory, names):
    skipped = set(shutil.ignore_patterns(
        ".godot", "override.cfg", "*.py", "*.md", "*.iss", "__pycache__", "*.log")(directory, names))
    if Path(directory).name == "bin":
        skipped |= {n for n in names if n not in NATIVE and n != EDITOR_NATIVE}
    return skipped

def stage(target):
    for name in (*NATIVE, EDITOR_NATIVE):
        if not (SOURCE / "bin" / name).is_file():
            raise FileNotFoundError("Missing m03b/bin/" + name)
    shutil.copytree(SOURCE, target, ignore=_skip)
    config = target / "project.godot"
    text = config.read_text(encoding="utf8")
    text = text.replace("SPIN ARENA M0.3-B Physics Tests", "SPIN ARENA")
    text = text.replace("scenes/tests/physics_test_runner.tscn", "scenes/game/battle.tscn")
    text = text.replace('3d/physics_engine="GodotPhysics3D"', "")
    jolt = (SOURCE / "jolt_override.cfg").read_text(encoding="utf8")
    text += "\n" + jolt.split("[physics]", 1)[1]
    if "scenes/game/battle.tscn" not in text or '3d/physics_engine="Jolt Physics"' not in text:
        raise ValueError("Check project entry point and Jolt settings")
    config.write_text(text, encoding="utf8")
    (target / "export_presets.cfg").write_text(PRESET, encoding="utf8")

def download_tools(work):
    base = "https://api.github.com/repos/godotengine/godot-builds/releases/tags/" + VERSION
    headers = {"User-Agent": "SPIN-ARENA-build"}
    if os.getenv("GH_TOKEN"):
        headers["Authorization"] = "Bearer " + os.environ.pop("GH_TOKEN")
    with urllib.request.urlopen(urllib.request.Request(base, headers=headers), timeout=60) as response:
        assets = {a["name"]: a for a in json.load(response)["assets"]}
    prefix = "Godot_v" + VERSION
    editor = prefix + "_win64.exe"
    for name, member, dest in [
        (editor + ".zip", editor, work / editor),
        (prefix + "_export_templates.tpz", "templates/windows_release_x86_64.exe", work / "release.exe"),
    ]:
        asset = assets[name]
        archive = work / name
        print("Downloading", name, flush=True)
        subprocess.run(["curl.exe", "-fL", "-sS", "--retry", "3", "-o", str(archive),
                        asset["browser_download_url"]], check=True)
        with archive.open("rb") as stream:
            digest = hashlib.file_digest(stream, "sha256").hexdigest()
        if asset.get("digest") != "sha256:" + digest:
            raise ValueError("Asset digest mismatch or missing for " + name)
        with zipfile.ZipFile(archive) as z, z.open(member) as src, dest.open("wb") as dst:
            shutil.copyfileobj(src, dst)
        archive.unlink()
    return work / editor

def build(work, output):
    editor = download_tools(work)
    project = work / "project"
    stage(project)
    with (project / "export_presets.cfg").open("a", encoding="utf8") as cfg:
        cfg.write('custom_template/release="' + (work / "release.exe").as_posix() + '"\n')
    output.mkdir(parents=True, exist_ok=False)
    exe = output / "SPIN-ARENA.exe"
    def run(program, args, label):
        log = work / (label + ".log")
        proc = subprocess.run([program, "--headless", "--log-file", log, *args],
                              cwd=program.parent, timeout=240)
        text = log.read_text(encoding="utf8", errors="replace") if log.exists() else ""
        print(label, text[-3000:], flush=True)
        proc.check_returncode()
        if not text or "SCRIPT ERROR:" in text or "ERROR:" in text:
            raise RuntimeError(label + " failed, check Godot log")
        return text
    run(editor, ["--path", project, "--import"], "import")
    run(editor, ["--path", project, "--export-release", "Windows Desktop", exe], "export")
    if not exe.is_file() or not exe.with_suffix(".pck").is_file():
        raise RuntimeError("Missing game files")
    run(exe, ["--quit-after", "30"], "menu")
    log = run(exe, ["--fixed-fps", "60", "--", "autoplay", "league", "battles=1"], "battle")
    if "battle seed=" not in log or "finite=true" not in log:
        raise RuntimeError("Packaged battle did not complete")
    if "contact solver C++" not in log:
        raise RuntimeError("Packaged game did not load the C++ contact solver")
    if not (output / NATIVE[1]).is_file():
        raise RuntimeError("Missing " + NATIVE[1] + " next to the game")
    if (output / EDITOR_NATIVE).exists():
        raise RuntimeError("The debug DLL must not ship with the game")
    for file in ["LICENSE.txt", "COPYRIGHT.txt"]:
        url = f"https://raw.githubusercontent.com/godotengine/godot/{VERSION}/{file}"
        urllib.request.urlretrieve(url, output / ("Godot-" + file))
    shutil.copyfile(Path(__file__).with_name("MANUAL.md"), output / "README.txt")
    shutil.copyfile(Path(__file__).with_name("CHANGELOG.md"), output / "CHANGELOG.txt")
    manifest = []
    for f in sorted(output.iterdir()):
        if f.is_file():
            manifest.append(hashlib.sha256(f.read_bytes()).hexdigest() + "  " + f.name)
    (output / "SHA256SUMS.txt").write_text("\n".join(manifest) + "\n", encoding="utf8")

if __name__ == "__main__":
    if sys.argv[1:2] == ["--stage"]:
        stage(Path(sys.argv[2]).resolve())
    else:
        with tempfile.TemporaryDirectory() as directory:
            build(Path(directory), Path.cwd() / "SPIN-ARENA-M8.4-Win64")
