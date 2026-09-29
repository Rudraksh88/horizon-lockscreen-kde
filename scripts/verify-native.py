#!/usr/bin/env python3
"""Run under dbus-run-session with GPU access. Never loads the host KWin."""
from pathlib import Path
import os
import subprocess
import tempfile
import time
import json
from PIL import Image, ImageChops

ROOT = Path(__file__).resolve().parents[1]
ARTIFACTS = ROOT / "captures/native"
ARTIFACTS.mkdir(parents=True, exist_ok=True)
QDBUS = "/usr/lib/qt6/bin/qdbus"


def wait_for(predicate, timeout=12):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if predicate():
            return
        time.sleep(0.08)
    raise AssertionError("Timed out waiting for nested compositor")


with tempfile.TemporaryDirectory(prefix="horizon-native-") as directory:
    sandbox = Path(directory)
    for name in ("config", "data", "cache", "runtime"):
        (sandbox / name).mkdir(mode=0o700)
    (sandbox / "config/kwinrc").write_text("[Plugins]\nhorizonlockEnabled=true\n[Compositing]\nAnimationSpeed=3\n")
    env = os.environ | {
        "XDG_CONFIG_HOME": str(sandbox / "config"),
        "XDG_CONFIG_DIRS": "/etc/xdg",
        "XDG_DATA_HOME": str(sandbox / "data"),
        "XDG_CACHE_HOME": str(sandbox / "cache"),
        "XDG_RUNTIME_DIR": str(sandbox / "runtime"),
        "QT_PLUGIN_PATH": str(ROOT / "build/plugins"),
        "QT_QPA_PLATFORM": "offscreen",
        "QT_FORCE_STDERR_LOGGING": "1",
        "KWIN_COMPOSE": "O2",
        "KWIN_OPENGL_INTERFACE": "egl",
        "HORIZON_LOCK_TEST_MODE": "1",
        "QT_LOGGING_RULES": "*.debug=false;horizon.lock.info=true;*.warning=true;*.critical=true",
    }
    env.pop("WAYLAND_DISPLAY", None)
    env.pop("DISPLAY", None)
    env.pop("LIBGL_ALWAYS_SOFTWARE", None)
    processes = []
    log = (ARTIFACTS / "kwin.log").open("w")

    def bus(path, method, *args):
        return subprocess.run([QDBUS, "org.kde.KWin", path, method, *map(str, args)],
                              env=env, capture_output=True, text=True, timeout=4)

    def property_value(name):
        result = bus("/HorizonLock", "org.freedesktop.DBus.Properties.Get", "org.kde.HorizonLock", name)
        return result.stdout.strip() if result.returncode == 0 else ""

    def capture(name, index=0):
        path = ARTIFACTS / f"{name}.png"
        old_time = path.stat().st_mtime_ns if path.exists() else 0
        result = bus("/HorizonLock", "org.kde.HorizonLock.captureOutputFrame", path, index)
        assert result.stdout.strip() == "true", result.stderr
        wait_for(lambda: path.exists() and path.stat().st_mtime_ns > old_time)

    try:
        processes.append(subprocess.Popen([
            "kwin_wayland", "--virtual", "--width", "1280", "--height", "800", "--output-count", "2",
            "--socket", "horizon-test", "--no-lockscreen", "--no-global-shortcuts", "--no-kactivities"
        ], env=env, stdout=log, stderr=subprocess.STDOUT))
        wait_for(lambda: bus("/Effects", "org.freedesktop.DBus.Properties.Get", "org.kde.kwin.Effects", "listOfEffects").returncode == 0)
        (ARTIFACTS / "support.txt").write_text(bus("/KWin", "org.kde.KWin.supportInformation").stdout)
        loaded = bus("/Effects", "org.kde.kwin.Effects.loadEffect", "horizonlock")
        log.write("Load request: " + loaded.stdout + loaded.stderr)
        log.flush()
        wait_for(lambda: property_value("phase") == "idle")
        client_env = env | {"WAYLAND_DISPLAY": "horizon-test", "QT_QPA_PLATFORM": "wayland"}
        subprocess.run(["dbus-update-activation-environment", "XDG_RUNTIME_DIR", "XDG_CONFIG_HOME", "XDG_DATA_HOME", "XDG_CACHE_HOME", "WAYLAND_DISPLAY", "QT_QPA_PLATFORM"], env=client_env, check=True, capture_output=True)
        processes.append(subprocess.Popen(["/usr/lib/qt6/bin/qml", str(ROOT / "tests/native/Fixture.qml")], env=client_env, stdout=log, stderr=subprocess.STDOUT))
        time.sleep(2)
        capture("desktop")
        capture("desktop-second", 1)
        result = bus("/HorizonLock", "org.kde.HorizonLock.preview")
        assert result.stdout.strip() == "true", result.stderr + result.stdout
        time.sleep(0.28)
        capture("transition")
        assert property_value("snapshotCount") == "2"
        wait_for(lambda: property_value("phase") == "preview-hold", timeout=4)
        assert property_value("snapshotCount") == "0", "Desktop snapshot retained after locking transition"
        capture("horizon")
        capture("horizon-second", 1)
        wait_for(lambda: property_value("phase") == "idle", timeout=5)
        capture("restored")
        capture("restored-second", 1)
        assert property_value("snapshotCount") == "0", "Snapshot retained after unlock"
        assert property_value("lastError") == "", property_value("lastError")
        assert int(property_value("completedTransitions")) >= 3
        first = Image.open(ARTIFACTS / "desktop.png").convert("RGB")
        second = Image.open(ARTIFACTS / "desktop-second.png").convert("RGB")
        assert ImageChops.difference(first, second).getbbox(), "Outputs did not render distinct source windows"
        assert ImageChops.difference(Image.open(ARTIFACTS / "horizon.png").convert("RGB"), Image.open(ARTIFACTS / "horizon-second.png").convert("RGB")).getbbox() is None, "Output-local horizon geometry differs"
        for suffix in ("", "-second"):
            before = Image.open(ARTIFACTS / f"desktop{suffix}.png").convert("RGB")
            after = Image.open(ARTIFACTS / f"restored{suffix}.png").convert("RGB")
            assert ImageChops.difference(before, after).getbbox() is None, "Desktop did not return intact"
        # A second run checks that resources are recreated correctly; cancel it mid-flight.
        assert bus("/HorizonLock", "org.kde.HorizonLock.preview").stdout.strip() == "true"
        bus("/HorizonLock", "org.kde.HorizonLock.cancelPreview")
        assert property_value("phase") == "idle"
        assert property_value("snapshotCount") == "0"
        outputs = subprocess.run(["kscreen-doctor", "-j"], env=client_env, capture_output=True, text=True, check=True, timeout=10)
        output_data = json.loads(outputs.stdout)
        assert {output["name"] for output in output_data["outputs"]} == {"Virtual-0", "Virtual-1"}, "Refusing to change a non-test output"
        assert bus("/HorizonLock", "org.kde.HorizonLock.preview").stdout.strip() == "true"
        subprocess.run(["kscreen-doctor", "output.Virtual-1.scale.1.5"], env=client_env, check=True, capture_output=True, timeout=10)
        wait_for(lambda: property_value("phase") == "idle")
        assert property_value("snapshotCount") == "0", "Scale change retained desktop textures"
        time.sleep(0.5)
        assert bus("/HorizonLock", "org.kde.HorizonLock.preview").stdout.strip() == "true"
        wait_for(lambda: property_value("phase") == "preview-hold")
        capture("horizon-scaled", 1)
        wait_for(lambda: property_value("phase") == "idle")
        assert property_value("lastError") == ""
        # Load the real KDE greeter in its supported testing mode. No password is supplied.
        processes.append(subprocess.Popen(["/usr/lib/kscreenlocker_greet", "--testing", "--shell", str(ROOT / "build/shell")], env=client_env, stdout=log, stderr=subprocess.STDOUT))
        time.sleep(2)
        capture("greeter")
        log.flush()
        content = (ARTIFACTS / "kwin.log").read_text()
        for error in ("TypeError", "ReferenceError", "Failed to load lockscreen QML"):
            assert error not in content, error
        print("PASS: native plugin, two outputs, lock/hold/unlock, resource release, cancellation, mixed scale, real KDE greeter load")
    finally:
        for process in reversed(processes):
            process.terminate()
        for process in processes:
            try:
                process.wait(timeout=5)
            except subprocess.TimeoutExpired:
                process.kill()
                process.wait()
        log.close()
        # The private D-Bus may activate xdg-document-portal. Its FUSE mount
        # outlives our clients until dbus-run-session exits; unmount only this
        # test's runtime directory before TemporaryDirectory removes it.
        document_mount = sandbox / "runtime/doc"
        if document_mount.is_mount():
            subprocess.run(["fusermount3", "-u", str(document_mount)], check=True, timeout=5)
