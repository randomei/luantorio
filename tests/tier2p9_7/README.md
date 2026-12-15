# Tier 2 Task 09.7 verification

The Quarry adds one MV Assembler component, three obtainable nodes, 36 hidden formed mappings and an active controller. Its three shaped crafts make the controller, four markers, and the Filter Splitter. The Excavation, Mapblock Loading and region APIs live in `api_mining.lua`, `api_maploading.lua`, and `quarry_regions.lua`. The Quarry shares the established multiblock, power, storage and Factory Wrench interfaces. The Filter Splitter shares the conveyor junction path. The full construction recipes, coordinate convention, limits and recovery semantics are documented in the architecture. [Technical architecture](../../Luantorio%20Technical%20Architecture.md#26-mv-gantry-quarry-and-filter-splitter)

## Dedicated server

Tests ran on Luanti 5.18.1 with Minetest Game and disposable SQLite worlds. The test server used a 50 ms server step, a 100 ms active-block management interval, and 64 engine forceloaded blocks. The tests activated fixture construction blocks during setup and released those references when testing autonomous operation.

| Fixture | Observed result |
| --- | --- |
| Core | All four rotations formed and unformed with 36 meshes and the validated nine air cells. An even 4×5 region had 20 unique coordinates per layer. Shared activation released after the final owner. A remote missing block remained unavailable and produced zero mapgen callbacks. An offline, empty-server mixed pass mined seven nodes and skipped water and air for a total of 680 FE. |
| Scan | The maximum 9×9×32 traversal contained 2592 unique positions. Its first live callback processed precisely 32 air positions without FE. |
| Restart | The first server persisted 160 FE of Obsidian work with cursor zero. The second server rediscovered and activated the Quarry without a player, preserved the partial cut, and used precisely 80 new FE to finish it. Filter Splitter orientation and both filters survived the same restart. |
| Guards | A provenance-marked block, adjacent attachment, full 16-slot output, and protected target each stopped work without changing FE or cursor. Removing a marker stopped the request and retained the excavation reservation. A refused randomized result was reused without another drop evaluation. |
| Faults | A definite removal failure retained the target, cursor and balances. An injected error after world removal left an interruption record, prevented repeat output and required the owner to abandon the pass. |
| Network | One Coal Power Plant powered the Quarry in a shared stationary block without players. The Quarry delivered to a T2 belt and Filter Splitter. Three Cobblestone went left into a T1 line, two Wolframite Lumps went right into a T2 line, and three Dirt went forward. The tree at the last coordinate paused work. Clearing it completed the pass and released all Quarry references. |
| Full factory | One mined Wolframite Lump went through the Filter Splitter and ore Cache, Electric Crusher, Industrial Sieve, Tungsten Reduction and Sintering, and Electric Constructor. A downstream Cache held four Tungsten Rods after 63.45 s. Cobblestone, Dirt, and Gravel remained in their own destinations. |
| Engine limits | An engine cap of two blocks and one unrelated reference forced a two-block group to roll back. A second owner used the freed capacity. |
| Splitter | The tests rejected a duplicate across lists, group selectors, side insertion and a second transfer before 125 ms. A blocked filtered route returned the item and left capacity available for the next eligible transfer. |

The autonomous network fixture uses actual plant generation, live MV allocation, the Quarry output port, both belt tiers, the Filter Splitter and Strongboxes. The full factory adds the MV–LV Transformer and downstream machines, with test-owned activation for the separate factory blocks. Item routing uses real belts and storage adapters throughout. Regressions passed for the MV Assembler production and validation suite, machine logistics, advanced metallurgy, and Chainsaws. The native drill suite passed through direct digging, full charging, replacement and restart on a diagnostic rerun. The legacy Coal Plant-to-Charger smoke case passed on that run after missing the initial 12-second charging deadline in two runs.

### Timing observations

These are single-group timings on Linux x86-64 on an Intel Core i7-11700K. The scale world used 9×9×2 local Stone regions at 16-node spacing. Formation includes member placement and formation. The timer samples directly call each already operating controller's normal timer callback once. The eligibility column is a separate sweep of 81 positions in the last machine's top layer. Visited air and Stone cause different costs.

| Quarries | Active Luantorio blocks | Formation total | One timer pass | Eligibility sweep |
| ---: | ---: | ---: | ---: | ---: |
| 1 | 2 | 16.829 ms | 3.987 ms | 2.837 ms |
| 5 | 9 | 66.616 ms | 17.341 ms | 5.605 ms |
| 10 | 15 | 96.021 ms | 42.792 ms | 1.508 ms |

The activation path and handoffs were exercised in these runs. There is no separate activation latency, allocation CPU, memory, or client FPS measurement. Timer samples include excavation, transaction and structure validation where applicable.

## Modeling and client evidence

The repository Modeling Skill was used in Create mode. The controller-relative design combines an open reinforced frame, a low operator station, a left gearbox and hoist drum, a right discharge and rear MV cabinets. The model uses 35 meshes for 36 mappings, 1512 static triangles, a maximum of 124 triangles per cell, two 64×64 atlases, and a 32×32 front texture. There are 131 collision boxes and 123 selection boxes. The manifest validated against the registered structure on Luanti 5.18.1. Installed validation, deterministic regeneration and all 19 Toolkit unit tests passed with no model warnings.

The exported front, rear, side, top, isometric, active, rotated, port, collision and selection views were inspected. The open U-shaped construction and continuous metallic base give the station a distinct outline (4/5). The drum, side discharge and rear cabinets communicate material handling and power (4/5). The low control station fits the taller frame (4/5), and the yellow rails connect the segmented structure visually (4/5). The steel and hazard palette fits the existing workshop (4/5), and the front panel, ports and hollow area remain legible (4/5). Total 24/30. [Offline model previews](model-previews.jpg)

The client verified the formed station, rear connection, moving bridge, trolley, shaft and carbide bit, with exactly five transient gantry objects in the scene. The fixture used the formspec and Factory Wrench handlers to link all four markers and confirm the area. A real player placement also verified that player provenance survives a Sand block falling and settling. The active machine and control panels were captured in a fresh client world. Sound was disabled in the screenshot fixture.

- [Construction](../../screenshots/quarry/quarry-construction.png) · [Construction plan](../../screenshots/quarry/quarry-construction-plan.png) · [Formed station](../../screenshots/quarry/quarry-formed.png) · [Rear MV connection](../../screenshots/quarry/quarry-rear-mv.png)
- [Link markers](../../screenshots/quarry/quarry-marker-link.png) · [Active gantry](../../screenshots/quarry/quarry-gantry-active.png) · [Operating panel](../../screenshots/quarry/quarry-operating.png)
- [Output port](../../screenshots/quarry/quarry-output.png) · [Filter Splitter](../../screenshots/quarry/filter-splitter.png) · [Russian operating panel](../../screenshots/quarry/quarry-operating-ru.png)

## Limits and reproduction

Old unmarked player-built geology can be indistinguishable from natural terrain. External protection providers and dig callbacks need explicit autonomous compatibility. The safeguard evaluates the immediate liquid neighborhood and bounded falling paths. Further simulated liquid movement can change a cut area. No offline mining credit is granted. Completed, paused, and damaged Quarries release their own transient references. Place dependent equipment in already active areas or the machine's stationary blocks. Other mods and the server's forceload limit can reduce the available capacity.

The no-generation check covered an ungenerated remote coordinate and ordinary autonomous loading and startup on 5.18.1. Activation requires a complete resident block, and excavation independently checks active status and exact loaded node data. Deleting leased blocks through external world-edit tools during activation was outside the fixture. The engine can independently schedule generation for missing blocks, so such tools should release the area before altering its mapblocks. [Luanti 5.18.1 mapblock API](https://github.com/luanti-org/luanti/blob/5.18.1/doc/lua_api.md#mapblock-status)

```sh
bash tests/tier2p9_7/run.sh core
bash tests/tier2p9_7/run.sh scan
bash tests/tier2p9_7/run.sh restart
bash tests/tier2p9_7/run.sh guards
bash tests/tier2p9_7/run.sh faults
bash tests/tier2p9_7/run.sh network
bash tests/tier2p9_7/run.sh limits
bash tests/tier2p9_7/run.sh factory
bash tests/tier2p9_7/run.sh scale
python -m tools.multiblock_modeler build mv_quarry --check
MODELER_FIXTURE_STRUCTURE=mv_quarry bash tests/modeler/run-runtime.sh export /tmp/quarry-runtime
python -m tools.multiblock_modeler validate mv_quarry --runtime-definition /tmp/quarry-runtime/definition.json
python -m tools.multiblock_modeler all mv_quarry --output /tmp/quarry-build --preview-dir /tmp/quarry-previews
python tools/generate_quarry_media.py
python tests/tier2p9_7/capture.py /tmp/quarry-client
LUANTI_CAPTURE_LANG=ru python tests/tier2p9_7/capture.py /tmp/quarry-client-ru
```

The client script needs Python Xlib and Pillow and an Xvfb binary. Use `LUANTI_TEST_XVFB` to select an alternate Xvfb path and a fresh output directory.
