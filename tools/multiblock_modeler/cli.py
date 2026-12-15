"""Command-line workflow for authoring, verifying and previewing multiblock models."""

import argparse
from pathlib import Path
import sys
import tempfile

from . import ModelError, PROJECT
from .install import differences, install, installation_lock, inventory, replace_file, safe_path
from .manifest import load, read_json, text
from .pipeline import build, checksum, json_bytes
from .preview import OVERLAYS, VIEWS, Scene
from .validation import NO_LUAC, compare_runtime, inspect

SOURCES = PROJECT / "tools/machine_models"


def absolute(path):
    path = path.absolute()
    if any(p.is_symlink() for p in (path, *path.parents)):
        raise ModelError(f"{path}: symlink paths are forbidden")
    return path.resolve()


def arguments(argv):
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    create = commands.add_parser("create", help="create an incomplete machine source scaffold")
    create.add_argument("machine")
    create.add_argument("--source-dir", type=Path, default=SOURCES)
    for name in ("build", "validate", "preview", "all"):
        command = commands.add_parser(name, help={
            "build": "compile and safely install visual assets", "validate": "inspect installed assets",
            "preview": "render the actual exported meshes", "all": "build, validate and preview",
        }[name])
        command.add_argument("machine")
        command.add_argument("--manifest", type=Path, help="trusted alternative manifest and adjacent model.py")
        command.add_argument("--output", type=Path, default=PROJECT, help="mod or fixture asset root")
        command.add_argument("--runtime-definition", type=Path, help="structured export from the real Luanti registry")
        command.add_argument("--json", action="store_true", help="emit a JSON report")
        if name in ("build", "all"):
            command.add_argument("--check", action="store_true", help="compare staged output without writing into the project")
        if name in ("preview", "all"):
            command.add_argument("--preview-dir", type=Path, help="PNG destination (default .modeler/previews/MACHINE)")
            command.add_argument("--view", choices=VIEWS, action="append", help="limit views, repeat to select more")
            command.add_argument("--orientation", type=int, choices=range(4), help="limit previews to a single facedir")
            command.add_argument("--overlay", choices=sorted(OVERLAYS), action="append")
            command.add_argument("--size", type=int, choices=range(128, 1601), metavar="128–1600")
            command.add_argument("--exploded", action="store_true", help="add an exploded cell view")
    return parser.parse_args(argv)


def scaffold(opts):
    source_dir = absolute(opts.source_dir)
    directory = source_dir / opts.machine
    if directory.exists() or directory.is_symlink():
        raise ModelError(f"{directory}: source already exists; choose a different machine ID")
    directory.mkdir(parents=True)
    manifest = {
        "scaffold": True, "schema_version": 1, "id": opts.machine, "namespace": "luantorio",
        "structure_version": 1, "controller": {"node": "FILL_IN"},
        "layers": [], "symbols": {}, "texture": {"atlas_size": 64},
        "export": {"format": "obj", "asset_prefix": "luantorio_" + opts.machine.replace("-", "_"),
                   "lua_file": opts.machine.replace("-", "_") + "_geometry.lua"},
    }
    (directory / "manifest.json").write_bytes(json_bytes(manifest))
    (directory / "model.py").write_text(
        '"""Supply geometry after entering the approved construction pattern in manifest.json."""\n\n'
        "from tools.multiblock_modeler.primitives import box\n\n\n"
        "def build_model(context):\n"
        "    model = context.new_model()\n"
        '    # Example cell-centered block. Adapt or remove it after choosing the layout.\n'
        '    box(model, (-.4, -.5, -.4, .4, .3, .4), "steel")\n'
        "    return model\n", encoding="utf-8")
    print(f"Created {directory}. Enter the controller and pattern, then remove the scaffold flag.")


def compile_assets(root, manifest, opts):
    with tempfile.TemporaryDirectory(prefix="luantorio-modeler-") as directory:
        staging = Path(directory)
        report = build(manifest, staging)
        stats = inspect(staging, manifest, report)
        report["statistics"] = dict(stats, warnings=[message for message in stats["warnings"] if message != NO_LUAC])
        location = staging / manifest.report_path
        location.parent.mkdir()
        location.write_bytes(json_bytes(report))
        if opts.runtime_definition:
            compare_runtime(manifest, opts.runtime_definition, report["parts"])
            stats = dict(stats, validation="runtime compared")
        if opts.check:
            stale = differences(root, staging, manifest, report)
            if stale:
                raise ModelError("check found differences:\n  " + "\n  ".join(stale))
        else:
            stats["changed_files"] = install(root, staging, manifest, report)
        return report, stats


def preview_images(root, manifest, report, opts):
    scene = Scene(root, manifest, report)
    size = opts.size or manifest.raw.get("preview", {}).get("size", 640)
    rotation = opts.orientation or 0
    views = opts.view or list(VIEWS)
    images = {f"{view}.png": scene.render(view, rotation, size, opts.overlay or ()) for view in views}
    if not opts.view and opts.orientation is None:
        for i in range(4):
            images[f"rotation_{i}.png"] = images["isometric.png"] if i == 0 else scene.render("isometric", i, size)
        for overlay in sorted(OVERLAYS):
            images[f"{overlay}.png"] = scene.render("isometric", rotation, size, (overlay,))
    if any("active_node" in part for part in report["parts"]):
        images["active.png"] = scene.render("isometric", rotation, size, active=True)
    if opts.exploded:
        images["exploded.png"] = scene.render("isometric", rotation, size, ("segments", "ports"), explode=True)
    target = absolute(opts.preview_dir or root / ".modeler/previews" / manifest.id)
    with installation_lock(target):
        index = safe_path(target, ".modeler/preview.json")
        prior = read_json(index) if index.exists() else {}
        if prior and prior.get("machine") != manifest.id:
            raise ModelError(f"{target}: preview destination belongs to another machine")
        owned = prior.get("files", {})
        for name in images:
            path = safe_path(target, name)
            if path.exists() and name not in owned:
                raise ModelError(f"{path}: refusing to overwrite an unowned preview")
        for name, image in images.items():
            path = safe_path(target, name)
            replace_file(path, image)
            owned[name] = checksum(image)
        replace_file(index, json_bytes({"machine": manifest.id, "files": owned}))
    return list(images)


def main(argv=None):
    opts = arguments(argv)
    try:
        text(opts.machine, "machine")
        if opts.command == "create":
            scaffold(opts)
            return 0
        source = absolute(opts.manifest) if opts.manifest else SOURCES / opts.machine / "manifest.json"
        root = absolute(opts.output)
        manifest = load(source)
        if manifest.id != opts.machine:
            raise ModelError(f"{source}: machine ID is {manifest.id}, expected {opts.machine}")
        if opts.command in {"build", "all"}:
            report, stats = compile_assets(root, manifest, opts)
        else:
            report = inventory(safe_path(root, manifest.report_path))
            stats = inspect(root, manifest, report, opts.runtime_definition)
        if opts.command in {"preview", "all"} and not getattr(opts, "check", False):
            stats["previews"] = preview_images(root, manifest, report, opts)
        if opts.json:
            sys.stdout.write(json_bytes(stats).decode())
        else:
            print(f"{manifest.id}: {stats['validation']} validation passed, {stats['physical_cells']} cells, "
                  f"{stats['mesh_files']} meshes, {stats['triangles']} triangles")
            for warning in stats["warnings"]:
                print(f"WARNING: {warning}", file=sys.stderr)
            if "previews" in stats:
                print(f"Rendered {len(stats['previews'])} previews")
        return 0
    except (ModelError, OSError, UnicodeError, KeyError, TypeError, AttributeError) as error:
        message = f"{opts.machine} {opts.command}: {error}"
        if getattr(opts, "json", False):
            sys.stdout.write(json_bytes({"machine": opts.machine, "valid": False, "errors": [message],
                                         "warnings": []}).decode())
        else:
            print(f"ERROR: {message}", file=sys.stderr)
        return 1
