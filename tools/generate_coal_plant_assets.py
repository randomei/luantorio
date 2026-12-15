#!/usr/bin/env python3
"""Compatibility entry point for the Coal Power Plant model and optional turbine audio."""

import argparse
from pathlib import Path
import runpy
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

from tools.multiblock_modeler import ModelError
from tools.multiblock_modeler.cli import main as modeler
from tools.multiblock_modeler.install import replace_file, safe_path
from tools.multiblock_modeler.manifest import read_json
from tools.multiblock_modeler.pipeline import checksum


def audio(check):
    source = ROOT / "tools/machine_models/coal_power_plant"
    relative = "sounds/luantorio_coal_plant_turbine.ogg"
    destination = safe_path(ROOT, relative)
    expected = read_json(source / "baseline.json")["asset_sha256"][relative]
    with tempfile.TemporaryDirectory(prefix="luantorio-coal-audio-") as directory:
        generated = Path(directory) / destination.name
        runpy.run_path(str(source / "sound.py"))["build_sound"](generated)
        data = generated.read_bytes()
        if checksum(data) != expected:
            raise ModelError("the installed FFmpeg encoder produced different audio bytes; the original sound was preserved")
        current = destination.read_bytes() if destination.exists() else None
        if current != data:
            if check:
                raise ModelError(f"missing or changed {relative}")
            if current is not None:
                raise ModelError(f"{relative} differs from the original sound; preserve or move it before regenerating")
            replace_file(destination, data)
    print("Coal Power Plant turbine loop matches the pre-migration audio")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="compare assets without changing the mod")
    parser.add_argument("--sound", action="store_true", help="include the original turbine audio using FFmpeg")
    opts = parser.parse_args()
    args = ["build", "coal_power_plant"] + (["--check"] if opts.check else [])
    result = modeler(args)
    if result == 0 and opts.sound:
        try:
            audio(opts.check)
        except (OSError, ModelError, subprocess.CalledProcessError) as error:
            print(f"Coal Power Plant audio: {error}", file=sys.stderr)
            return 1
    return result


if __name__ == "__main__":
    raise SystemExit(main())
