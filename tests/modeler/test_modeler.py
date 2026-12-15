"""Offline geometry, compatibility and filesystem regression tests."""

from copy import deepcopy
from io import BytesIO
from pathlib import Path
from tempfile import TemporaryDirectory
import json
import re
import shutil
import subprocess
import sys
import unittest
from unittest.mock import patch

from PIL import Image

from tools.multiblock_modeler import ModelError, PROJECT
from tools.multiblock_modeler.collision import build as nodeboxes
from tools.multiblock_modeler.export import read_obj
from tools.multiblock_modeler.geometry import Model, normal
from tools.multiblock_modeler.industrial_parts import (control_panel, fluid_connector, item_feed_opening,
                                                       ribbed_housing, support, ventilation_grille)
from tools.multiblock_modeler.install import install, replace_file
from tools.multiblock_modeler.manifest import load
from tools.multiblock_modeler.mesh_splitter import area, split
from tools.multiblock_modeler.pattern import parse, rotate
from tools.multiblock_modeler.pipeline import build, checksum, json_bytes
from tools.multiblock_modeler.preview import Scene
from tools.multiblock_modeler.primitives import beveled_box, box, cylinder, panel, pipe
from tools.multiblock_modeler.texture_atlas import Atlas
from tools.multiblock_modeler.validation import compare_runtime, inspect

REFERENCE = PROJECT / "tools/machine_models/coal_power_plant"
FIXTURE = Path(__file__).parent / "fixtures/service_module"
BASE = {"B": {"role": "casing", "nodes": ["luantorio:industrial_casing"]}}


class Temporary(unittest.TestCase):
    def setUp(self):
        self.temp = self.enterContext(TemporaryDirectory())
        self.root = Path(self.temp)

    def cli(self, *args, okay=True, cwd=PROJECT):
        result = subprocess.run([sys.executable, "-B", "-m", "tools.multiblock_modeler", *map(str, args)],
                                cwd=cwd, text=True, capture_output=True)
        self.assertEqual(result.returncode == 0, okay, result.stderr + result.stdout)
        return result


class ManifestTests(Temporary):
    def test_reference_pattern(self):
        manifest = load(REFERENCE / "manifest.json")
        pattern = manifest.pattern
        self.assertEqual(pattern.size, (3, 3, 3))
        self.assertEqual((len(pattern.members), len(pattern.air), pattern.checked), (24, 3, 27))
        self.assertEqual(set(pattern.air), {(1, 1, 0), (0, 1, 2), (1, 1, 2)})
        self.assertEqual(pattern.quantities[("luantorio:industrial_casing",)], 9)
        self.assertEqual(pattern.quantities[("luantorio:refractory_casing",)], 8)
        self.assertEqual({cell.port["port_id"]: p for p, cell in pattern.members.items() if cell.port},
                         {"coal_input": (-1, 0, 0), "water_input": (-1, 0, 2), "power": (1, 0, 2)})

    def test_asymmetric_pattern(self):
        manifest = load(FIXTURE / "manifest.json")
        pattern = manifest.pattern
        self.assertEqual(pattern.size, (3, 1, 2))
        self.assertEqual(pattern.air, ((1, 0, 1),))
        self.assertEqual(pattern.ignored, ((2, 0, 1),))
        self.assertEqual(len(pattern.members[(1, 0, 0)].nodes), 2)
        self.assertEqual(len(manifest.variants), 6)
        for r, (position, direction) in enumerate((((2, 0, 0), (1, 0, 0)), ((0, 0, -2), (0, 0, -1)),
                                                   ((-2, 0, 0), (-1, 0, 0)), ((0, 0, 2), (0, 0, 1)))):
            self.assertEqual(pattern.oriented(r)[position][1], direction)
            self.assertEqual(rotate(position, 4 - r), (2, 0, 0))

    def test_schema_rejections(self):
        raw = json.loads((FIXTURE / "manifest.json").read_text())
        path = self.root / "manifest.json"
        cases = [
            ("schema_version", lambda m: m.update(schema_version=9), "schema_version"),
            ("controller", lambda m: m.pop("controller"), "controller"),
            ("controller name", lambda m: m["controller"].update(node="unqualified"), "controller.node"),
            ("id", lambda m: m.update(id="../escape"), "id"),
            ("no anchor", lambda m: m.update(layers=[["BBI", "B._"]]), "exactly one"),
            ("two anchors", lambda m: m.update(layers=[["CCI", "B._"]]), "exactly one"),
            ("unknown symbol", lambda m: m.update(layers=[["CDI", "B._"]]), "unknown symbol"),
            ("depth", lambda m: m.update(layers=[["CBI"], ["B._", "CBI"]]), "inconsistent depth"),
            ("width", lambda m: m.update(layers=[["CBI", "B."]]), "inconsistent width"),
            ("role", lambda m: m["symbols"]["I"].update(role="coolant"), "unsupported member role"),
            ("duplicate port", lambda m: m.update(layers=[["CBI", "B.I"]]), "duplicate port_id"),
            ("facing inside", lambda m: m["symbols"]["I"].update(face="left"), "points into"),
            ("offset", lambda m: m["export"]["variants"][0].update(offset=[1.5, 0, 0]), "offset"),
            ("rotation", lambda m: m["export"]["variants"][0].update(rotation_offset=4), "rotation_offset"),
            ("atlas", lambda m: m["texture"].update(atlas_size=48), "atlas_size"),
            ("filename", lambda m: m["export"].update(lua_file="../x_geometry.lua"), "unsafe output path"),
            ("asset path", lambda m: m["export"].update(models_dir="textures/x"), "inside models"),
            ("anchor", lambda m: m["connector_anchors"].update(supply=[2.5, 5, 0]), "outward cell boundary"),
        ]
        for label, change, error in cases:
            with self.subTest(label=label):
                m = deepcopy(raw)
                change(m)
                path.write_bytes(json_bytes(m))
                with self.assertRaisesRegex(ModelError, error):
                    load(path)

    def test_runtime_limits(self):
        with self.assertRaisesRegex(ModelError, "16"):
            parse([["C" + "B" * 16]], "x:controller", BASE)
        layer = ["B" * 16] * 16
        with self.assertRaisesRegex(ModelError, "512"):
            parse([["C" + "B" * 15] + layer[1:], layer, layer], "x:controller", BASE)

    def test_runtime_comparison(self):
        manifest = load(FIXTURE / "manifest.json")
        path = self.root / "lua.json"
        expected = manifest.runtime_definition()
        path.write_bytes(json_bytes(expected))
        compare_runtime(manifest, path)
        expected["symbols"]["I"]["face"] = "back"
        path.write_bytes(json_bytes(expected))
        with self.assertRaisesRegex(ModelError, "runtime definition mismatch.*symbols"):
            compare_runtime(manifest, path)


class GeometryTests(unittest.TestCase):
    def test_transforms_and_winding(self):
        model = Model()
        box(model, (-.25, -.25, -.25, .25, .25, .25), "steel")
        self.assertEqual(len(model.faces), 6)
        self.assertEqual(normal(*model.faces[0].points[:3]), (0, 0, -1))
        scaled = model.scaled((-2, 1, 1))
        self.assertEqual(normal(*scaled.faces[0].points[:3]), (0, 0, -1))
        moved = scaled.rotated((0, 1, 0), 90).translated((2, 0, 1))
        self.assertAlmostEqual(moved.bounds[0], 1.75)
        self.assertAlmostEqual(moved.bounds[5], 1.5)
        self.assertEqual(len(Model().combine(moved).combine(model).faces), 12)

    def test_primitives_can_be_split(self):
        cases = [
            lambda m: beveled_box(m, (-.4, -.4, -.4, .4, .4, .4), "steel", .04),
            lambda m: cylinder(m, 2, -.3, .3, (0, 0), .25, "steel", end="steel", smooth=True),
            lambda m: cylinder(m, 1, -.3, .3, (0, 0), .25, "steel", bore=.16, inner_material="steel"),
            lambda m: cylinder(m, 0, -.3, .3, (0, 0), .25, "steel", end_radius=.12, end="steel"),
            lambda m: pipe(m, [(-.32, 0, 0), (.28, 0, 0)], .05, "steel"),
            lambda m: pipe(m, [(-.32, 0, 0), (.28, 0, 0), (.28, .29, .20)], .05, "steel"),
            lambda m: panel(m, (0, 0, 0), .5, .5, "steel"),
            lambda m: control_panel(m, (0, 0, 0), .5, .35, .1),
            lambda m: ventilation_grille(m, (0, 0, 0), .5, .35, .1),
            lambda m: ribbed_housing(m, 2, (0, 0, 0), .55, .25),
            lambda m: fluid_connector(m, 1, (0, 0, 0), .55, .25, .16),
            lambda m: item_feed_opening(m, (0, 0, 0), .4, .4, .4),
            lambda m: support(m, (0, 0, 0), .4, .4, .4),
        ]
        for i, make in enumerate(cases):
            with self.subTest(primitive=i):
                model = Model()
                make(model)
                pattern = parse([["C"]], "x:c", {})
                results = split(model, pattern, {f.material for f in model.faces})
                self.assertGreater(len(results[(0, 0, 0)]), 0)

    def test_multiaxis_clipping_preserves_uv_normals_and_area(self):
        model = Model()
        model.face(((-.4, 0, -.4), (.9, 0, -.4), (.9, 0, .9), (-.4, 0, .9)), "steel",
                   normals=((0, 1, 0), (.2, 1, 0), (.2, 1, .2), (0, 1, .2)))
        pieces = split(model, parse([["CB", "BB"]], "x:c", BASE), {"steel"})
        self.assertEqual(set(pieces), {(0, 0, 0), (1, 0, 0), (0, 0, 1), (1, 0, 1)})
        self.assertAlmostEqual(sum(area(tri.corners) for p in pieces.values() for tri in p), 1.69)
        for triangles in pieces.values():
            for tri in triangles:
                for v in tri.corners:
                    self.assertAlmostEqual(v.uv[0], (v.pos[0] + .4) / 1.3)
                    self.assertAlmostEqual(v.uv[1], (v.pos[2] + .4) / 1.3)
                    self.assertGreater(v.normal[1], .9)

    def test_coplanar_and_explicit_cells(self):
        model = Model()
        box(model, (-.5, -.2, -.2, .5, .2, .2), "steel")
        local = Model()
        box(local, (-.2, -.1, -.1, .2, .1, .1), "steel")
        model.explicit_cell((-1, 0, 0), local)
        pieces = split(model, parse([["BC"]], "x:c", BASE), {"steel"})
        self.assertEqual(len(pieces[(0, 0, 0)]), 12)
        self.assertEqual(len(pieces[(-1, 0, 0)]), 12)
        self.assertTrue(any(all(v.pos[0] == -.5 for v in tri.corners) for tri in pieces[(0, 0, 0)]))

    def test_inward_boundary_and_concave_faces(self):
        boundary = Model()
        panel(boundary, (.5, 0, 0), .4, .4, "steel", u=(0, 0, 1), v=(0, 1, 0))
        result = split(boundary, parse([["C_"]], "x:c", BASE), {"steel"})
        self.assertEqual(len(result[(0, 0, 0)]), 2)
        concave = Model()
        points = ((-.4, 0, -.4), (.4, 0, -.4), (.4, 0, 0),
                  (0, 0, 0), (0, 0, .4), (-.4, 0, .4))
        concave.face(points, "steel", tuple((x + .5, z + .5) for x, _, z in points))
        result = split(concave, parse([["C"]], "x:c", {}), {"steel"})
        self.assertEqual(len(result[(0, 0, 0)]), 4)
        self.assertAlmostEqual(sum(area(tri.corners) for tri in result[(0, 0, 0)]), .48)

    def test_rejects_forbidden_space_and_degenerate_face(self):
        for row, end, diagnostic in (("C.B", 1.7, "required air"), ("C_B", 1.7, "ignored cell"),
                                     ("CB", 1.7, "outside occupied footprint")):
            model = Model()
            box(model, (-.2, -.2, -.2, end, .2, .2), "steel")
            with self.subTest(row=row), self.assertRaisesRegex(ModelError, diagnostic):
                split(model, parse([[row]], "x:c", BASE), {"steel"})
        model = Model()
        model.face(((0, 0, 0), (.1, 0, 0), (.2, 0, 0)), "steel")
        with self.assertRaisesRegex(ModelError, "degenerate"):
            split(model, parse([["C"]], "x:c", BASE), {"steel"})


class ExportTests(Temporary):
    def test_two_clean_builds_and_reference_asset_equality(self):
        for source in (REFERENCE, FIXTURE):
            with self.subTest(source=source.name):
                manifest = load(source / "manifest.json")
                first = self.root / (source.name + "-one")
                second = self.root / (source.name + "-second")
                moved = self.root / ("different-source-" + source.name)
                shutil.copytree(source, moved)
                reports = [build(manifest, first), build(load(moved / "manifest.json"), second)]
                self.assertEqual(json_bytes(reports[0]), json_bytes(reports[1]))
                for name in reports[0]["files"]:
                    self.assertEqual((first / name).read_bytes(), (second / name).read_bytes())
                stats = inspect(first, manifest, reports[0])
                self.assertEqual(stats["physical_cells"], len(manifest.pattern.members))
                if source == REFERENCE:
                    baseline = json.loads((REFERENCE / "baseline.json").read_text())
                    self.assertEqual(stats["triangles"], 2460)
                    for name, old in baseline["asset_sha256"].items():
                        path = first / name
                        if name.endswith((".obj", ".png")):
                            self.assertEqual(checksum(path.read_bytes()), old, name)
                        if name in baseline["png"]:
                            with Image.open(path) as im:
                                self.assertEqual(checksum(im.convert("RGBA").tobytes()), baseline["png"][name]["rgba_sha256"])

    def test_atlas_sizes_padding_and_active(self):
        for size in (32, 64, 128, 256):
            config = {"atlas_size": size, "padding": 2, "active_variant": True}
            atlas = Atlas(config, {}, {"panel", "steel", "electrum"})
            outputs = atlas.exports()
            self.assertEqual(outputs, atlas.exports())
            self.assertNotEqual(outputs["atlas"], outputs["atlas_active"])
            with Image.open(BytesIO(outputs["atlas"])) as image:
                self.assertEqual(image.size, (size, size))
                x, y, _, _ = atlas.regions["panel"]
                self.assertEqual(image.getpixel((x, y)), image.getpixel((x - 1, y - 1)))
                self.assertGreater(atlas.uv("panel", (0, 0))[0], x / size)
        with self.assertRaisesRegex(ModelError, "unknown atlas materials"):
            Atlas({}, {}, {"misspelled"})

    def test_collision_overrides_and_selection(self):
        manifest = load(FIXTURE / "manifest.json")
        model = Model()
        box(model, (-.4, -.4, -.4, 2.4, .4, .4), "steel")
        box(model, (-.4, -.4, .6, .4, .4, 1.4), "steel")
        pieces = split(model, manifest.pattern, {"steel"})
        hit, use = nodeboxes(model, manifest, pieces)
        self.assertEqual(hit[(1, 0, 0)][0][0], -.5)
        self.assertNotEqual(hit[(2, 0, 0)], use[(2, 0, 0)])
        manifest.raw["collision"]["mode"] = "manual"
        hit, use = nodeboxes(model, manifest, pieces)
        self.assertEqual(hit[(0, 0, 0)], [])
        self.assertTrue(use[(0, 0, 0)])
        manifest.raw["collision"]["overrides"][0]["collision"][0][0] = -.55
        with self.assertRaisesRegex(ModelError, "beyond its node cell"):
            nodeboxes(model, manifest, pieces)

    def test_obj_readback_rejects_bad_indices_and_off_cell_positions(self):
        manifest = load(FIXTURE / "manifest.json")
        report = build(manifest, self.root)
        relative = next(iter(report["meshes"]))
        path = self.root / relative
        original = path.read_text()
        self.assertGreater(len(read_obj(path).triangles), 0)
        path.write_text(re.sub(r"(?m)^f \d+/", "f 999/", original, count=1))
        with self.assertRaisesRegex(ModelError, "missing v/vt/vn"):
            read_obj(path)
        path.write_text("\n".join("v 2 0 0" if i == 1 else line for i, line in enumerate(original.splitlines())))
        with self.assertRaisesRegex(ModelError, "outside its node cell"):
            read_obj(path)

    def test_all_preview_modes_render_actual_meshes(self):
        manifest = load(FIXTURE / "manifest.json")
        report = build(manifest, self.root)
        scene = Scene(self.root, manifest, report)
        images = {scene.render(view, 0, 128) for view in ("isometric", "front", "rear", "left", "right", "top")}
        self.assertEqual(len(images), 6)
        variants = {scene.render("isometric", r, 128) for r in range(4)}
        self.assertEqual(len(variants), 4)
        iso = scene.render("isometric", 0, 128)
        self.assertNotEqual(iso, scene.render("isometric", 0, 128, active=True))
        for overlay in ("cells", "collisions", "selection", "ports", "segments"):
            self.assertNotEqual(iso, scene.render("isometric", 0, 128, (overlay,)))
        with Image.open(BytesIO(iso)) as image:
            self.assertGreater(len(image.getcolors(100000)), 80)

    def test_cli_build_validate_preview_check_and_safe_install(self):
        root = self.root / "assets"
        args = ["service_module", "--manifest", FIXTURE / "manifest.json", "--output", root]
        root.mkdir()
        (root / "unrelated.txt").write_text("keep")
        self.cli("all", *args, "--size", "128", "--view", "front")
        self.assertEqual((root / "unrelated.txt").read_text(), "keep")
        self.assertTrue((root / ".modeler/previews/service_module/front.png").is_file())
        self.cli("build", *args, "--check")
        self.cli("validate", *args)
        self.cli("preview", *args, "--size", "128", "--view", "top", "--overlay", "ports")
        asset = next((root / "models").glob("*.obj"))
        old = asset.read_bytes()
        asset.write_bytes(old + b"# changed\n")
        self.assertIn("changed", self.cli("build", *args, "--check", okay=False).stderr)
        self.assertIn("checksum", self.cli("validate", *args, okay=False).stderr)
        self.assertTrue(asset.read_bytes().endswith(b"# changed\n"))
        asset.unlink()
        self.assertIn("missing", self.cli("build", *args, "--check", okay=False).stderr)
        self.cli("build", *args)
        self.assertEqual(asset.read_bytes(), old)
        path = self.root / "source"
        shutil.copytree(FIXTURE, path)
        (path / "model.py").write_text('''from tools.multiblock_modeler.primitives import box
def build_model(ctx):
    m = ctx.new_model()
    box(m, (-6, -6, -6, 6, 6, 6), "steel")
    return m
''')
        args[2] = path / "manifest.json"
        self.assertIn("outside", self.cli("build", *args, okay=False).stderr)
        self.assertEqual(asset.read_bytes(), old)

    def test_scaffold_and_unowned_targets(self):
        source = self.root / "sources"
        self.cli("create", "new_machine", "--source-dir", source)
        self.assertIn("exists", self.cli("create", "new_machine", "--source-dir", source, okay=False).stderr)
        self.assertIn("scaffold", self.cli("build", "new_machine", "--manifest",
                      source / "new_machine/manifest.json", "--output", self.root, okay=False).stderr)
        existing = self.root / "service_module_geometry.lua"
        existing.write_text("unowned resource")
        args = ["service_module", "--manifest", FIXTURE / "manifest.json", "--output", self.root]
        self.assertIn("unowned", self.cli("build", *args, okay=False).stderr)
        self.assertEqual(existing.read_text(), "unowned resource")
        existing.unlink()
        existing.symlink_to(FIXTURE / "manifest.json")
        self.assertIn("symlink", self.cli("build", *args, okay=False).stderr)

    def test_install_rollback(self):
        manifest = load(FIXTURE / "manifest.json")
        stage, root = self.root / "stage", self.root / "mod"
        report = build(manifest, stage)
        index = stage / manifest.report_path
        index.parent.mkdir()
        index.write_bytes(json_bytes(report))
        calls = 0

        def fail_second(path, data):
            nonlocal calls
            calls += 1
            if calls == 2:
                raise OSError("injected replacement failure")
            replace_file(path, data)

        with patch("tools.multiblock_modeler.install.replace_file", side_effect=fail_second):
            with self.assertRaisesRegex(ModelError, "installation failed"):
                install(root, stage, manifest, report)
        self.assertTrue(not any((root / name).exists() for name in report["files"]))
        self.assertFalse((root / manifest.report_path).exists())


if __name__ == "__main__":
    unittest.main()
