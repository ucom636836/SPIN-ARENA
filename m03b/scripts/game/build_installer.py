"""M8.2: build the Windows installer from a packaged game folder, and test it.

    python m03b/scripts/game/build_installer.py SPIN-ARENA-M8.2-Win64 [--fetch-inno] [--test]

The version comes from the folder name. The setup program goes to
SPIN-ARENA-M8.2-Setup next to it, with a SHA256SUMS.txt.

Inno Setup 7 compiles installer.iss. Set ISCC to its ISCC.exe, or pass
--fetch-inno to download the pinned release from GitHub, check its digest and
unpack it in portable mode (no registry entries, no shortcuts).

--test installs for the current user into a temporary folder, checks the
files, shortcuts and uninstall entry, runs the installed game, installs again
over it (an upgrade), uninstalls, and checks that the game is gone and the
saves are kept.
"""
from pathlib import Path
import hashlib
import os
import re
import subprocess
import sys
import tempfile
import time
import winreg

HERE = Path(__file__).resolve().parent
INNO = ("https://github.com/jrsoftware/issrc/releases/download/is-7_1_1/innosetup-7.1.1-x64.exe",
        "8a5a6711c3766a6e5fb74f280ba0e3551e719ce94538d901fdbd1f8f9920b3f0")
APP_ID = "{3986C7AB-AB5C-4CFF-B25D-0B49ACD6C9F6}_is1"
UNINSTALL_KEY = r"Software\Microsoft\Windows\CurrentVersion\Uninstall" + "\\" + APP_ID
GAME_FILES = ["SPIN-ARENA.exe", "SPIN-ARENA.pck", "spin_native.windows.template_release.x86_64.dll",
              "README.txt", "CHANGELOG.txt", "Godot-LICENSE.txt", "Godot-COPYRIGHT.txt"]


def sha256(path):
    with open(path, "rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def fetch_inno(work):
    setup = work / "innosetup.exe"
    print("Downloading Inno Setup", flush=True)
    subprocess.run(["curl.exe", "-fL", "-sS", "--retry", "3", "-o", str(setup), INNO[0]], check=True)
    if sha256(setup) != INNO[1]:
        raise ValueError("Inno Setup digest mismatch")
    target = work / "inno"
    subprocess.run([str(setup), "/VERYSILENT", "/SUPPRESSMSGBOXES", "/NORESTART", "/CURRENTUSER",
                    "/PORTABLE=1", "/DIR=" + str(target)], check=True, timeout=300)
    return target / "ISCC.exe"


def build(package, iscc):
    found = re.fullmatch(r"SPIN-ARENA-M(\d+\.\d+)-Win64", package.name)
    if not found:
        raise ValueError("Expected a folder named SPIN-ARENA-M<version>-Win64")
    version = found.group(1)
    for name in GAME_FILES:
        if not (package / name).is_file():
            raise FileNotFoundError("Missing " + name + " in " + str(package))
    name = "SPIN-ARENA-M" + version + "-Setup"
    output = package.parent / name
    output.mkdir(exist_ok=False)
    subprocess.run([str(iscc), "/Qp", "/DAppVersion=" + version, "/DSourceDir=" + str(package),
                    "/DOutputDir=" + str(output), "/DOutputName=" + name, str(HERE / "installer.iss")],
                   check=True, timeout=900)
    setup = output / (name + ".exe")
    if not setup.is_file():
        raise RuntimeError("Inno Setup did not write " + setup.name)
    (output / "SHA256SUMS.txt").write_text(sha256(setup) + "  " + setup.name + "\n", encoding="utf8")
    print("Built", setup, "%.1f MB" % (setup.stat().st_size / 1e6), flush=True)
    return setup, version


def folder(name):
    out = subprocess.run(["powershell", "-NoProfile", "-Command",
                          "[Environment]::GetFolderPath('" + name + "')"],
                         capture_output=True, text=True, check=True)
    return Path(out.stdout.strip())


def uninstall_entry():
    try:
        with winreg.OpenKey(winreg.HKEY_CURRENT_USER, UNINSTALL_KEY) as key:
            return {n: winreg.QueryValueEx(key, n)[0] for n in ["DisplayVersion", "InstallLocation", "DisplayName"]}
    except FileNotFoundError:
        return None


def saves(directory):
    if not directory.is_dir():
        return {}
    return {p.name: (p.stat().st_size, p.stat().st_mtime_ns) for p in directory.iterdir()
            if p.suffix in (".json", ".cfg", ".bin", ".txt")}


def test(setup, version, package):
    shortcuts = [folder("Programs") / "SPIN ARENA.lnk", folder("Programs") / "SPIN ARENA 操作手冊.lnk",
                 folder("DesktopDirectory") / "SPIN ARENA.lnk"]
    if uninstall_entry() or any(s.exists() for s in shortcuts):
        raise RuntimeError("SPIN ARENA is already installed for this user; uninstall it before testing")
    save_dir = Path(os.environ["APPDATA"]) / "Godot" / "app_userdata" / "SPIN ARENA"
    made_save_dir = not save_dir.exists()
    marker = save_dir / "installer_test_save.json"
    if made_save_dir:   # a clean machine: put a stand-in save there
        save_dir.mkdir(parents=True)
        marker.write_text("{}", encoding="utf8")
    before = saves(save_dir)
    with tempfile.TemporaryDirectory() as directory:
        work = Path(directory)
        target = work / "Program Files Test" / "SPIN ARENA"
        common = ["/VERYSILENT", "/SUPPRESSMSGBOXES", "/NORESTART", "/CURRENTUSER"]
        installed = False
        try:
            subprocess.run([str(setup), *common, "/DIR=" + str(target), "/TASKS=desktopicon",
                            "/LOG=" + str(work / "install.log")], check=True, timeout=300)
            installed = True
            for name in GAME_FILES:
                if sha256(target / name) != sha256(package / name):
                    raise RuntimeError("Installed " + name + " differs from the package")
            if (target / "SHA256SUMS.txt").exists() or not (target / "unins000.exe").is_file():
                raise RuntimeError("Unexpected installed files: " + str(sorted(p.name for p in target.iterdir())))
            for s in shortcuts:
                if not s.is_file():
                    raise RuntimeError("Missing shortcut " + str(s))
            entry = uninstall_entry()
            if not entry or entry["DisplayVersion"] != version or Path(entry["InstallLocation"]) != target:
                raise RuntimeError("Unexpected uninstall entry: " + str(entry))
            log = work / "game.log"
            subprocess.run([str(target / "SPIN-ARENA.exe"), "--headless", "--log-file", str(log),
                            "--fixed-fps", "60", "--", "autoplay", "league", "battles=1"],
                           cwd=target, timeout=240, check=True)
            text = log.read_text(encoding="utf8", errors="replace")
            print("installed game", text[-1500:], flush=True)
            if "battle seed=" not in text or "contact solver C++" not in text or "SCRIPT ERROR" in text:
                raise RuntimeError("The installed game did not run a battle with the C++ solver")
            # An upgrade: the same setup again, without /DIR, must reuse the folder.
            subprocess.run([str(setup), *common, "/LOG=" + str(work / "upgrade.log")], check=True, timeout=300)
            if Path(uninstall_entry()["InstallLocation"]) != target or not (target / "SPIN-ARENA.exe").is_file():
                raise RuntimeError("The upgrade did not reuse the installed folder")
        finally:
            if installed:
                subprocess.run([str(target / "unins000.exe"), *common[:3]], timeout=300)
                for _ in range(120):   # the uninstaller finishes from a copy of itself
                    if uninstall_entry() is None and not (target / "unins000.exe").exists():
                        break
                    time.sleep(1)
        left = sorted(p.name for p in target.iterdir()) if target.exists() else []
        if left or uninstall_entry() is not None or any(s.exists() for s in shortcuts):
            raise RuntimeError("Uninstall left files, shortcuts or its entry: " + str(left))
    after = saves(save_dir)
    if any(after.get(name) != stamp for name, stamp in before.items()):
        raise RuntimeError("Uninstall changed the saves")
    if made_save_dir:
        marker.unlink()
    print("INSTALLER TEST PASS M" + version, flush=True)


if __name__ == "__main__":
    args = sys.argv[1:]
    package = Path(args[0]).resolve()
    with tempfile.TemporaryDirectory() as directory:
        iscc = fetch_inno(Path(directory)) if "--fetch-inno" in args else Path(os.environ["ISCC"])
        setup, version = build(package, iscc)
    if "--test" in args:
        test(setup, version, package)
