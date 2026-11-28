#!/usr/bin/env python3
r"""Install the companion and documented Polestar compatibility patch only.
Account files and unrelated addons are never changed.

  python3 install.py /path/to/World\ of\ Warcraft/_forever_/Interface/AddOns
  python3 install.py /path/to/Interface/AddOns --check
  python3 install.py --rollback /path/to/Interface/PSMapGPS-Backups/BACKUP

Exit the game before installing or rolling back. Python 3.8+; no extra packages.
"""
import argparse
import datetime
import hashlib
import json
import os
from pathlib import Path, PurePosixPath
import re
import shutil
import sys
import uuid

VERSION = "0.4.3.1"
ORIGINAL = "765e6b1581186ce1f15d067952a9ce536a077d36be80a0c03caed7aeef2ad742"
PATCHED = "037ba4b34ac7c60a451d4080277fec230a91d0b4f172dd4e36cd3bd9bcd9c10c"
ADDON = "Polestar_Planner"
PREFIX = "AddOns/" + ADDON + "/"
CORE = "Polestar/Nav/Nav.lua"
PATCH = "compatibility/Polestar-0.4.3.1/Nav.lua"
BACKUPS = "PSMapGPS-Backups"


class InstallError(Exception):
    pass


def require(ok, message):
    if not ok:
        raise InstallError(message)


def sha(path):
    h = hashlib.sha256()
    with path.open("rb") as f:
        for block in iter(lambda: f.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()


def is_link(path):
    # Windows junctions and symlinks must not redirect package or backup writes.
    return path.is_symlink() or bool(getattr(path.lstat(), "st_file_attributes", 0) & 0x400)


def safe_relative(value):
    require(isinstance(value, str) and value and "\\" not in value and ":" not in value,
            "Invalid relative path in manifest or receipt.")
    p = PurePosixPath(value)
    require(not p.is_absolute() and all(x not in ("", ".", "..") for x in value.split("/")),
            "Unsafe relative path in manifest or receipt: " + value)
    return p


def hash_map(value):
    require(isinstance(value, dict), "Expected a file checksum map.")
    for name, digest in value.items():
        safe_relative(name)
        require(isinstance(digest, str) and re.fullmatch(r"[0-9a-f]{64}", digest),
                "Invalid checksum: " + name)
    return value


def inventory(root):
    require(root.is_dir() and not is_link(root), "Expected a real directory: " + str(root))
    result = {}
    for directory, dirs, files in os.walk(root):
        for name in dirs + files:
            p = Path(directory) / name
            require(not is_link(p), "Links/junctions are not supported: " + str(p))
        for name in files:
            p = Path(directory) / name
            require(p.is_file(), "Not a regular file: " + str(p))
            result[p.relative_to(root).as_posix()] = sha(p)
    return result


def read_json(path):
    require(path.is_file() and not is_link(path), "Missing or unsafe JSON file: " + str(path))
    with path.open(encoding="utf-8-sig") as f:
        return json.load(f)


def write_json(path, data):
    temp = path.with_name(path.name + ".tmp")
    temp.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")
    os.replace(temp, path)


def atomic_copy(source, target):
    temp = target.with_name(target.name + ".psmap-" + uuid.uuid4().hex + ".tmp")
    try:
        shutil.copy2(source, temp)
        os.replace(temp, target)
    finally:
        if temp.exists():
            temp.unlink()


def package_payload(package):
    m = read_json(package / "compatibility/manifest.json")
    require(m.get("schema") == 1 and m.get("polestar_version") == VERSION,
            "Unsupported package manifest/version.")
    require(m.get("core_path") == CORE and m.get("original_core_sha256") == ORIGINAL
            and m.get("patched_core_sha256") == PATCHED, "Unexpected compatibility patch metadata.")
    files = hash_map(m.get("files"))
    require(PATCH in files and files[PATCH] == PATCHED, "Compatibility patch is absent from manifest.")
    addon_files = {}
    for name, digest in files.items():
        require(name == PATCH or name.startswith(PREFIX), "Unexpected install payload: " + name)
        p = package.joinpath(*safe_relative(name).parts)
        require(p.is_file() and not is_link(p), "Missing or unsafe package file: " + name)
        require(sha(p) == digest, "Package checksum failed: " + name)
        if name.startswith(PREFIX):
            addon_files[name[len(PREFIX):]] = digest
    require(ADDON + ".toc" in addon_files, "Companion TOC missing from payload.")
    require(inventory(package / "AddOns" / ADDON) == addon_files,
            "Package contains unlisted, changed or missing addon files.")
    # Check parent components too: a symlinked compatibility folder is unsafe.
    for part in [package / "AddOns", package / "compatibility", package / "compatibility/Polestar-0.4.3.1"]:
        require(part.is_dir() and not is_link(part), "Unsafe package directory: " + str(part))
    return addon_files


def game_paths(path):
    raw = Path(path).expanduser().absolute()
    require(raw.is_dir() and not is_link(raw), "Select the real Interface/AddOns directory.")
    addons = raw.resolve()
    require(addons.name.lower() == "addons" and addons.parent.name.lower() == "interface",
            "Select Interface/AddOns, not the game folder or an individual addon.")
    for part in [addons / "Polestar", addons / "Polestar/Nav"]:
        require(part.is_dir() and not is_link(part), "Polestar is missing or uses an unsupported link: " + str(part))
    toc, core = addons / "Polestar/Polestar.toc", addons / CORE
    require(toc.is_file() and core.is_file() and not is_link(toc) and not is_link(core),
            "Polestar TOC or Nav.lua is missing/unsafe. Install the official full package first.")
    text = toc.read_text(encoding="utf-8-sig")
    versions = re.findall(r"^##\s*Version:\s*(.*?)\s*$", text, re.M)
    require(versions == [VERSION], "Requires Polestar " + VERSION + "; found " + repr(versions) + ". No files changed.")
    digest = sha(core)
    require(digest in (ORIGINAL, PATCHED), "Polestar Nav.lua has unknown changes. No files changed.")
    companion = addons / ADDON
    require(not companion.exists() or (companion.is_dir() and not is_link(companion)),
            "Existing companion is not a regular directory.")
    return addons, core, companion, digest


def install(package, selected, check=False):
    payload = package_payload(package)
    addons, core, companion, old_core = game_paths(selected)
    old_files = inventory(companion) if companion.exists() else None
    backup_base = addons.parent / BACKUPS
    require(not backup_base.exists() or (backup_base.is_dir() and not is_link(backup_base)),
            "Backup location is not a regular directory.")
    if check:
        print("Check passed: package verified; Polestar " + VERSION + " is compatible. No files changed.")
        return None
    stamp = datetime.datetime.now().astimezone().strftime("%Y%m%d-%H%M%S%z") + "-" + uuid.uuid4().hex[:8]
    backup = backup_base / stamp
    backup.mkdir(parents=True)
    (backup / "core").mkdir()
    shutil.copy2(core, backup / "core/Nav.lua")
    if old_files is not None:
        shutil.copytree(companion, backup / ADDON)
        require(inventory(backup / ADDON) == old_files, "Existing companion changed during backup; installation stopped.")
    require(sha(backup / "core/Nav.lua") == old_core, "Core changed during backup; installation stopped.")
    receipt = {"schema": 1, "status": "prepared", "addons": str(addons), "version": VERSION,
               "core_before_sha256": old_core, "core_installed_sha256": PATCHED,
               "addon_before": old_files, "addon_installed": payload}
    write_json(backup / "receipt.json", receipt)
    stage = addons / (".PSMapGPS-stage-" + uuid.uuid4().hex)
    moved = backup / "transaction-old-addon"
    changed_addon = False
    changed_core = False
    try:
        shutil.copytree(package / "AddOns" / ADDON, stage)
        require(inventory(stage) == payload, "Staged addon failed checksum validation.")
        # Recheck just before committing, including unrelated changes during copying.
        require(sha(core) == old_core, "Core changed during installation; installation stopped.")
        require((inventory(companion) if companion.exists() else None) == old_files,
                "Companion changed during installation; installation stopped.")
        if old_files is not None:
            os.replace(companion, moved)
        try:
            os.replace(stage, companion)
        except Exception:
            if moved.exists():
                os.replace(moved, companion)
            raise
        changed_addon = True
        atomic_copy(package / PATCH, core)
        changed_core = True
        require(inventory(companion) == payload and sha(core) == PATCHED, "Installed files failed verification.")
        receipt["status"] = "installed"
        write_json(backup / "receipt.json", receipt)
        if moved.exists():
            shutil.rmtree(moved)
    except Exception:
        # Only undo files that still match this transaction; never overwrite new edits.
        if changed_core and sha(core) == PATCHED:
            atomic_copy(backup / "core/Nav.lua", core)
        if changed_addon and companion.exists() and inventory(companion) == payload:
            shutil.rmtree(companion)
            if moved.exists():
                os.replace(moved, companion)
            elif old_files is not None:
                shutil.copytree(backup / ADDON, companion)
        receipt["status"] = "failed"
        write_json(backup / "receipt.json", receipt)
        raise
    finally:
        if stage.exists():
            shutil.rmtree(stage)
    print("Installed and verified. Start the game, then type /psmap.")
    print("Backup / rollback directory: " + str(backup))
    return backup


def rollback(selected, check=False):
    raw = Path(selected).expanduser().absolute()
    if raw.name == "receipt.json":
        raw = raw.parent
    require(raw.is_dir() and not is_link(raw), "Select a real backup directory or its receipt.json.")
    backup = raw.resolve()
    receipt = read_json(backup / "receipt.json")
    require(receipt.get("schema") == 1 and receipt.get("version") == VERSION,
            "Unsupported backup receipt.")
    require(receipt.get("status") in ("installed", "rolled-back"),
            "This transaction did not finish. Use its backup for manual recovery; nothing was changed.")
    if receipt["status"] == "rolled-back":
        print("This backup has already been rolled back. No files changed.")
        return
    addons, core, companion, current_core = game_paths(receipt["addons"])
    require(backup.parent == addons.parent / BACKUPS, "Backup is not beside the recorded Interface/AddOns directory.")
    require(not is_link(backup.parent), "Backup parent directory must not be a link/junction.")
    installed = hash_map(receipt.get("addon_installed"))
    previous = receipt.get("addon_before")
    if previous is not None:
        hash_map(previous)
    require(receipt.get("core_installed_sha256") == PATCHED
            and receipt.get("core_before_sha256") in (ORIGINAL, PATCHED), "Invalid core checksums in receipt.")
    require(current_core == PATCHED, "Core changed after installation; rollback refused without changing files.")
    require(companion.exists() and inventory(companion) == installed,
            "Companion changed after installation; rollback refused without changing files.")
    saved_core = backup / "core/Nav.lua"
    require(saved_core.is_file() and not is_link(saved_core) and not is_link(backup / "core")
            and sha(saved_core) == receipt["core_before_sha256"], "Core backup checksum failed.")
    if previous is not None:
        require(inventory(backup / ADDON) == previous, "Companion backup checksum failed.")
    if check:
        print("Rollback check passed. No files changed.")
        return
    stage = addons / (".PSMapGPS-restore-" + uuid.uuid4().hex)
    removed = backup / ("removed-installed-addon-" + uuid.uuid4().hex)
    try:
        if previous is not None:
            shutil.copytree(backup / ADDON, stage)
            require(inventory(stage) == previous, "Restore staging checksum failed.")
        os.replace(companion, removed)
        try:
            if previous is not None:
                os.replace(stage, companion)
            atomic_copy(saved_core, core)
        except Exception:
            if companion.exists() and previous is not None and inventory(companion) == previous:
                shutil.rmtree(companion)
            if not companion.exists():
                os.replace(removed, companion)
            raise
        require(sha(core) == receipt["core_before_sha256"], "Restored core failed verification.")
        receipt["status"] = "rolled-back"
        write_json(backup / "receipt.json", receipt)
        shutil.rmtree(removed)
    finally:
        if stage.exists():
            shutil.rmtree(stage)
    print("Rolled back. Previous companion and core state restored; other addons and account files were untouched.")


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("addons", nargs="?", help="Existing Interface/AddOns folder")
    parser.add_argument("--check", action="store_true", help="Verify without writing files (also works with --rollback)")
    parser.add_argument("--rollback", metavar="BACKUP", help="Restore a backup made by this installer")
    args = parser.parse_args(argv)
    try:
        require(not (args.addons and args.rollback), "Use an AddOns path or --rollback, not both.")
        if args.rollback:
            rollback(args.rollback, args.check)
        else:
            require(args.addons, "Provide the Interface/AddOns path. Run --help for examples.")
            install(Path(__file__).resolve().parent, args.addons, args.check)
        return 0
    except (InstallError, OSError, ValueError, KeyError) as exc:
        print("ERROR: " + str(exc), file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
