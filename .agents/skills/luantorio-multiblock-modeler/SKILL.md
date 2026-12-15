---
name: luantorio-multiblock-modeler
description: >-
  Create, redesign, review, repair, and integrate formed industrial multiblock
  models for the Luantorio Luanti mod with its existing Multiblock Modeling
  Toolkit. Use for segmented node meshes, procedural geometry, formed variants,
  material atlases, port geometry, nodeboxes, exported previews, and model
  validation. Apply to the visual portion of mixed gameplay tasks. Recipe,
  energy, logistics, and localization work alone is outside this scope.
---

# Luantorio Multiblock Modeler

Use the repository's Modeling Toolkit for geometry processing and the existing
Multiblock API for runtime behavior. Start at the Luantorio repository root.

## Choose a mode

- **Create** an approved machine's formed appearance. Record its approved
  pattern and ports before drawing the model. If the pattern is unavailable,
  keep any concept provisional and leave production registration for approval.
- **Redesign** an existing machine within the requested visual scope. Capture
  the current appearance, asset identities, and saved-world constraints first.
- **Review** existing outputs in place with `validate` before any regeneration.
  Use temporary previews and keep repository sources, installed assets, and
  inventories read-only. Report findings with locations and proposed fixes.
- **Repair** a reproducible defect. Identify whether it originates in the model,
  manifest, export, materials, nodeboxes, directional mapping, or Lua binding.
  Correct the smallest authoritative source or regenerate stale outputs from
  intact sources. Check the original defect and adjacent regressions.

Use the mode implied by the user's request. An explicit skill reference does
not expand the requested scope.

## Inspect, plan, and design

1. **Inspect.** Read applicable `AGENTS.md`. Use the
   [architecture index](../../../docs/architecture/README.md) to select the relevant
   subsystem documents, including [modeling](../../../docs/architecture/modeling.md)
   and the [multiblock API](../../../docs/architecture/multiblock.md). Read
   [the Toolkit guide](../../../tools/README-modeler.md). Check
   the working tree, approved user specification, actual Lua definition,
   model sources, generated assets, and `.modeler/ID.json`. Confirm the
   installed Toolkit CLI and relevant interfaces before choosing commands.
2. **Plan.** Identify the structure ID, controller, occupied cells, reserved
   air, ignored cells, original blocks, and functional ports and outward faces.
   Sketch a recognizable silhouette, mechanical assemblies, materials, idle
   and active appearance, collision strategy, and complexity target. Use the
   existing reference most relevant to those decisions.
3. **Design.** Edit the machine's `manifest.json` and `model.py` or their
   maintained source-level dependencies. Reuse existing primitives, industrial
   parts, the palette, and the atlas. Use controller-relative geometry and
   preserve all four orientations. The toolkit handles clipping and Luanti
   OBJ conversion. Treat `model.py` as executable code and run only trusted
   sources.

Choose silhouette, mechanical proportions, decorative details, compatible
materials, UVs, mesh reuse, and reviewed collision approximations within the
approved design. Require explicit scope for changing dimensions, patterns,
construction counts, reserved positions, port roles, locations or tiers,
machine recipes, resource rates or capacity, resource ownership, identifiers,
save compatibility, or runtime dependencies.

## Build, inspect previews, and refine

4. **Build.** Use the actual `create`, `build`, `validate`, `preview`, and
   `all` commands under `python -m tools.multiblock_modeler`. Stage experiments
   with `--output` and use a separate `--preview-dir`. Check the generated set
   and preserve all files owned by another model or the user.
5. **Inspect previews.** Read the rendered images from the actual exported
   OBJ and atlas. For Create and substantial Redesign, inspect isometric,
   front, rear, at least one side, top, collision, selection, and port views,
   all four orientations, and active appearance when applicable. Focus a
   Repair on the affected views and orientations. Use an image-viewing tool
   and name the images you inspected with a concrete visual observation. If
   the harness only rendered the files, report generation and leave visual
   assessment unverified.
6. **Refine.** Score silhouette, functional expression, proportions, visual
   unity, style consistency, and readability on a 1–5 scale with preview
   evidence. Aim for **24/30 total and at least 3/5 on every criterion**.
   After the initial design, make up to three targeted artistic iterations
   by default. Change the source, rebuild, and inspect updated exports.
   Stop when the target is met. Resolve mandatory technical errors independently
   of this limit.

## Validate, integrate, test, and report

7. **Validate.** Check actual exports and compare the manifest and visual
   mapping with the Luanti registry export. Resolve applicable technical
   errors before production integration. Treat triangle and nodebox warnings
   as advisory and explain meaningful trade-offs.
8. **Integrate** within the user's authorized scope using the existing
   formed-variant API and staged installer. Preserve original block drops,
   node IDs, placement identity, port bindings, controller-owned resources,
   and save compatibility. Preserve the Toolkit's ownership checks, safe path
   handling, and rollback. Run installed validation and `build ID --check`
   after integrating.
9. **Test in Luanti.** Use disposable worlds and the official Lua API for
   the installed engine version. Check formation, idle and active views,
   all rotations, live connections, selection, collisions, damage, repair,
   unforming and restoration, and relevant saved-world behavior. Keep the
   actual client checks separate from offline images and server results.
10. **Report.** Give the mode, approved layout, design decisions, source and
    generated paths, previews, measured geometry statistics, and the artistic
    assessment. Distinguish staged and installed checks, registry comparison,
    server tests, and client evidence. Include the regeneration command and
    any deviations or unavailable checks.

## References

Read only the references needed for the current stage.

- Create or substantially redesign a machine with [Design workflow](references/design-workflow.md).
- Choose its silhouette, materials, connectors, and visual details with [Visual style](references/visual-style.md).
- Register visual data or verify behavior with [Runtime integration](references/runtime-integration.md).
- Review, repair, validate, or score exports with [Quality gates](references/quality-gates.md).
- Study tested plants, mappings, and outputs with [Reference models](references/reference-models.md).
