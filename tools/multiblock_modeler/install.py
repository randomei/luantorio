"""Ownership-aware asset installation with staging, preflight and rollback."""

from contextlib import contextmanager
import fcntl
import os
from pathlib import Path
import re
import tempfile

from . import ModelError
from .manifest import read_json, relative_path
from .pipeline import checksum

HASH = re.compile(r"[0-9a-f]{64}\Z")


def safe_path(root, name):
    relative_path(name, "asset path")
    path = root
    for part in Path(name).parts:
        path = path / part
        if path.is_symlink():
            raise ModelError(f"{path}: symlink asset paths are forbidden")
        if path.exists() and not (path.is_dir() if path != root / name else path.is_file()):
            raise ModelError(f"{path}: unexpected filesystem object")
    return path


def asset_allowed(path, prefix):
    relative_path(path, "inventory path")
    value = Path(path)
    if len(value.parts) == 1:
        return bool(re.fullmatch(r"[a-zA-Z0-9_]+_geometry\.lua", value.name))
    expected = {"models": ".obj", "textures": ".png"}.get(value.parts[0])
    return value.name.startswith(prefix + "_") and value.suffix == expected


def inventory(path):
    report = read_json(path)
    if not isinstance(report, dict) or report.get("format") != 1 or report.get("machine") != path.stem:
        raise ModelError(f"{path}: invalid generated inventory identity")
    files, prefix = report.get("files"), report.get("asset_prefix")
    if not isinstance(files, dict) or not isinstance(prefix, str) or not re.fullmatch(r"[a-zA-Z0-9_]+", prefix):
        raise ModelError(f"{path}: invalid inventory")
    for item, digest in files.items():
        if not asset_allowed(item, prefix) or not isinstance(digest, str) or not HASH.fullmatch(digest):
            raise ModelError(f"{path}: invalid inventory entry {item}")
    return report


def lock_root(root):
    root.mkdir(parents=True, exist_ok=True)
    location = safe_path(root, ".modeler/.install.lock")
    location.parent.mkdir(exist_ok=True)
    return location


@contextmanager
def installation_lock(root):
    lock = lock_root(root)
    fd = os.open(lock, os.O_CREAT | os.O_RDWR | os.O_NOFOLLOW, 0o600)
    with os.fdopen(fd, "wb") as file:
        fcntl.flock(file, fcntl.LOCK_EX)
        yield


def replace_file(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as file:
        temp = Path(file.name)
        try:
            file.write(data)
            file.flush()
            os.fchmod(file.fileno(), (path.stat().st_mode & 0o777) if path.exists() else 0o644)
            os.replace(temp, path)
        finally:
            temp.unlink(missing_ok=True)


def differences(root, staging, manifest, report):
    expected = (*report["files"], manifest.report_path)
    changed = []
    for name in expected:
        installed = safe_path(root, name)
        if not installed.is_file():
            changed.append(f"missing {name}")
        elif installed.read_bytes() != (staging / name).read_bytes():
            changed.append(f"changed {name}")
    installed_report = safe_path(root, manifest.report_path)
    if installed_report.exists():
        previous = inventory(installed_report)
        changed.extend(f"stale {name}" for name in sorted(previous["files"].keys() - report["files"].keys()))
    return changed


def install(root, staging, manifest, report):
    own = manifest.report_path
    with installation_lock(root):
        previous_path = safe_path(root, own)
        previous = inventory(previous_path)["files"] if previous_path.exists() else {}
        others, wanted = {}, set(report["files"])
        for path in sorted(previous_path.parent.glob("*.json")):
            if path != previous_path:
                other = inventory(safe_path(root, path.relative_to(root).as_posix()))
                for name in other["files"]:
                    if name in others or name in previous or name in wanted:
                        raise ModelError(f"{name}: ambiguous output ownership involving {other['machine']}")
                    others[name] = other["machine"]
        adopted = {}
        if fixture := manifest.raw["export"].get("baseline"):
            adopted = read_json(manifest.path.with_name(fixture))["asset_sha256"]
        changes = {}
        for name, expected in report["files"].items():
            target = safe_path(root, name)
            data = target.read_bytes() if target.exists() else None
            if data is not None and name not in previous and adopted.get(name) != checksum(data):
                raise ModelError(f"{name}: existing asset is unowned; choose a different output path")
            if data is None or checksum(data) != expected:
                changes[name] = (data, (staging / name).read_bytes())
        for name in sorted(previous.keys() - wanted):
            target = safe_path(root, name)
            if target.exists():
                data = target.read_bytes()
                if checksum(data) != previous[name]:
                    raise ModelError(f"{name}: obsolete owned asset was modified; review it before removing")
                changes[name] = (data, None)
        old_report = previous_path.read_bytes() if previous_path.exists() else None
        new_report = (staging / own).read_bytes()
        if old_report != new_report:
            changes[own] = (old_report, new_report)

        changed = []
        try:
            for name, (_, data) in changes.items():
                target = safe_path(root, name)
                if data is None:
                    target.unlink()
                else:
                    replace_file(target, data)
                changed.append(name)
        except (OSError, ModelError, KeyboardInterrupt) as error:
            failed = []
            for name in reversed(changed):
                old, _ = changes[name]
                try:
                    target = safe_path(root, name)
                    if old is None:
                        target.unlink(missing_ok=True)
                    else:
                        replace_file(target, old)
                except (OSError, ModelError) as rollback_error:
                    failed.append(f"{name}: {rollback_error}")
            message = f"installation failed: {error}"
            if failed:
                message += "; rollback incomplete: " + "; ".join(failed)
            raise ModelError(message) from error
        return len(changed)
