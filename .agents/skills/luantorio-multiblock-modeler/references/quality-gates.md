# Quality gates

Treat these technical gates as mandatory before production integration.

| Gate | Check |
| --- | --- |
| Structure | Approved footprint, exactly one controller, original block alternatives, reserved air and ignored positions, unique port roles and outward faces, and agreement with the real Lua definition. |
| Geometry | Per-cell bounds, finite vertices, valid faces and normals, preserved partition area and seams, clean continuous joints, and absence of accidental duplicate or degenerate faces. |
| Atlases | Existing references, valid material regions and UVs, intended seams, compatible idle and active layouts, and consistent scale across cells. |
| Nodeboxes | Rotated, cell-local collision and selection geometry, accessible controller and connections, clearance around real interactions, and safe restoration. |
| Runtime | Stable formed and original IDs and drops, correct visual rotations, live port bindings, controller ownership, and existing lifecycle and compatibility. Use static meshes and the existing runtime. |
| Reproducibility | Valid staged assets, ownership checks, installed readback validation, clean installed `build ID --check`, and unchanged unrelated files. |

For a Review, inspect installed files with `validate` and capture the failure
before rebuilding anything. A checksum mismatch identifies divergence. Inspect
the offending export or use a clean disposable rebuild to identify the source
of the problem. A Repair should restore canonical outputs through the Toolkit.
Use `--runtime-definition` for actual registry data. Track static validation,
staged reproducibility, installed consistency, registration comparison, server
lifecycle and client interaction as distinct results. Report blocked checks
and never mark an unverified gate as passed.

## Score the actual preview

| Criterion | Evidence to record |
| --- | --- |
| Silhouette | Can you recognize the intended industrial equipment at a glance and from more than one view? |
| Functional expression | Do its major assemblies and paths explain what enters, how it is processed, and what leaves? |
| Proportions | Do working assemblies, housings, controls and supports look plausibly sized relative to one another? |
| Visual unity | Do mechanical interfaces, material transitions and supports make the parts read as one machine? |
| Style consistency | Do materials, detail and texture density match Luantorio's industrial pixel-art assets? |
| Readability | Can a player identify each functional port, the controller, and the operating state from useful angles? |

Score each criterion from 1 to 5. **1** means fundamentally deficient.
**2** needs major improvements. **3** is adequate with visible room to improve.
**4** is good and consistent with Luantorio. **5** is excellent for the approved
design. Aim for **at least 24/30 with every criterion at 3/5 or higher**.
Use an image-viewing tool and record the rendered files inspected. Write a
concrete observation for each score. A render-only trace leaves these scores
unverified. The score is a design judgment, and technical
failures still block integration.

Read the machine manifest's advisory budget. The Toolkit defaults to a mean
target of 150 triangles per physical cell and warns above 300 in an individual
cell. As design references, about 20–60 triangles per cell suits simple parts,
60–150 standard industrial parts, and 150–300 detailed parts. Report measured
total, mean and maximum triangles, mappings or unique meshes, and meaningful
nodebox or complexity warnings. Explain exceptions where visible geometry
warrants them. Use client measurements for runtime rendering performance.
