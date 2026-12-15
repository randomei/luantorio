# Tier 2 Task 08 verification

The MV Assembler adds one obtainable controller, one structure, nine exclusive component recipes and nine original 32×32 RGBA item icons. It uses the shared Energy, Storage, conveyor, Multiblock and machine UI APIs. The Alloy Furnace and Assembler share two-input recipe validation and resource commits. The bound item adapter splits bulk offers into normal ItemStacks so an oversized delivery leaves a remainder. [Technical Architecture, Section 20](../../Luantorio%20Technical%20Architecture.md#20-mv-assembler)

## Run the checks

Use Luanti 5.18.1 with Minetest Game. Server checks create disposable worlds with separate loopback ports. The client fixture also needs Xvfb, software OpenGL, Pillow, Python Xlib and the English and Russian locales.

```bash
for suite in lifecycle production automation restart scale; do
    bash tests/tier2p8/run.sh "$suite" || break
done

registry=$(mktemp -d)
MODELER_FIXTURE_STRUCTURE=assembler bash tests/modeler/run-runtime.sh export "$registry"
python -m tools.multiblock_modeler validate assembler --runtime-definition "$registry/definition.json"
python -m tools.multiblock_modeler build assembler --check

preview=$(mktemp -d)
python -m tools.multiblock_modeler preview assembler --preview-dir "$preview"
python tests/tier2p8/capture.py /tmp/luantorio-assembler-capture
```

Set `LUANTI_TEST_XVFB` to an absolute Xvfb binary path when needed. The capture destination must be a new directory. `LUANTI_TEST_PORT` allows a separate loopback port and `LUANTI_TEST_LOG` preserves a server suite's log. Use `LUANTI_CAPTURE_LANG=en` or `LUANTI_CAPTURE_LANG=ru` to capture one language.

## Production and compatibility

- The lifecycle suite checked the exact shaped craft, member identities and drops, four rotations, logical port directions, hidden variants, blocked air, overlapping reservations and protection. It exercised damage, a replaced controller identity, unannounced structural damage, repair and release. A replaced node was preserved.
- The production suite validated the registry and rejected invalid counts, outputs, costs and IDs. It checked the nine recipe costs, fixed quantities, full and partial FE, repeated batches, carry between Gearbox and PCB batches, the two-Bearing yield, and the 160 FE limit for a delayed live tick. Test recipes exercised explicit alternatives, four batches in one live tick and an 8200 FE recipe.
- Catch-up ran through the actual suspend and resume callbacks. All seven specified examples matched, plus an ingredient-limited Rotor case. The recovery interval used the game's clock interface with a controlled elapsed offset.

| Spec case | New output | Remaining work | Remaining FE |
| --- | ---: | ---: | ---: |
| A · Rotor with stored FE limit | 16 | 320 | 0 |
| B · Electric Motor | 6 | 800 | 0 |
| C · Gearbox with 900 FE prior work | 1 | 600 | 0 |
| D · Three free Bearing positions | 2 | 0 | 7520 |
| E · Three eligible Servo Motor seconds | 0 | 480 | 7520 |
| F · Disabled interval | 0 | 400 | 8000 |
| G · Blocked Electric Motor output | 0 | 600 | 8000 |

- Six controlled write faults covered Input A, Input B, output, partial output, FE and work. Every case restored the prior balances and invalidated the structure. Cancellation and ingredient removal cleared incompatible work without refund. Restart preserved inventories, FE, enabled state, work and placement identities on disabled, blocked, idle, damaged and released controllers.
- The server fixture checked separate viewer scroll positions and shift targets, extension catalog rendering, recipe selection, role filters, controls and maintenance. Stale sessions and cross-viewer disposal confirmations were rejected.
- The four-stage chain ran with two Coal Power Plants and a transformer sharing the MV grid. Reversed Rotor and Stator supplies stayed out of the machine. The final fixture delivered four Gearboxes to a cache in 60.3 seconds including startup and routing. A separate powered LV grid was rejected, and an isolated MV source charged an idle Assembler to 8000 FE at a measured peak of 160 FE per cycle. The blocked Assembler could still charge.
- One local scale sample processed 1, 10 and 100 synchronous timer callbacks in 1.99, 4.85 and 67.78 ms respectively. The 100-unit fixture included all four orientations. Client FPS and full-factory throughput require separate measurements.
- The Luanti regression suites covered all six Tier 2 Task 06 cases and all five Task 07 cases, as well as archived Alloy Furnace, Coke Oven, fluid, item and legacy LV fixtures. Alloy Furnace checks included all 18 ingredient-form combinations, the original Brass Blend route and the vanilla Bronze recipe. The item fixture covered Constructor and Warfare, Crusher, Smelter, lift reversal, splitter and merger. The Coke Oven fixture also checked Forge and Solid-Fuel Generator fuel behavior.

## Model and client evidence

The repository `luantorio-multiblock-modeler` skill was used in Create mode. The [manifest](../../tools/machine_models/assembler/manifest.json) records the approved 16 physical cells, two air reservations and four ports. The [model source](../../tools/machine_models/assembler/model.py) uses the Toolkit's shared geometry, industrial parts, clipping and atlas. [Media source](../../tools/machine_models/assembler/media.py) generates the original icons and mechanical work loop.

The first two staged builds exposed misuse of the rotation axis argument and an anchor placed in an inlet's hollow opening. After they passed, two artistic refinements gave the controller a more readable active indicator and added conveyor-height feed guides. The three successful staged build, static validation and 16-preview runs took about 6.1, 6.0 and 6.2 seconds. Those timings cover the commands only. Separate authoring time and Codex token usage were unavailable.

Final assets export 1650 triangles across 16 meshes, averaging 103.125 per cell and peaking at 248. The Toolkit reported 70 collision boxes, 57 selection boxes, 16 formed mappings and one additional active controller. It generated two 64×64 atlases and one 32×32 controller front, 5820 encoded bytes total. Installed validation compared the actual Luanti registry, rotations and media mappings and reported no warnings. Regeneration matched the installed files.

| Criterion | Score | Observed in the exported previews |
| --- | ---: | --- |
| Silhouette | 5 | The open rear frame and raised three-joint arm stay distinct from the workbench and discharge. |
| Functional expression | 5 | Two colored feeds, belt guides, a tool over the workpiece and a rear Electrum connector show the process route. |
| Proportions | 4 | The front view keeps the controller accessible under the workbench. The arm is narrow in a direct side view. |
| Visual unity | 4 | The steel deck and frame connect the port housings, with open space around the gripper. |
| Style consistency | 4 | Steel, hazard stripes and the Electrum contact follow the existing industrial palette. The arm introduces a stronger orange accent. |
| Readability | 4 | Four rotations preserve the panel and port arrangement. The idle and active indicators are small at distance. |

The art assessment was **26/30**. The offline review included the exported isometric, front, rear, side and top views, all four orientations and cell, port, collision and selection overlays. [Formed](../../screenshots/modeler/assembler.png) · [Active](../../screenshots/modeler/assembler-active.png) · [Ports](../../screenshots/modeler/assembler-ports.png) · [Collisions](../../screenshots/modeler/assembler-collisions.png)

Client captures show the construction structure, the four formed orientations with belts and MV cable, active assembly, restored construction blocks after damage, and the operating and construction interfaces in both languages. [Construction blocks](../../screenshots/assembler-before.jpg) · [Formed](../../screenshots/assembler-orientation-0.jpg) · [Rear MV connector](../../screenshots/assembler-orientation-2.jpg) · [Active](../../screenshots/assembler-active.jpg) · [Damage](../../screenshots/assembler-damage.jpg) · [English interface](../../screenshots/assembler-operating-en.jpg) · [Russian interface](../../screenshots/assembler-operating-ru.jpg)

The client moved stack quantities into Input A and Input B by shift-click and extracted two Electric Motors into the player's inventory. The client fixture used a real player collision box to delay restoration, then confirmed that the construction block returned once the player moved. Lua and translation validation, the Toolkit and skill workflow tests, and byte-for-byte regeneration of the Coal Power Plant were checked separately. Audio was encoded as a four-second mono Vorbis loop and checked for server start and stop behavior. The virtual client had sound playback disabled. All test-world changes were disposable. [Shift-click verification](../../screenshots/assembler-interaction.jpg) · [Luanti 5.18.1 Lua API](https://github.com/luanti-org/luanti/blob/5.18.1/doc/lua_api.md)

The Task 09 logistics fixture can use this four-stage line to measure higher-tier belt throughput while preserving fixed input roles and output backpressure.
