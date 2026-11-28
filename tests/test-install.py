#!/usr/bin/env python3
"""Filesystem-only installer regression. Never targets the real game install.

Supply unmodified official Polestar 0.4.3.1 source with POLESTAR_STOCK_ZIP
(release ZIP) or POLESTAR_STOCK_DIR (extracted AddOns or Polestar directory).
The same inputs may be placed in tests/vendor/ for an offline test checkout.
No official archive is bundled with these tests.
"""
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest import mock
import zipfile

HERE = Path(__file__).resolve().parent
PACKAGE = HERE.parent if (HERE.parent / "install.py").is_file() else HERE.parent / "package"
SCRIPT = PACKAGE / "install.py"
require_stock = ('Set POLESTAR_STOCK_ZIP to the unmodified official Polestar 0.4.3.1 release ZIP, '
                 'or POLESTAR_STOCK_DIR to its extracted AddOns/Polestar directory. '
                 'Alternatively place Polestar/Nav/Nav.lua or Polestar-0.4.3.1.zip under tests/vendor/.')
stock_dir = os.environ.get('POLESTAR_STOCK_DIR')
stock_zip = os.environ.get('POLESTAR_STOCK_ZIP')
if stock_dir and stock_zip:
    raise SystemExit('Specify only one of POLESTAR_STOCK_DIR and POLESTAR_STOCK_ZIP.')
try:
    if stock_zip:
        with zipfile.ZipFile(Path(stock_zip).expanduser()) as z:
            STOCK = z.read('Polestar/Nav/Nav.lua')
    else:
        base = Path(stock_dir).expanduser() if stock_dir else HERE / 'vendor'
        options = [base / 'Polestar/Nav/Nav.lua', base / 'Nav/Nav.lua']
        source = next((p for p in options if p.is_file()), None)
        if source:
            STOCK = source.read_bytes()
        elif not stock_dir and (base / 'Polestar-0.4.3.1.zip').is_file():
            with zipfile.ZipFile(base / 'Polestar-0.4.3.1.zip') as z:
                STOCK = z.read('Polestar/Nav/Nav.lua')
        else:
            raise SystemExit(require_stock)
except (OSError, zipfile.BadZipFile, KeyError) as exc:
    raise SystemExit(str(exc) + '\n' + require_stock)
PATCHED = STOCK.replace(b"local function stepMoved()\n", b"local function stepMoved()\n\t-- Standalone GPS destinations survive automatic guide progress during travel.\n\t-- Explicit target changes, Stop and arrival retain their normal behavior.\n\tif override and override.plannerGPS then return end\n", 1)
digest = lambda b: hashlib.sha256(b).hexdigest()
assert digest(STOCK) == "765e6b1581186ce1f15d067952a9ce536a077d36be80a0c03caed7aeef2ad742"
assert digest(PATCHED) == "037ba4b34ac7c60a451d4080277fec230a91d0b4f172dd4e36cd3bd9bcd9c10c"


class InstallerTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix="psmap-installer-fixture-")
        self.root = Path(self.tmp.name)
        self.package = self.root / "Friend package"
        self.addons = self.root / "Fake game/Interface/AddOns"
        self.core = self.addons / "Polestar/Nav/Nav.lua"
        self.companion = self.addons / "Polestar_Planner"
        self.core.parent.mkdir(parents=True)
        self.core.write_bytes(STOCK)
        (self.addons / "Polestar/Polestar.toc").write_text("## Interface: 16001\n## Version: 0.4.3.1\n")
        (self.addons / "OtherAddon").mkdir()
        (self.addons / "OtherAddon/do-not-touch.lua").write_text("unchanged other addon")
        (self.root / "Fake game/WTF").mkdir()
        (self.root / "Fake game/WTF/do-not-touch").write_text("untouched account fixture")
        self.package.mkdir()
        shutil.copy2(SCRIPT, self.package / "install.py")
        addon = self.package / "AddOns/Polestar_Planner"
        (addon / "Media/space folder").mkdir(parents=True)
        (addon / "Polestar_Planner.toc").write_text("## Interface: 16001\n## Version: fixture\n")
        (addon / "Main.lua").write_text("print('fixture')\n")
        (addon / "Media/space folder/accent-é.txt").write_text("test unicode names\n", encoding="utf-8")
        (addon / ".hidden").write_text("hidden payload\n")
        patch = self.package / "compatibility/Polestar-0.4.3.1/Nav.lua"
        patch.parent.mkdir(parents=True)
        patch.write_bytes(PATCHED)
        self.manifest = {"schema": 1, "polestar_version": "0.4.3.1", "core_path": "Polestar/Nav/Nav.lua",
                         "original_core_sha256": digest(STOCK), "patched_core_sha256": digest(PATCHED),
                         "files": {p.relative_to(self.package).as_posix(): digest(p.read_bytes())
                                   for p in self.package.rglob('*') if p.is_file() and p.name != "install.py"}}
        self.save_manifest()

    def tearDown(self):
        self.assertEqual((self.addons / "OtherAddon/do-not-touch.lua").read_text(), "unchanged other addon")
        self.assertEqual((self.root / "Fake game/WTF/do-not-touch").read_text(), "untouched account fixture")
        self.tmp.cleanup()

    def save_manifest(self):
        (self.package / "compatibility/manifest.json").write_text(json.dumps(self.manifest))

    def run_cli(self, *args, good=True):
        result = subprocess.run([sys.executable, str(self.package / "install.py"), *map(str, args)], capture_output=True, text=True)
        self.assertEqual(result.returncode, 0 if good else 1, result.stdout + result.stderr)
        return result

    def backups(self):
        base = self.addons.parent / "PSMapGPS-Backups"
        return sorted(base.iterdir()) if base.exists() else []

    def install(self):
        before = set(self.backups())
        self.run_cli(self.addons)
        self.assertEqual(self.core.read_bytes(), PATCHED)
        self.assertTrue((self.companion / "Main.lua").is_file())
        return next(iter(set(self.backups()) - before))

    def assert_untouched(self):
        self.assertEqual(self.core.read_bytes(), STOCK)
        self.assertFalse(self.companion.exists())
        self.assertEqual(self.backups(), [])

    def test_check_has_no_writes(self):
        self.run_cli(self.addons, "--check")
        self.assert_untouched()

    def test_fresh_install_and_uninstall(self):
        backup = self.install()
        self.run_cli("--rollback", backup, "--check")
        self.assertTrue(self.companion.exists())
        self.run_cli("--rollback", backup / "receipt.json")
        self.assertFalse(self.companion.exists())
        self.assertEqual(self.core.read_bytes(), STOCK)
        self.run_cli("--rollback", backup)

    def test_existing_companion_restored_exactly(self):
        self.companion.mkdir()
        (self.companion / "old.lua").write_text("previous version")
        (self.companion / ".hidden").write_text("previous hidden")
        backup = self.install()
        self.assertFalse((self.companion / "old.lua").exists())
        self.run_cli("--rollback", backup)
        self.assertEqual((self.companion / "old.lua").read_text(), "previous version")
        self.assertEqual((self.companion / ".hidden").read_text(), "previous hidden")
        self.assertFalse((self.companion / "Main.lua").exists())

    def test_already_patched_preserved_on_rollback(self):
        self.core.write_bytes(PATCHED)
        backup = self.install()
        self.run_cli("--rollback", backup)
        self.assertEqual(self.core.read_bytes(), PATCHED)

    def test_reinstall_and_sequential_rollback(self):
        first = self.install()
        second = self.install()
        self.run_cli("--rollback", second)
        self.assertTrue((self.companion / "Main.lua").is_file())
        self.assertEqual(self.core.read_bytes(), PATCHED)
        self.run_cli("--rollback", first)
        self.assertFalse(self.companion.exists())
        self.assertEqual(self.core.read_bytes(), STOCK)

    def test_unknown_version_rejected(self):
        (self.addons / "Polestar/Polestar.toc").write_text("## Version: 0.4.4\n")
        self.run_cli(self.addons, good=False)
        self.assert_untouched()

    def test_unknown_core_rejected(self):
        changed = STOCK + b"\n-- another modification\n"
        self.core.write_bytes(changed)
        self.run_cli(self.addons, good=False)
        self.assertEqual(self.core.read_bytes(), changed)
        self.assertEqual(self.backups(), [])

    def test_changed_payload_rejected(self):
        (self.package / "AddOns/Polestar_Planner/Main.lua").write_text("tampered")
        self.run_cli(self.addons, good=False)
        self.assert_untouched()

    def test_unlisted_payload_rejected(self):
        (self.package / "AddOns/Polestar_Planner/unlisted.lua").write_text("unexpected")
        self.run_cli(self.addons, good=False)
        self.assert_untouched()

    def test_missing_payload_rejected(self):
        (self.package / "AddOns/Polestar_Planner/Main.lua").unlink()
        self.run_cli(self.addons, good=False)
        self.assert_untouched()

    def test_traversal_manifest_rejected(self):
        self.manifest["files"]["../outside"] = "0" * 64
        self.save_manifest()
        self.run_cli(self.addons, good=False)
        self.assert_untouched()

    def test_payload_symlink_rejected(self):
        p = self.package / "AddOns/Polestar_Planner/Main.lua"
        actual = self.root / "external.lua"
        actual.write_bytes(p.read_bytes())
        p.unlink(); p.symlink_to(actual)
        self.run_cli(self.addons, good=False)
        self.assert_untouched()

    def test_existing_companion_symlink_rejected(self):
        self.companion.mkdir()
        (self.companion / "link").symlink_to(self.addons / "OtherAddon")
        self.run_cli(self.addons, good=False)
        self.assertEqual(self.core.read_bytes(), STOCK)
        self.assertEqual(self.backups(), [])

    def test_modified_companion_rollback_refused(self):
        backup = self.install()
        (self.companion / "Main.lua").write_text("new edits")
        self.run_cli("--rollback", backup, good=False)
        self.assertEqual((self.companion / "Main.lua").read_text(), "new edits")
        self.assertEqual(self.core.read_bytes(), PATCHED)

    def test_added_file_rollback_refused(self):
        backup = self.install()
        (self.companion / "new.lua").write_text("new data")
        self.run_cli("--rollback", backup, good=False)
        self.assertTrue((self.companion / "new.lua").is_file())
        self.assertEqual(self.core.read_bytes(), PATCHED)

    def test_modified_core_rollback_refused(self):
        backup = self.install()
        changed = PATCHED + b"\n-- later edit\n"
        self.core.write_bytes(changed)
        self.run_cli("--rollback", backup, good=False)
        self.assertTrue(self.companion.exists())
        self.assertEqual(self.core.read_bytes(), changed)

    def test_corrupt_backup_rollback_refused(self):
        backup = self.install()
        (backup / "core/Nav.lua").write_bytes(b"bad backup")
        self.run_cli("--rollback", backup, good=False)
        self.assertTrue(self.companion.exists())
        self.assertEqual(self.core.read_bytes(), PATCHED)

    def test_wrong_folder_rejected(self):
        self.run_cli(self.addons / "Polestar", good=False)
        self.assert_untouched()

    def load_installer(self):
        spec = importlib.util.spec_from_file_location('fixture_installer', self.package / 'install.py')
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        return module

    def test_failed_core_write_restores_companion(self):
        self.companion.mkdir()
        (self.companion / 'before.lua').write_text('prior state')
        module = self.load_installer()
        with mock.patch.object(module, 'atomic_copy', side_effect=OSError('simulated blocked core write')):
            with self.assertRaises(OSError):
                module.install(self.package, self.addons)
        self.assertEqual(self.core.read_bytes(), STOCK)
        self.assertEqual((self.companion / 'before.lua').read_text(), 'prior state')
        self.assertFalse((self.companion / 'Main.lua').exists())

    def test_failed_commit_receipt_restores_both(self):
        module = self.load_installer()
        real_write = module.write_json
        def write(path, data):
            if data['status'] == 'installed':
                raise OSError('simulated blocked final receipt write')
            return real_write(path, data)
        with mock.patch.object(module, 'write_json', side_effect=write):
            with self.assertRaises(OSError):
                module.install(self.package, self.addons)
        self.assertEqual(self.core.read_bytes(), STOCK)
        self.assertFalse(self.companion.exists())
        self.assertEqual(json.loads((self.backups()[0] / 'receipt.json').read_text())['status'], 'failed')


if __name__ == "__main__":
    unittest.main(verbosity=2)
