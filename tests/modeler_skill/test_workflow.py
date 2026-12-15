"""Deterministic workflow evidence for the Skill's disposable fixtures."""

import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
from urllib.parse import unquote

from tools.multiblock_modeler.manifest import load

ROOT = Path(__file__).resolve().parents[2]
SKILL = ROOT / ".agents/skills/luantorio-multiblock-modeler"
FIXTURE = ROOT / "tests/modeler/fixtures/service_module"
PLANT_REPORT = ROOT / ".modeler/coal_power_plant.json"

MODEL = '''"""Disposable service bay visualization for the skill workflow check."""
from tools.multiblock_modeler.industrial_parts import control_panel, electrical_connector
from tools.multiblock_modeler.primitives import beveled_box, box, cylinder


def build_model(context):
    model = context.new_model()
    model.group = "continuous base and access deck"
    box(model, (-.44, -.50, -.36, 2.43, -.31, .36), "dark_steel")
    box(model, (-.37, -.50, .31, .37, -.32, 1.39), "steel")
    model.group = "controller and service cabinet"
    beveled_box(model, (-.32, -.31, -.26, .29, .35, .29), "steel", .06, edge="brass")
    control_panel(model, (-.025, .04, -.276), .47, .31, .062)
    box(model, (-.22, .37, -.24, .20, .43, -.18), "brass", collision=False)
    beveled_box(model, (-.34, -.33, .64, .29, .31, 1.32), "dark_steel", .06, edge="steel")
    model.group = "supply conduit"
    cylinder(model, 0, .30, 1.73, (.045, 0), .22, "steel", end="brass", smooth=True)
    cylinder(model, 0, .64, .73, (.045, 0), .249, "brass")
    cylinder(model, 0, 1.34, 1.43, (.045, 0), .249, "brass")
    beveled_box(model, (1.61, -.31, -.28, 2.28, .31, .28), "dark_steel", .048, edge="steel")
    electrical_connector(model, 0, (2.37, .02, 0), .26, .165, housing="brass", contact="insulation")
    return model
'''


def hash_file(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


class Workflows(unittest.TestCase):
    def setUp(self):
        self.temp = self.enterContext(tempfile.TemporaryDirectory())
        self.root = Path(self.temp)
        self.source = self.root / "source"
        self.output = self.root / "assets"
        self.previews = self.root / "previews"
        shutil.copytree(FIXTURE, self.source, ignore=shutil.ignore_patterns("__pycache__"))

    def command(self, name, *flags, machine="service_module", okay=True, env=None):
        args = [sys.executable, "-B", "-m", "tools.multiblock_modeler", name, machine]
        if machine == "service_module":
            args += ["--manifest", str(self.source / "manifest.json"), "--output", str(self.output)]
        run = subprocess.run([*args, *map(str, flags)], cwd=ROOT, env=env, text=True,
                             capture_output=True, timeout=30)
        self.assertEqual(run.returncode == 0, okay, run.stdout + run.stderr)
        return run

    def test_metadata_and_links(self):
        files = sorted(p.relative_to(SKILL).as_posix() for p in SKILL.rglob("*") if p.is_file())
        self.assertEqual(files, ["SKILL.md", "agents/openai.yaml", "references/design-workflow.md",
                                 "references/quality-gates.md", "references/reference-models.md",
                                 "references/runtime-integration.md", "references/visual-style.md"])
        self.assertIn("allow_implicit_invocation: true", (SKILL / "agents/openai.yaml").read_text())
        for path in SKILL.rglob("*.md"):
            for target in re.findall(r"\]\(([^ )]+)\)", path.read_text()):
                if not target.startswith("https://"):
                    self.assertTrue((path.parent / unquote(target.split("#", 1)[0])).exists(), (path, target))

    def test_a_review_keeps_production_read_only(self):
        production = json.loads(PLANT_REPORT.read_text())["files"]
        observed = {name: hash_file(ROOT / name) for name in production}
        inventory = hash_file(PLANT_REPORT)
        self.command("validate", machine="coal_power_plant")
        self.command("preview", "--preview-dir", self.previews, "--view", "front", "--size", "128",
                     machine="coal_power_plant")
        self.command("build", "--check", machine="coal_power_plant")
        self.assertTrue((self.previews / "front.png").is_file())
        self.assertEqual(observed, {name: hash_file(ROOT / name) for name in production})
        self.assertEqual(hash_file(PLANT_REPORT), inventory)

    def test_b_create_and_validate_a_new_disposable_model(self):
        source = self.source / "model.py"
        original = hash_file(source)
        source.write_text(MODEL)
        self.assertNotEqual(hash_file(source), original)
        result = self.command("all", "--preview-dir", self.previews, "--size", "192", "--json")
        report = json.loads(result.stdout)
        self.assertEqual((report["physical_cells"], report["formed_mappings"]), (4, 6))
        self.assertEqual(report["validation"], "static")
        self.assertTrue(all((self.previews / f"rotation_{i}.png").is_file() for i in range(4)))
        self.command("validate")
        self.command("build", "--check")
        self.assertEqual(hash_file(FIXTURE / "model.py"), original)

    def test_c_corruption_is_detected_before_repair(self):
        self.command("build")
        path = next((self.output / "models").glob("*.obj"))
        clean = path.read_bytes()
        broken = clean + b"v 1.2 0 0\n"
        path.write_bytes(broken)
        self.assertIn("checksum mismatch", self.command("validate", okay=False).stderr)
        self.assertEqual(path.read_bytes(), broken)
        self.assertIn("changed", self.command("build", "--check", okay=False).stderr)
        self.command("build")
        self.assertEqual(path.read_bytes(), clean)
        self.command("validate")

    def runtime_schema(self):
        return load(self.source / "manifest.json").runtime_definition()

    def test_d_detects_wrong_visual_port_rotation(self):
        self.command("build")
        approved = self.runtime_schema()
        fake_runtime = self.root / "runtime-incorrect-rotation.json"
        port = next(p for p in approved["variants"] if p["offset"] == [2, 0, 0])
        self.assertEqual(port["rotation_offset"], 1)
        port["rotation_offset"] = 2
        fake_runtime.write_text(json.dumps(approved))
        result = self.command("validate", "--runtime-definition", fake_runtime, okay=False)
        self.assertIn("runtime definition mismatch for service_module.variants", result.stderr)
        port = next(p for p in self.runtime_schema()["variants"] if p["offset"] == [2, 0, 0])
        self.assertEqual(port["rotation_offset"], 1)
        self.command("preview", "--preview-dir", self.previews, "--overlay", "ports", "--size", "128")
        self.assertTrue(all((self.previews / f"rotation_{i}.png").exists() for i in range(4)))

    def test_e_logical_face_drift_blocks_installation(self):
        path = self.source / "manifest.json"
        original = path.read_bytes()
        fake_runtime = self.root / "runtime-incorrect-face.json"
        definition = self.runtime_schema()
        definition["symbols"]["I"]["face"] = "back"
        fake_runtime.write_text(json.dumps(definition))
        result = self.command("build", "--runtime-definition", fake_runtime, okay=False)
        self.assertIn("runtime definition mismatch for service_module.symbols", result.stderr)
        self.assertFalse(self.output.exists())
        self.assertEqual(path.read_bytes(), original)

    def test_f_build_and_preview_without_luanti_client(self):
        bin_dir = self.root / "empty-bin"
        bin_dir.mkdir()
        env = os.environ | {"PATH": str(bin_dir)}
        self.assertIsNone(shutil.which("luanti", path=env["PATH"]))
        result = self.command("all", "--json", "--preview-dir", self.previews,
                              "--size", "128", "--view", "top", env=env)
        self.assertEqual(json.loads(result.stdout)["validation"], "static")
        self.assertTrue((self.previews / "top.png").is_file())

    def test_g_bad_geometry_cannot_expand_the_approved_pattern(self):
        self.command("build")
        inventory = self.output / ".modeler/service_module.json"
        observed = hash_file(inventory)
        approved = self.source / "manifest.json"
        reference = hash_file(approved)
        (self.source / "model.py").write_text(MODEL.replace(
            "return model", 'box(model, (2.4, -.1, -.1, 3.2, .1, .1), "steel")\n    return model'))
        self.assertIn("outside occupied footprint", self.command("build", okay=False).stderr)
        self.assertEqual(hash_file(inventory), observed)
        self.assertEqual(hash_file(approved), reference)

    def test_h_unowned_output_is_preserved(self):
        self.output.mkdir()
        asset = self.output / "service_module_geometry.lua"
        old = b"-- unowned developer resource\n"
        asset.write_bytes(old)
        self.assertIn("existing asset is unowned", self.command("build", okay=False).stderr)
        self.assertEqual(asset.read_bytes(), old)


if __name__ == "__main__":
    unittest.main()
