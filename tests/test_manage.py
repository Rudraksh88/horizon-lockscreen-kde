"""Exercise persisted configuration rollback without calling the real KWin bus."""
import importlib.util
from pathlib import Path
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
                  "MANIFEST": root / "state/installed.json"}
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
        original_run = manage.run

        def isolated_run(*args):
            if args[0] == manage.QDBUS:
                if args[-1] == "org.kde.KWin.supportInformation":
                    return "KWin version: " + self.version
                if args[-1] == "org.freedesktop.ScreenSaver.GetActive":
                    return "false"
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

    def test_restore_absent_overrides_preserves_other_settings(self):
        (manage.CONFIG / "plasmashellrc").write_text("[Other]\nKeep=hello\n")
        manage.activate()
        self.assertTrue(self.effect_loaded)
        self.assertEqual(manage.RECORD.stat().st_mode & 0o777, 0o600)
        manage.restore()
        self.assertFalse(self.effect_loaded)
        self.assertIsNone(manage.read_entry("plasmashellrc", "Shell", "ShellPackage"))
        self.assertIsNone(manage.read_entry("kwinrc", "Plugins", "horizonlockEnabled"))
        self.assertEqual(manage.read_entry("plasmashellrc", "Other", "Keep"), "hello")
        self.assertFalse(manage.RECORD.exists())

    def test_restore_existing_values(self):
        manage.write_entry("plasmashellrc", "Shell", "ShellPackage", "org.example.existing")
        manage.write_entry("kwinrc", "Plugins", "horizonlockEnabled", "false")
        manage.activate()
        manage.restore()
        self.assertEqual(manage.read_entry("plasmashellrc", "Shell", "ShellPackage"), "org.example.existing")
        self.assertEqual(manage.read_entry("kwinrc", "Plugins", "horizonlockEnabled"), "false")

    def test_load_failure_rolls_back(self):
        self.fail_load = True
        with self.assertRaisesRegex(RuntimeError, "could not load"):
            manage.activate()
        self.assertFalse(manage.RECORD.exists())
        self.assertIsNone(manage.read_entry("plasmashellrc", "Shell", "ShellPackage"))

    def test_preserve_later_user_change(self):
        manage.activate()
        manage.write_entry("plasmashellrc", "Shell", "ShellPackage", "org.example.changed")
        with self.assertRaisesRegex(RuntimeError, "Preserved settings"):
            manage.restore()
        self.assertEqual(manage.read_entry("plasmashellrc", "Shell", "ShellPackage"), "org.example.changed")
        self.assertTrue(manage.RECORD.exists())
        self.assertFalse(self.effect_loaded)

    def test_reject_different_running_kwin(self):
        self.version = "6.8.0"
        with self.assertRaisesRegex(RuntimeError, "version differs"):
            manage.activate()
        self.assertFalse(manage.RECORD.exists())
        self.assertFalse(self.effect_loaded)


if __name__ == "__main__":
    unittest.main()
