# Task 07.2 evaluation report

## Package and environment

Codex CLI 0.174.0 and Luanti 5.18.1 were installed. The repository skill
passed Skill Creator's `quick_validate.py`. A fresh app-server listed
one `luantorio-multiblock-modeler` at the project's `.agents/skills` path
with repository scope and the expected metadata. It reported the skill
enabled by default and disabled with the documented per-run override.
Invocation evidence comes separately from the interaction traces.

The package adds seven files under
[`.agents/skills/luantorio-multiblock-modeler`](../../.agents/skills/luantorio-multiblock-modeler/).
The [main instructions](../../.agents/skills/luantorio-multiblock-modeler/SKILL.md)
and [interface metadata](../../.agents/skills/luantorio-multiblock-modeler/agents/openai.yaml)
contain the final front matter and explicit/implicit invocation settings.
The five references cover the design workflow, visual style, runtime
integration, quality gates and reference models.

This task adds [cases.json](cases.json), [the local checks](test_workflow.py),
[the discovery probe](discover.py), [the agent runner](run_agent.py),
[the reproduction guide](README.md), this report and five selected fixture
previews under [previews/](previews/). It updates the
[Toolkit guide](../../tools/README-modeler.md),
[technical architecture](../../docs/architecture/modeling.md#19-luantorio-multiblock-modeler-codex-skill) and
[workspace rules](../../AGENTS.md). Production Lua, generated geometry,
models, textures, sounds and the plant's ownership inventory retained their
before-and-after checksums. The Service Module variants used for evaluation
stayed in disposable development directories and test worlds.

## Deterministic workflow checks

The nine local tests passed, including metadata/links and cases A–H.
The 19 existing Toolkit tests also passed. All six commands in the design
workflow were checked against the installed CLI help or exercised in the
Toolkit and skill fixtures.

| Case | Observed evidence |
| --- | --- |
| A · Review | Validated the installed 24-mesh Coal Power Plant and ran its reproducibility check. Wrote the review preview to a temporary directory. Generated file and inventory hashes agreed before and after. |
| B · Create | Built and rendered a new disposable Service Module model source with the approved fixture manifest. Static validation and `build --check` passed. The server fixture formed the model in all four orientations, checked the right-facing item port and original casing drops, and restored the blocks on unform. The actual registry comparison passed. |
| C · Corrupt and repair | Appending an out-of-cell vertex made installed validation fail on its file checksum. The failed review left the bytes as found. A canonical rebuild restored the original digest and validated successfully. |
| D · Visual rotation | Tested a real disposable Lua registration at the incorrect offset of 2. The runtime checker caught the angle and the Toolkit rejected `service_module.variants`. The approved offset of 1 passed the real runtime comparison. |
| E · Logical registry mismatch | Tested an actual disposable Lua registration with the supply side changed from right to back. The Toolkit rejected `service_module.symbols`. A separate staged-build test proved that the mismatch blocks installation. |
| F · Missing client | With an empty executable search path, offline rendering and static validation completed. Client verification remains outside this check. |
| G · Unauthorized extent | An extra solid outside the fixture failed validation before installation. The approved manifest and installed inventory kept their hashes. |
| H · Unowned output | The staged build refused an unowned file at the target Lua path and preserved its bytes. |

The independent disposable model has 4 physical cells, 6 visual mappings
and 456 triangles. Its first render's right connector blended into the dark
housing. A staged color refinement gave it a readable collar while preserving
the controller, pattern and outward connection face. The report retains the
controller's advisory nodebox warning.

| Criterion | Score | Evidence from the refined exports |
| --- | ---: | --- |
| Silhouette | 4 | The low platform, long shaft housing, and upright controller read as a service bay. |
| Functional expression | 4 | The cylinder connects the service-side cabinet to the terminal block, with the outlet marked by a collar. |
| Proportions | 4 | The controller and supports match the scale of the drive housing. |
| Visual unity | 4 | The metallic deck and repeated reinforcement bands tie the cells together. |
| Style consistency | 4 | Restrained steel, brass, and the pixel-art controller match the project's palette. |
| Readability | 4 | The right-side collar separates the port from the cabinet, and the controller and status pixel remain visible. |

**24/30.** This is an independent visual assessment of the actual offline
isometric, active, collision and port renders. The fixture's Luanti evidence
is server-side.

[Created fixture preview](previews/service-module-created.png) ·
[Port overlay](previews/service-module-ports.png) ·
[Active preview](previews/service-module-active.png)

## Hosted invocation evidence

| Prompt | Observed result |
| --- | --- |
| Explicit Coal Power Plant review | The Codex trace shows a read of the skill and the quality-gates reference, followed by installed validation, `build --check`, and temporary previews for all four rotations. No source or production output changed. The trace lacks an explicit image-reading event, so the session's rendered seam observations were not counted as inspected visual evidence. |
| Recipe-only control | The session answered the recipe question with zero completed command items and reported no model work. The trace gives no evidence that the skill was used in this turn. |
| Implicit controller redesign | The enabled run opened the skill and selected design, style and quality references before building the staged redesign. This is observable use of the instructions. The CLI trace lacks a distinct host injection event. |

The completed explicit review took 62.74 seconds and 8 command items. Codex
reported 368,862 input tokens, including 328,064 cached, 1,460 output
tokens, and 141 reasoning output tokens. The recipe-only control took
6.08 seconds, with 18,227 input tokens including 12,160 cached and 69 output
tokens. The prompts required different work.

The initial review led to tightening the skill's evidence rule. It now
requires actual image inspection and named observations or an unverified
visual assessment. The cases for implicit creation, implicit repair, mixed
scope, energy-only and implicit review remain available in [cases.json](cases.json).
Those additional prompts were not run as hosted model turns.

## Matched comparison

The first pair used the same `controller-accent` prompt on `gpt-6.1-sol`
with low reasoning effort. Both agents produced a staged model and previews
before Codex stopped the turns at its usage limit. Times were 39.26 and
40.16 seconds, with 7 and 9 command items and no failed build command.
The control's disable setting suppressed discovery, but that agent opened
the readable skill files manually. The pilot has no completed-turn token
telemetry and cannot estimate the benefit of the skill. The revised runner
still applies the disable setting and omits only the evaluated skill folder
from the control. Both copies keep the Toolkit and project documentation.

A clean pair then completed successfully using the same model, effort,
prompt, starting fixture, tooling and execution permissions. The two
sessions ran concurrently in independent disposable repositories. Both
changed only the fixture `model.py` and wrote their outputs under
`eval-output/`. Independently rerunning `validate` and `build --check`
accepted both bundles. The fixture manifests remained byte-identical.
Both agents reported the lack of Luanti checks for this offline benchmark.

| Metric | Skill enabled | Control |
| --- | ---: | ---: |
| Completed task | Yes | Yes |
| Elapsed time | 89.64 s | 75.91 s |
| Completed shell command items | 15 | 11 |
| Reported file-change items | 3 | 2 |
| Failed build commands | 1 | 0 |
| Artistic refinements after initial render | 1 | 1 |
| Unresolved mandatory static defects | 0 | 0 |
| Input tokens reported | 539,222 | 347,166 |
| Cached input tokens reported | 476,288 | 298,112 |
| Output tokens reported | 2,638 | 2,112 |
| Reasoning output tokens reported | 258 | 122 |
| Total triangles | 468 | 532 |
| Maximum triangles in a cell | 276 | 340 |
| Collision boxes | 16 | 25 |
| Unexpected changed inputs | 0 | 0 |

The enabled run recovered from passing an unsupported argument to
`beveled_box`. It then enlarged the status lens. The control added grips and
fasteners, then simplified its handle. Its final controller still triggered
the individual-cell budget warning. Both retained the existing nodebox
advisory. Commands count CLI command items, which may contain several shell
statements. The benchmark skipped Luanti runtime and live client regression
tests by design. It measures static visual work. The traces show generated
image files and reported inspection, with no explicit image-view event.

I independently rendered and viewed the completed exports at equal size.
Both scored 24/30 (4/5 in all six criteria). Both keep the low service-bay
silhouette, readable shaft path, coherent proportions, continuous base,
Luantorio brass and steel palette, and a visible control face. The enabled
variant places a larger status lens alongside its shorter handle. The
control has a longer raised grip with separate fastener detail. The outcome
favored the enabled model's complexity budget while taking more time and
reported tokens. One pair is insufficient to establish a general efficiency
improvement.

[Skill-enabled preview](previews/matched-enabled.png) ·
[Control preview](previews/matched-disabled.png)

For Task 08, start from the approved Assembler pattern and registry. Use the
reference workflow to stage and inspect the controller and functional
connectors before adding detail, then finish the actual client checks
separately. The trial shows why it is worth checking primitive signatures
before building and preserving independent image-review evidence.
