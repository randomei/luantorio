# Design workflow

Use this reference for Create and substantial Redesign. For exact flags,
manifest fields, and primitive interfaces, read the
[Toolkit developer guide](../../../../tools/README-modeler.md) and current CLI
help. The four skill modes describe task intent. The Toolkit CLI has separate
build, review, and rendering commands.

## Establish the model brief

Record the approved structure ID and version, controller and local footprint,
pattern, air and ignored cells, base nodes and alternatives, and each
functional port's role and outward face. For a redesign, record the starting
look, node and media names, active mapping, and independent selection and
collision shapes. Identify which elements need to convey the machine's purpose
at a distance and which need to read at interaction range. Plan a sightline to
its control panel, a believable route between major assemblies, and access
space around real connectors.

Use the schema version and configuration supported by the current Toolkit.
Model in node units, controller-relative, with `build_model(context)`.
`context.new_model()` supplies the model used by the shared primitives.
Use a master mesh for continuous assemblies and `explicit_cell` where a
connector benefits from precise local placement. Keep authoring groups
meaningful so geometry diagnostics identify the affected assembly. Choose
materials from the shared palette and use existing part functions before
adding repeated low-level geometry.

## Iterate on exported assets

```bash
scratch=$(mktemp -d)
python -m tools.multiblock_modeler build MACHINE_ID --output "$scratch/assets"
python -m tools.multiblock_modeler preview MACHINE_ID --output "$scratch/assets" \
  --preview-dir "$scratch/previews"
python -m tools.multiblock_modeler validate MACHINE_ID --output "$scratch/assets" --json
```

Substitute the approved ID. Use `--manifest PATH` on all three commands
for an alternative trusted manifest and its adjacent `model.py`. Use a fresh
scratch directory for a distinct comparison or keep the same owned output
root for a rebuild. `create` writes an intentionally incomplete scaffold.
Populate it from an approved brief before removing the scaffold flag. For a
throwaway source, pass `--source-dir` to `create` and `--manifest` to later
commands.

Run the default preview without limiting `--view` or `--orientation` to get
orthographic and isometric views, all four rotation files, and technical
overlays. Inspect `active.png` when an active controller is defined. Use
`--exploded` or a targeted view and overlay when a seam, box, or connector
needs more evidence. Compare staged before and after images from the same
angle. Judge functional readability, silhouette and proportions before
spending triangles on small ornamentation. Follow the three-iteration
default in the main workflow and score the final previews using
[Quality gates](quality-gates.md).

Keep failed bundles staged. Resolve source problems instead of editing
generated OBJ, PNG, Lua or `.modeler/` ownership. If validation finds an
unowned filename, choose a distinct permitted output or resolve ownership
with the user. On replacement failure, inspect reported rollback status and
recheck installed files. Follow existing dependency instructions for Pillow
or other required development tools. Blender is optional.
