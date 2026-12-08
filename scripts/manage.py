#!/usr/bin/env python3
"""Install, explicitly activate, and restore Horizon's user-local integration,
set the lock screen wallpaper, and stage, install and restore the SDDM login
window (the last two as root)."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import time

ROOT = Path(__file__).resolve().parents[1]
HOME = Path.home()
DATA = Path(os.environ.get("XDG_DATA_HOME", HOME / ".local/share"))
CONFIG = Path(os.environ.get("XDG_CONFIG_HOME", HOME / ".config"))
STATE = Path(os.environ.get("XDG_STATE_HOME", HOME / ".local/state")) / "horizon-lock"
SHELL = DATA / "plasma/shells/org.rtx.horizon"
PLUGIN = HOME / ".local/lib/qt6/plugins/kwin/effects/plugins/horizonlock.so"
RECORD = STATE / "activation.json"
MANIFEST = STATE / "installed.json"
QDBUS = "/usr/lib/qt6/bin/qdbus"
# The loaded effect selects Horizon's shell package for the lock screen greeter
# alone. Never set plasmashellrc's ShellPackage: plasmashell reads it as well and
# would switch the desktop shell and its layout.
ENTRIES = [("kwinrc", "Plugins", "horizonlockEnabled", "true")]
# KDE's lock screen wallpaper setting, which the greeter and the transition show.
WALLPAPERS = DATA / "horizon-lock"
WALLPAPER_GROUPS = ["--group", "Greeter", "--group", "Wallpaper", "--group", "org.kde.image", "--group", "General"]
# The SDDM login window: staged in the build, installed system-wide by root,
# and selected by a drop-in that sorts after the distribution's and KDE's.
SDDM_THEMES = Path("/usr/share/sddm/themes")
SDDM_THEME = SDDM_THEMES / "horizon"
SDDM_DROPIN = Path("/etc/sddm.conf.d/zz-horizon.conf")
IMAGE_TYPES = {".avif", ".bmp", ".gif", ".heic", ".heif", ".jpeg", ".jpg", ".jxl", ".png", ".svg", ".svgz", ".tif", ".tiff", ".webp"}


def run(*args):
    return subprocess.run(list(map(str, args)), text=True, capture_output=True, check=True, timeout=15).stdout.strip()


def bus(method, *args):
    return run(QDBUS, "org.kde.KWin", "/Effects", method, *args)


def loaded():
    return "horizonlock" in bus("org.freedesktop.DBus.Properties.Get", "org.kde.kwin.Effects", "loadedEffects").splitlines()


def effect_current():
    """Whether the loaded effect is the installed file. KWin never unloads an
    effect's code, so a reinstalled effect runs only in a new session."""
    try:
        inode = run(QDBUS, "org.kde.KWin", "/HorizonLock", "org.freedesktop.DBus.Properties.Get",
                    "org.kde.HorizonLock", "libraryInode")
    except subprocess.SubprocessError:
        return False  # Builds before 0.3 lack the property.
    return inode.isdigit() and PLUGIN.exists() and int(inode) == PLUGIN.stat().st_ino


def save_json(path, data):
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(mode="w", dir=path.parent, delete=False) as stream:
        temporary = Path(stream.name)
        json.dump(data, stream, indent=2)
        stream.write("\n")
    temporary.replace(path)


def read_entry(file, group, key):
    """Distinguish an absent user override from a value inherited elsewhere."""
    path = CONFIG / file
    section = ""
    exists = False
    if path.exists():
        for raw in path.read_text().splitlines():
            line = raw.strip()
            if line.startswith("["):
                section = line
            elif section in (f"[{group}]", f"[{group}][$i]") and "=" in line:
                candidate = line.split("=", 1)[0].strip()
                if candidate == key or candidate.startswith(key + "["):
                    if section.endswith("[$i]") or candidate != key:
                        raise RuntimeError(f"Cannot automatically edit flagged KConfig entry: {file}/{group}/{key}")
                    exists = True
    if not exists:
        return None
    return run("kreadconfig6", "--file", path, "--group", group, "--key", key)


def write_entry(file, group, key, value):
    args = ["kwriteconfig6", "--file", CONFIG / file, "--group", group, "--key", key]
    run(*args, "--delete") if value is None else run(*args, value)
    if read_entry(file, group, key) != value:
        raise RuntimeError(f"KConfig did not update {file}/{group}/{key}")


def lock_wallpaper():
    """The lock screen image, or the wallpaper plugin in parentheses if it is not an image."""
    path = CONFIG / "kscreenlockerrc"
    plugin = run("kreadconfig6", "--file", path, "--group", "Greeter", "--key", "WallpaperPlugin", "--default", "org.kde.image")
    if plugin != "org.kde.image":
        return f"({plugin})"
    return run("kreadconfig6", "--file", path, *WALLPAPER_GROUPS, "--key", "Image") or None


def set_wallpaper(image):
    source = Path(image).expanduser().resolve()
    if not source.is_file():
        raise RuntimeError(f"Not a file: {source}")
    if source.suffix.lower() not in IMAGE_TYPES:
        raise RuntimeError(f"Not a supported image type: {source.name}")
    # Keep a copy, so the lock screen does not depend on removable or network storage.
    with source.open("rb") as stream:
        digest = hashlib.file_digest(stream, "sha256").hexdigest()[:16]
    WALLPAPERS.mkdir(parents=True, exist_ok=True)
    target = WALLPAPERS / f"wallpaper-{digest}{source.suffix.lower()}"
    if not target.exists():
        with tempfile.NamedTemporaryFile(dir=WALLPAPERS, prefix=".wallpaper-", delete=False) as stream:
            temporary = Path(stream.name)
        try:
            shutil.copyfile(source, temporary)
            temporary.chmod(0o644)
            temporary.replace(target)
        except BaseException:
            temporary.unlink(missing_ok=True)
            raise
    path = CONFIG / "kscreenlockerrc"
    run("kwriteconfig6", "--file", path, "--group", "Greeter", "--key", "WallpaperPlugin", "org.kde.image")
    for key in ("Image", "PreviewImage"):
        run("kwriteconfig6", "--file", path, *WALLPAPER_GROUPS, "--key", key, target.as_uri())
    if lock_wallpaper() != target.as_uri():
        raise RuntimeError("KConfig did not update the lock screen wallpaper")
    for previous in WALLPAPERS.glob("wallpaper-*"):
        if previous != target:
            previous.unlink()
    print(f"Lock screen wallpaper: {target}\nThe next lock shows it. System Settings > Screen Locking > Appearance edits the same setting.")


def install(build, shell_only=False):
    sources = [(build / "shell", SHELL)]
    if not shell_only:
        sources.append((build / "plugins/kwin/effects/plugins/horizonlock.so", PLUGIN))
    metadata = json.loads((build / "horizon-build.json").read_text())
    for source, _ in sources:
        if not source.exists():
            raise RuntimeError(f"Build first; missing {source}")
    for shader in ("horizon.frag.qsb", "glass.frag.qsb", "glass-text.frag.qsb", "glass-field.frag.qsb", "glass-shadow.frag.qsb",
                   "glass-capsule.frag.qsb", "vibrant-pill.frag.qsb", "vibrant-text.frag.qsb",
                   "glass-disc.frag.qsb", "squircle-fill.frag.qsb", "plus-lighter.frag.qsb"):
        if not (build / "shell/contents/lockscreen" / shader).is_file():
            raise RuntimeError("The greeter's compiled shaders are missing; build horizon-shell first")
    if not shell_only and PLUGIN.exists() and loaded():
        raise RuntimeError("Restore first: the loaded native plugin cannot be replaced; "
                           "install --shell-only updates the greeter alone")
    backup = STATE / ("install-backup-" + str(time.time_ns()))
    for source, destination in sources:
        destination.parent.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(prefix=".horizon-stage-", dir=destination.parent) as directory:
            staged = Path(directory) / destination.name
            if source.is_dir():
                shutil.copytree(source, staged)
            else:
                shutil.copy2(source, staged)
            if destination.exists():
                backup.mkdir(mode=0o700, parents=True, exist_ok=True)
                shutil.move(str(destination), str(backup / destination.name))
            staged.replace(destination)
    save_json(MANIFEST, metadata | {"shell": str(SHELL), "plugin": str(PLUGIN)})
    if shell_only:
        print(f"Installed the Horizon {metadata['version']} greeter; the next lock shows it.\n{SHELL}")
    else:
        print(f"Installed Horizon {metadata['version']} for KWin {metadata['kwin']} without activating it.\n{SHELL}\n{PLUGIN}")
    if backup.exists():
        print(f"Previous Horizon files: {backup}")


def restore():
    if not RECORD.exists():
        print("No Horizon activation to restore.")
        return
    record = json.loads(RECORD.read_text())
    conflicts = []
    for entry in record["entries"]:
        key_args = [entry[name] for name in ("file", "group", "key")]
        current = read_entry(*key_args)
        if current == entry["applied"]:
            write_entry(*key_args, entry["before"])
        elif current != entry["before"]:
            conflicts.append("/".join(key_args))
    if not record["was_loaded"]:
        try:
            if loaded():
                bus("org.kde.kwin.Effects.unloadEffect", "horizonlock")
                if loaded():
                    raise RuntimeError("KWin did not unload horizonlock")
        except subprocess.SubprocessError as error:
            print(f"Saved configuration restored; KWin unavailable for unload: {error}")
            print("Horizon will be disabled at the next login. The activation record is retained.")
            return
    if conflicts:
        raise RuntimeError("Preserved settings changed after activation; activation record retained: " + ", ".join(conflicts))
    RECORD.unlink()
    print("Previous lock screen and effect settings restored. Horizon files remain installed but inactive.")


def activate():
    if RECORD.exists():
        raise RuntimeError("An activation record already exists; use status or restore first")
    metadata = json.loads(MANIFEST.read_text())
    if not SHELL.is_dir() or not PLUGIN.is_file():
        raise RuntimeError("Run install first")
    support = run(QDBUS, "org.kde.KWin", "/KWin", "org.kde.KWin.supportInformation")
    version = re.search(r"^KWin version: (\S+)", support, re.MULTILINE)
    if not version or version.group(1) != metadata["kwin"]:
        raise RuntimeError("KWin version differs from the installed build; rebuild and reinstall first")
    if run(QDBUS, "org.freedesktop.ScreenSaver", "/ScreenSaver", "org.freedesktop.ScreenSaver.GetActive") != "false":
        raise RuntimeError("Activate only from an unlocked session")
    shell = read_entry("plasmashellrc", "Shell", "ShellPackage")
    if shell is not None:
        raise RuntimeError(f"plasmashellrc selects the shell package '{shell}' for the desktop and the lock screen alike; "
                           "Horizon can change only the lock screen's while that is unset")
    record = {"was_loaded": loaded(), "entries": [
        {"file": file, "group": group, "key": key, "before": read_entry(file, group, key), "applied": value}
        for file, group, key, value in ENTRIES]}
    # Persist before loading native code so restoration remains possible after a crash.
    save_json(RECORD, record)
    try:
        if not record["was_loaded"]:
            if bus("org.kde.kwin.Effects.loadEffect", "horizonlock") != "true":
                raise RuntimeError("KWin could not load Horizon; check its Qt plugin search path")
        for file, group, key, value in ENTRIES:
            write_entry(file, group, key, value)
    except Exception:
        restore()
        raise
    print("Horizon is active for the next lock. No lock was triggered, and the desktop shell is unchanged.\n"
          "Restore with: python3 scripts/manage.py restore")
    if not effect_current():
        print("KWin still runs an earlier Horizon effect: it never unloads an effect's code. Log out and back in "
              "for the current lock screen and transition.")


def status():
    try:
        active = loaded()
    except subprocess.SubprocessError:
        active = "KWin unavailable"
    print(json.dumps({"shell_installed": SHELL.is_dir(), "effect_installed": PLUGIN.is_file(),
                      "effect_loaded": active, "effect_current": effect_current() if active is True else None,
                      "activation_record": RECORD.exists(),
                      "desktop_shell_override": read_entry("plasmashellrc", "Shell", "ShellPackage"),
                      "effect_override": read_entry("kwinrc", "Plugins", "horizonlockEnabled"),
                      "lock_wallpaper": lock_wallpaper()}, indent=2))


def kvantum_theme():
    """The Kvantum theme's directory and name, as the desktop's menus use it."""
    selector = CONFIG / "Kvantum/kvantum.kvconfig"
    if not selector.exists():
        return None
    match = re.search(r"^theme=(.+)$", selector.read_text(), re.M)
    name = match.group(1).strip() if match else ""
    if not name or "/" in name or name.endswith("#"):
        return None
    style = run("kreadconfig6", "--file", CONFIG / "kdeglobals", "--group", "KDE", "--key", "widgetStyle").lower()
    for candidate in ([name + "Dark"] if style == "kvantum-dark" else []) + [name]:
        for root in (CONFIG / "Kvantum", Path("/usr/share/Kvantum")):
            if (root / candidate / f"{candidate}.kvconfig").is_file():
                return root / candidate, candidate
    return None


def stage_sddm(build):
    """Copy the lock screen wallpaper, the Kvantum menu style and the menu font
    beside the built SDDM theme: SDDM runs as its own user and cannot read
    them from this home directory."""
    theme = build / "sddm/horizon"
    if not (theme / "Main.qml").is_file():
        raise RuntimeError(f"Build first; missing {theme}")
    for stale in [*theme.glob("wallpaper.*"), theme / "config"]:
        if stale.is_dir():
            shutil.rmtree(stale)
        elif stale.exists():
            stale.unlink()
    wallpaper = lock_wallpaper() or ""
    background = ""
    path = Path(wallpaper.removeprefix("file://"))
    if wallpaper.startswith(("file://", "/")) and path.suffix.lower() in IMAGE_TYPES and path.is_file():
        background = "wallpaper" + path.suffix.lower()
        shutil.copyfile(path, theme / background)
    conf = theme / "theme.conf"
    conf.write_text(re.sub(r"^background=.*$", f"background={background}", conf.read_text(), flags=re.M))
    config = theme / "config"
    found = kvantum_theme()
    if found:
        directory, name = found
        (config / "Kvantum" / name).mkdir(parents=True)
        (config / "Kvantum/kvantum.kvconfig").write_text(f"[General]\ntheme={name}\n")
        shutil.copyfile(directory / f"{name}.kvconfig", config / "Kvantum" / name / f"{name}.kvconfig")
    config.mkdir(exist_ok=True)
    font = run("kreadconfig6", "--file", CONFIG / "kdeglobals", "--group", "General", "--key", "menuFont")
    (config / "kdeglobals").write_text(f"[General]\nmenuFont={font}\n" if font else "")
    for item in [theme, *theme.rglob("*")]:
        item.chmod(0o755 if item.is_dir() else 0o644)
    print(f"Staged the Horizon login window: {theme}\n"
          f"Wallpaper: {background or '(none: the greeter draws its own)'}\n"
          f"Kvantum menus: {found[1] if found else '(none: Kvantum defaults)'}\n"
          f"Preview it in a window:  sddm-greeter-qt6 --test-mode --theme {theme}\n"
          f"Install it:              sudo python3 {Path(__file__).resolve()} sddm-install")


def require_root():
    if os.geteuid() != 0:
        raise RuntimeError("Run this as root (sudo): it writes /usr/share/sddm/themes and /etc/sddm.conf.d")


def install_sddm(build):
    require_root()
    theme = build / "sddm/horizon"
    if not (theme / "Main.qml").is_file() or not (theme / "config").is_dir():
        raise RuntimeError(f"Stage first, as yourself: python3 {Path(__file__).resolve()} sddm")
    with tempfile.TemporaryDirectory(prefix=".horizon-stage-", dir=SDDM_THEMES) as directory:
        staged = Path(directory) / "horizon"
        shutil.copytree(theme, staged)
        for item in [staged, *staged.rglob("*")]:
            os.chown(item, 0, 0)
            item.chmod(0o755 if item.is_dir() else 0o644)
        if SDDM_THEME.exists():
            shutil.rmtree(SDDM_THEME)
        staged.replace(SDDM_THEME)
    SDDM_DROPIN.parent.mkdir(parents=True, exist_ok=True)
    SDDM_DROPIN.write_text("# Written by Horizon (scripts/manage.py sddm-install); sddm-restore removes it.\n"
                           "[Theme]\nCurrent=horizon\n")
    SDDM_DROPIN.chmod(0o644)
    print(f"Installed {SDDM_THEME} and selected it in {SDDM_DROPIN}.\n"
          "SDDM shows it at the next login window: Login Window... on the lock screen, or after logging out.")


def restore_sddm():
    require_root()
    removed = [str(path) for path in (SDDM_DROPIN, SDDM_THEME) if path.exists()]
    SDDM_DROPIN.unlink(missing_ok=True)
    if SDDM_THEME.exists():
        shutil.rmtree(SDDM_THEME)
    print("Removed " + ", ".join(removed) + ". SDDM uses its configured theme again." if removed else "Horizon's login window is not installed.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=("install", "status", "activate", "restore", "wallpaper",
                                           "sddm", "sddm-install", "sddm-restore"))
    parser.add_argument("image", nargs="?", help="wallpaper: the image to show; omit it to print the current one")
    parser.add_argument("--build", type=Path, default=ROOT / "build")
    parser.add_argument("--shell-only", action="store_true",
                        help="install: the greeter alone, leaving the loaded KWin effect in place")
    args = parser.parse_args()
    if args.image and args.action != "wallpaper":
        parser.error("only the wallpaper action takes an image")
    try:
        if args.action == "install":
            install(args.build.resolve(), args.shell_only)
        elif args.action == "sddm":
            stage_sddm(args.build.resolve())
        elif args.action == "sddm-install":
            install_sddm(args.build.resolve())
        elif args.action == "sddm-restore":
            restore_sddm()
        elif args.action == "wallpaper":
            set_wallpaper(args.image) if args.image else print(lock_wallpaper() or "(Plasma's default wallpaper)")
        else:
            {"status": status, "activate": activate, "restore": restore}[args.action]()
    except (OSError, ValueError, RuntimeError, subprocess.SubprocessError) as error:
        parser.exit(1, f"Horizon: {error}\n")


if __name__ == "__main__":
    main()
