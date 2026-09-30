#!/usr/bin/env python3
"""Run under dbus-run-session with GPU access. Never loads the host KWin."""
from pathlib import Path
import os
import signal
import subprocess
import tempfile
import time
import json
from PIL import Image, ImageChops, ImageDraw

ROOT = Path(__file__).resolve().parents[1]
ARTIFACTS = ROOT / "captures/native"
ARTIFACTS.mkdir(parents=True, exist_ok=True)
QDBUS = "/usr/lib/qt6/bin/qdbus"


def sharpness(image, box):
    """Mean horizontal gradient: blur behind a window lowers it."""
    pixels = image.crop(box).convert("L")
    width, height = pixels.size
    data = pixels.load()
    total = sum(abs(data[x + 1, y] - data[x, y]) for y in range(height) for x in range(width - 1))
    return total / ((width - 1) * height)


def max_difference(first, second):
    return max(high for _, high in ImageChops.difference(first.convert("RGB"), second.convert("RGB")).getextrema())


def faillock_records():
    """Failed logins pam_faillock holds for this user, or None without faillock."""
    try:
        result = subprocess.run(["faillock", "--user", os.environ["USER"]], capture_output=True, text=True, timeout=5)
    except (OSError, KeyError, subprocess.SubprocessError):
        return None
    return result.stdout.strip().splitlines()[2:] if result.returncode == 0 else None


def stop_bus_services():
    """Services this test's private D-Bus activated, such as portals, outlive it."""
    address = os.environ.get("DBUS_SESSION_BUS_ADDRESS", "").encode()
    if not address:
        return
    for entry in Path("/proc").iterdir():
        if not entry.name.isdigit() or int(entry.name) == os.getpid():
            continue
        try:
            if entry.stat().st_uid != os.getuid():
                continue
            environment = (entry / "environ").read_bytes().split(b"\0")
        except OSError:
            continue
        if b"DBUS_SESSION_BUS_ADDRESS=" + address in environment:
            try:
                os.kill(int(entry.name), signal.SIGTERM)
            except ProcessLookupError:
                pass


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
    (sandbox / "config/kwinrc").write_text("[Plugins]\nhorizonlockEnabled=true\nblurEnabled=true\n"
                                           "[Compositing]\nAnimationSpeed=3\n[Effect-blur]\nNoiseStrength=0\n")
    # A 2:1 lock screen wallpaper on 16:10 outputs: cropping hides its magenta
    # side bands, and the top and bottom halves show its orientation.
    wallpaper = sandbox / "data/wallpaper.png"
    image = Image.new("RGB", (1600, 800), "#ff00ff")
    draw = ImageDraw.Draw(image)
    draw.rectangle((160, 0, 1439, 399), fill="#e0782a")
    draw.rectangle((160, 400, 1439, 799), fill="#1f8a8a")
    image.save(wallpaper)
    (sandbox / "config/kscreenlockerrc").write_text(
        "[Greeter]\nWallpaperPlugin=org.kde.image\n"
        f"[Greeter][Wallpaper][org.kde.image][General]\nImage=file://{wallpaper}\n")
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
    greeter = None
    failures_before = faillock_records()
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
        wait_for(lambda: property_value("wallpaperReady") == "true")
        # scripts/manage.py uses this to tell whether KWin runs the installed file.
        plugin = ROOT / "build/plugins/kwin/effects/plugins/horizonlock.so"
        assert property_value("libraryInode") == str(plugin.stat().st_ino), "Effect reports the wrong library"
        client_env = env | {"WAYLAND_DISPLAY": "horizon-test", "QT_QPA_PLATFORM": "wayland"}
        subprocess.run(["dbus-update-activation-environment", "XDG_RUNTIME_DIR", "XDG_CONFIG_HOME", "XDG_DATA_HOME", "XDG_CACHE_HOME", "WAYLAND_DISPLAY", "QT_QPA_PLATFORM"], env=client_env, check=True, capture_output=True)
        processes.append(subprocess.Popen(["/usr/lib/qt6/bin/qml", str(ROOT / "tests/native/Fixture.qml")], env=client_env, stdout=log, stderr=subprocess.STDOUT))
        time.sleep(2)
        capture("unblurred")
        processes.append(subprocess.Popen([str(ROOT / "build/horizon-blur-probe")], env=client_env, stdout=log, stderr=subprocess.STDOUT))
        time.sleep(1.5)
        capture("desktop")
        capture("desktop-second", 1)
        # The probe sits over the fixture's stripes; KWin's blur softens them on screen.
        stripes = (520, 430, 760, 500)
        desktop = Image.open(ARTIFACTS / "desktop.png")
        assert sharpness(desktop, stripes) < 0.5 * sharpness(Image.open(ARTIFACTS / "unblurred.png"), stripes), "KWin did not blur behind the probe"
        result = bus("/HorizonLock", "org.kde.HorizonLock.preview")
        assert result.stdout.strip() == "true", result.stderr + result.stdout
        # The lock snapshot passes through KWin's effect chain, so it keeps window blur.
        assert bus("/HorizonLock", "org.kde.HorizonLock.saveSnapshot", ARTIFACTS / "snapshot.png", 0).stdout.strip() == "true"
        difference = max_difference(Image.open(ARTIFACTS / "snapshot.png"), desktop)
        assert difference <= 3, f"Lock snapshot differs from the screen by {difference}"
        time.sleep(0.28)
        capture("transition")
        assert property_value("snapshotCount") == "2"
        # The receding desktop sits on black; the wallpaper appears only behind the wipe.
        mid = Image.open(ARTIFACTS / "transition.png").convert("RGB")
        for corner in ((0, 0), (1279, 0)):
            assert max(mid.getpixel(corner)) <= 8, f"Around the receding desktop at {corner}: {mid.getpixel(corner)}"
        wait_for(lambda: property_value("phase") == "preview-hold", timeout=4)
        assert property_value("snapshotCount") == "0", "Desktop snapshot retained after locking transition"
        capture("horizon")
        capture("horizon-second", 1)
        # The held background is the lock screen wallpaper, upright and cropped.
        held = Image.open(ARTIFACTS / "horizon.png").convert("RGB")
        for point, expected in (((640, 100), (0xe0, 0x78, 0x2a)), ((640, 700), (0x1f, 0x8a, 0x8a)), ((20, 20), (0xe0, 0x78, 0x2a)), ((1259, 779), (0x1f, 0x8a, 0x8a))):
            actual = held.getpixel(point)
            assert max(abs(a - b) for a, b in zip(actual, expected)) <= 3, f"Wallpaper at {point} is {actual}, expected {expected}"
        wait_for(lambda: property_value("phase") == "unlocking" and property_value("snapshotCount") == "2", timeout=5)
        assert bus("/HorizonLock", "org.kde.HorizonLock.saveSnapshot", ARTIFACTS / "unlock-snapshot.png", 0).stdout.strip() == "true"
        # The unlock wipe rises too: the desktop appears at the bottom first.
        def near(actual, expected):
            return max(abs(a - b) for a, b in zip(actual, expected)) <= 12
        orange, teal = (0xe0, 0x78, 0x2a), (0x1f, 0x8a, 0x8a)
        rising = False
        while property_value("phase") == "unlocking":
            capture("unlocking")
            frame = Image.open(ARTIFACTS / "unlocking.png").convert("RGB")
            top_wallpaper, bottom_wallpaper = near(frame.getpixel((640, 40)), orange), near(frame.getpixel((640, 760)), teal)
            assert top_wallpaper or not bottom_wallpaper, "The unlock wipe revealed the desktop from the top"
            rising |= top_wallpaper and not bottom_wallpaper
        assert rising, "No unlock frame showed the desktop rising from the bottom"
        wait_for(lambda: property_value("phase") == "idle", timeout=5)
        capture("restored")
        capture("restored-second", 1)
        assert property_value("snapshotCount") == "0", "Snapshot retained after unlock"
        assert property_value("lastError") == "", property_value("lastError")
        assert int(property_value("completedTransitions")) >= 3
        first = Image.open(ARTIFACTS / "desktop.png").convert("RGB")
        second = Image.open(ARTIFACTS / "desktop-second.png").convert("RGB")
        assert ImageChops.difference(first, second).getbbox(), "Outputs did not render distinct source windows"
        difference = max_difference(Image.open(ARTIFACTS / "unlock-snapshot.png"), Image.open(ARTIFACTS / "restored.png"))
        assert difference <= 3, f"Unlock snapshot differs from the restored screen by {difference}"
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
        greeter = subprocess.Popen(["/usr/lib/kscreenlocker_greet", "--testing", "--shell", str(ROOT / "build/shell")], env=client_env, stdout=log, stderr=subprocess.STDOUT)
        time.sleep(2)
        capture("greeter")
        log.flush()
        # Where the greeter draws no controls, it shows the same wallpaper the
        # effect held, so the handoff between them is seamless.
        greeted = Image.open(ARTIFACTS / "greeter.png").convert("RGB")
        for box in ((40, 300, 240, 380), (40, 420, 240, 480)):
            difference = max_difference(greeted.crop(box), held.crop(box))
            assert difference <= 6, f"Greeter background differs from the transition background by {difference} in {box}"
        content = (ARTIFACTS / "kwin.log").read_text()
        for error in ("TypeError", "ReferenceError", "Failed to load lockscreen QML"):
            assert error not in content, error
        print("PASS: native plugin, two outputs, lock/hold/unlock, window blur in snapshots, lock screen wallpaper, "
              "resource release, cancellation, mixed scale, real KDE greeter load")
    finally:
        # Exiting gracefully, the greeter cancels its PAM conversation, which
        # pam_faillock counts as a failed login. SIGKILL leaves no result.
        if greeter:
            greeter.kill()
            greeter.wait()
        for process in reversed(processes):
            process.terminate()
        for process in processes:
            try:
                process.wait(timeout=5)
            except subprocess.TimeoutExpired:
                process.kill()
                process.wait()
        log.close()
        stop_bus_services()
        # The private D-Bus may activate xdg-document-portal. Its FUSE mount
        # outlives our clients until dbus-run-session exits; unmount only this
        # test's runtime directory before TemporaryDirectory removes it.
        document_mount = sandbox / "runtime/doc"
        if document_mount.is_mount():
            subprocess.run(["fusermount3", "-u", str(document_mount)], check=True, timeout=5)
    failures_after = faillock_records()
    if failures_before is not None and failures_after is not None and len(failures_after) > len(failures_before):
        raise SystemExit("The test greeter added a pam_faillock record. Clear it with: faillock --user $USER --reset")
