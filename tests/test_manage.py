"""Exercise persisted configuration rollback without calling the real KWin bus."""
import importlib.util
from pathlib import Path
import contextlib
import io
import subprocess
import tempfile
import unittest
from unittest.mock import patch

spec = importlib.util.spec_from_file_location("manage", Path(__file__).resolve().parents[1] / "scripts/manage.py")
manage = importlib.util.module_from_spec(spec)
spec.loader.exec_module(manage)


class InstallationTest(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory(prefix="horizon-install-test-")
        self.addCleanup(self.temporary.cleanup)
        root = Path(self.temporary.name)
        values = {"CONFIG": root / "config", "STATE": root / "state", "SHELL": root / "data/shell",
                  "PLUGIN": root / "lib/horizonlock.so", "RECORD": root / "state/activation.json",
                  "MANIFEST": root / "state/installed.json", "WALLPAPERS": root / "data/horizon-lock"}
        for name, value in values.items():
            patcher = patch.object(manage, name, value)
            patcher.start()
            self.addCleanup(patcher.stop)
        manage.CONFIG.mkdir()
        manage.SHELL.mkdir(parents=True)
        manage.PLUGIN.parent.mkdir()
        manage.PLUGIN.write_bytes(b"test plugin; never loaded")
        manage.save_json(manage.MANIFEST, {"kwin": "6.7.0", "version": "0.2.0"})
        self.effect_loaded = False
        self.fail_load = False
        self.version = "6.7.0"
        self.loaded_inode = manage.PLUGIN.stat().st_ino
        original_run = manage.run

        def isolated_run(*args):
            if args[0] == manage.QDBUS:
                if args[-1] == "org.kde.KWin.supportInformation":
                    return "KWin version: " + self.version
                if args[-1] == "org.freedesktop.ScreenSaver.GetActive":
                    return "false"
                if args[-1] == "libraryInode":
                    if self.loaded_inode is None:
                        raise subprocess.CalledProcessError(1, args)
                    return str(self.loaded_inode)
                self.fail("Unexpected D-Bus call")
            return original_run(*args)

        def isolated_bus(method, *args):
            if method.endswith("Properties.Get"):
                return "horizonlock" if self.effect_loaded else ""
            if method.endswith("loadEffect") and not method.endswith("unloadEffect"):
                self.effect_loaded = not self.fail_load
                return str(self.effect_loaded).lower()
            if method.endswith("unloadEffect"):
                self.effect_loaded = False
                return ""
            self.fail("Unexpected effect operation")

        for name, replacement in (("run", isolated_run), ("bus", isolated_bus)):
            patcher = patch.object(manage, name, replacement)
            patcher.start()
            self.addCleanup(patcher.stop)

    def test_activation_leaves_the_desktop_shell_alone(self):
        (manage.CONFIG / "plasmashellrc").write_text("[Other]\nKeep=hello\n")
        manage.activate()
        self.assertTrue(self.effect_loaded)
        self.assertEqual(manage.RECORD.stat().st_mode & 0o777, 0o600)
        # The effect selects the greeter's shell; plasmashell's setting stays unset.
        self.assertIsNone(manage.read_entry("plasmashellrc", "Shell", "ShellPackage"))
        manage.restore()
        self.assertFalse(self.effect_loaded)
        self.assertIsNone(manage.read_entry("kwinrc", "Plugins", "horizonlockEnabled"))
        self.assertEqual(manage.read_entry("plasmashellrc", "Other", "Keep"), "hello")
        self.assertFalse(manage.RECORD.exists())

    def test_refuse_a_selected_desktop_shell(self):
        manage.write_entry("plasmashellrc", "Shell", "ShellPackage", "org.example.existing")
        with self.assertRaisesRegex(RuntimeError, "desktop and the lock screen"):
            manage.activate()
        self.assertFalse(manage.RECORD.exists())
        self.assertFalse(self.effect_loaded)

    def test_restore_existing_values(self):
        manage.write_entry("kwinrc", "Plugins", "horizonlockEnabled", "false")
        manage.activate()
        manage.restore()
        self.assertEqual(manage.read_entry("kwinrc", "Plugins", "horizonlockEnabled"), "false")

    def test_restore_an_earlier_shell_package_activation(self):
        manage.write_entry("plasmashellrc", "Shell", "ShellPackage", "org.rtx.horizon")
        manage.save_json(manage.RECORD, {"was_loaded": False, "entries": [
            {"file": "plasmashellrc", "group": "Shell", "key": "ShellPackage", "before": None, "applied": "org.rtx.horizon"}]})
        manage.restore()
        self.assertIsNone(manage.read_entry("plasmashellrc", "Shell", "ShellPackage"))
        self.assertFalse(manage.RECORD.exists())

    def test_load_failure_rolls_back(self):
        self.fail_load = True
        with self.assertRaisesRegex(RuntimeError, "could not load"):
            manage.activate()
        self.assertFalse(manage.RECORD.exists())

    def test_preserve_later_user_change(self):
        manage.activate()
        manage.write_entry("kwinrc", "Plugins", "horizonlockEnabled", "false")
        with self.assertRaisesRegex(RuntimeError, "Preserved settings"):
            manage.restore()
        self.assertEqual(manage.read_entry("kwinrc", "Plugins", "horizonlockEnabled"), "false")
        self.assertTrue(manage.RECORD.exists())
        self.assertFalse(self.effect_loaded)

    def test_reject_different_running_kwin(self):
        self.version = "6.8.0"
        with self.assertRaisesRegex(RuntimeError, "version differs"):
            manage.activate()
        self.assertFalse(manage.RECORD.exists())
        self.assertFalse(self.effect_loaded)

    def test_activate_reports_effect_code_kwin_kept(self):
        for inode, current in ((manage.PLUGIN.stat().st_ino, True), (manage.PLUGIN.stat().st_ino + 1, False), (None, False)):
            self.loaded_inode = inode
            self.assertEqual(manage.effect_current(), current)
        output = io.StringIO()
        with contextlib.redirect_stdout(output):
            manage.activate()
        self.assertIn("log out and back in", output.getvalue().lower())

    def test_wallpaper_is_copied_and_configured(self):
        (manage.CONFIG / "kscreenlockerrc").write_text("[Daemon]\nTimeout=10\n")
        first = Path(self.temporary.name) / "first.JPG"
        first.write_bytes(b"first image")
        manage.set_wallpaper(first)
        copy = manage.WALLPAPERS / next(manage.WALLPAPERS.glob("wallpaper-*")).name
        self.assertEqual(copy.suffix, ".jpg")
        self.assertEqual(copy.read_bytes(), b"first image")
        self.assertEqual(manage.lock_wallpaper(), copy.as_uri())
        self.assertEqual(manage.run("kreadconfig6", "--file", manage.CONFIG / "kscreenlockerrc", *manage.WALLPAPER_GROUPS, "--key", "PreviewImage"), copy.as_uri())
        self.assertEqual(manage.run("kreadconfig6", "--file", manage.CONFIG / "kscreenlockerrc", "--group", "Daemon", "--key", "Timeout"), "10")
        # A new wallpaper replaces the previous copy.
        second = Path(self.temporary.name) / "second.png"
        second.write_bytes(b"second image")
        manage.set_wallpaper(second)
        self.assertFalse(copy.exists())
        self.assertEqual([path.read_bytes() for path in manage.WALLPAPERS.glob("wallpaper-*")], [b"second image"])

    def test_wallpaper_rejects_non_images(self):
        document = Path(self.temporary.name) / "notes.txt"
        document.write_text("text")
        with self.assertRaisesRegex(RuntimeError, "image type"):
            manage.set_wallpaper(document)
        with self.assertRaisesRegex(RuntimeError, "Not a file"):
            manage.set_wallpaper(Path(self.temporary.name) / "missing.png")
        self.assertIsNone(manage.lock_wallpaper())

    def test_other_wallpaper_plugins_are_reported(self):
        (manage.CONFIG / "kscreenlockerrc").write_text("[Greeter]\nWallpaperPlugin=org.kde.slideshow\n")
        self.assertEqual(manage.lock_wallpaper(), "(org.kde.slideshow)")


if __name__ == "__main__":
    unittest.main()
