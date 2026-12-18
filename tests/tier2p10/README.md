# Tier 2 Task 10 verification

**Status. Tier 2 is ready with documented non-blocking limitations for Minetest Game.** Heavy Industry and agriculture passed the five representative factory fixtures on Luanti 5.18.1. Task 10.1 adds biofuel and Farming Redo fertilization. [Current biofuel and Farming Redo verification](biofuel/README.md) The performance results describe the tested worlds and workloads. [Architecture](../../docs/architecture/agriculture.md#27-organic-fertilizers-and-fertile-soil) · [Production balance](production_balance.md) · [Measurements](performance.md)

Railway verification is recorded by fixture. [Unified service and queues](railway_integration/README.md) · [Station T2](railway_station_t2/README.md) · [Freight devices](railway_freight/README.md) · [Railway core](railway_core/README.md) · [Biofuel Locomotive](biofuel_locomotive/README.md) · [Tier 1 Coal Locomotive](coal_locomotive/README.md) · [Freight Minecarts](minecarts/README.md) · [Passenger Minecart](passenger_minecart/README.md) · [Railway Station T1](railway_station_t1/README.md) · [Timetables and Automatic Dispatch](railway_timetables/README.md)

## Agriculture and safety

- Constructor-only Organic Fertilizer takes 4 Mulch and 120 FE. Two Organic Fertilizer and 1 Saltpeter Dust craft 2 Enriched Fertilizer. The three soil crafts combine one Dirt with 4 Mulch, 2 Organic Fertilizer, or 4 Enriched Fertilizer.
- Fertile Dirt, dry cultivated and wet cultivated nodes are registered for each tier. Their capacities are 16, 32 and 64, and the respective wet growth multipliers are 1.5×, 2× and 3×. Digging always drops ordinary Dirt. The registry check verified all five recipes, nine node definitions, hidden cultivated variants and Quarry exclusion. The factory moved fertile dirt through a T1 belt into a Cache.
- Controlled Wheat and Cotton callbacks covered germination, success, insufficient hydration, darkness, ordinary retry, maturity, depletion and the continuation of an existing crop. A timing-invalid soil state restored the remaining ordinary interval. A recursive callback was suppressed and a deliberately stale soil snapshot rolled back the attempted crop advance while preserving the foreign nutrient edit.
- Real PlayerRefs placed all three fertile dirt items with their full capacity, tilled with the installed hoes, planted and replanted Wheat and Cotton, and harvested without extra drops from fertilizer. Native right-click debited exactly two Organic Fertilizer on Dirt. Direct API checks covered the held stack, exact quantity, stronger materials, refill, soil protection, full soil, downgrades and an injected slot commit failure. Same-level refill retained foreign infotext and preserved the already scheduled crop interval. Ordinary placed Dirt retained its mark through tilling and reversion and the Quarry rejected it.
- A clean server restart and an actual unload from the resident map both preserved a pending shortened node timer, the exact crop stage and remaining fertility. The engine's independent mapblock and player saves still limit crash atomicity. No historical farming process runs while the server is stopped.
- The installed Standard Farming source files had SHA-256 `8b050f0b614e776292c6ba015d67279245e9cc70b6f15f043cad84e7db73f585` for `api.lua` and `fd252faca9cede0441055e282a12563e1dd99b9f703b402882627b411427e027` for `nodes.lua`. The separate Farming Redo world used release 2026-11-25 at commit `4838bb6eb7c480215b1694661a8295d2ca7c8084`. The original audit verified its native Wheat timer. Task 10.1 adds provider-specific support for its growth timer, fertile hydration and Hoe Bomb. The protection check used a scoped world fixture. Third-party protection providers and independent crop-growth mods were outside the tested provider setup. [Farming Redo release](https://content.luanti.org/packages/TenPlus1/farming/releases/39959/) · [Luanti 5.18.1 Lua API](https://github.com/luanti-org/luanti/blob/5.18.1/doc/lua_api.md)

## Progression

The pre-change workspace was recorded at Git revision `dc28471bdb0e95b188eb12e8be3a128f7f807ab7` with pre-existing edits. The working Luanti registration was the baseline. Representative pre-change runs passed LV, Coal Power Plant automation, Assembler production, belt timing, Sieve, Sawmill, the thermal factory, forestry, advanced metallurgy and Quarry guards and factory.

The original Task 10 graph had 753 edges in Standard Farming and 757 with Warfare. The live graph now includes Task 10.1. It starts with ordinary gameplay resources and the registered geological drops. Its fixed-point traversal handles reversible item conversion, normal and cooking recipes, group selectors, every industrial recipe catalog, multiblock part requirements, LV and MV generation, the Transformer and two Water acquisition routes. All 20 checkpoints are reachable. The first Coal Power Plant and MV Assembler were reachable with Assembler output edges disabled, and the first Refractory Furnace was reachable with Refractory processing disabled. The Quarry was reachable from hand-acquired ore. Removing Constructor processing blocks Organic Fertilizer and all non-Forge Constructor components. The checked Refractory-only products have no surviving alternate production path, Carbide requires Cobalt Dust and Assembler products remain exclusive. [Graph generator](progression.lua)

```mermaid
flowchart LR
    A["Hand-mined ore and ordinary fuel"] --> B["Forge and basic components"]
    B --> C["Solid-fuel LV generation and Constructor"]
    C --> D["Crusher, Sieve, Sawmill and Coke Oven"]
    D --> E["Alloy Furnace, Steel and Electrum"]
    E --> F["Water supply, Coal Power Plant and MV"]
    F --> G["Transformer and MV Assembler"]
    G --> H["T2 conveyors, lifts and portable tools"]
    F --> I["Refractory Furnace and advanced metals"]
    G --> J["Advanced components and Industrial Drill Bit"]
    I --> J
    J --> K["Autonomous Quarry and filtered logistics"]
    D --> L["Wood residues and foliage to Mulch"]
    L --> M["Constructor fertilizer and finite-fertility farming"]
```

## Integrated factory fixtures

| Fixture | Result | Timing and test boundary |
| --- | --- | --- |
| Basic industry | The fixture used registered ore drops and ordinary cooking and construction recipes. The Forge made the starting components from coal and standard ingots. A coal-powered LV Constructor fed finished Iron Plate through T1 into a Strongbox. | 5 controlled grid seconds for the final Constructor and belt segment. Ordinary ore collection and crafting were represented by the registered drops and recipes. |
| Heavy metallurgy | Actual T1 and T2 lines turned 24 Iron and 6 Coal into 24 Steel and drained 6 L Creosote. The Constructor spent 3200 FE on downstream parts. Actual crafts produced a Coal Power Plant and MV Assembler. Water from a tank and Brass Pipe drove the new plant, which powered a Rotor batch. | T2 delivered its share in 49.20 s and T1 in 49.96 s. The last Water-to-Rotor stage took 4.54 s. Constructor ticks were driven on a controlled clock, with non-Steel early components and structure blocks staged. |
| Advanced metallurgy | An actual MV plant, Transformer, both conveyor tiers and the Crusher–Sieve–Refractory–Assembler factory produced 24 logical routes including the Industrial Drill Bit, Molybdenum Steel, Tungsten parts, Cobalt products and Cemented Carbide. | 452 controlled factory seconds. 94080 FE generated = 42520 FE spent + 51560 FE stored. Controlled staging preserved batch quantities between machines. |
| Automated mining | An autonomous Quarry excavated one Wolframite ore, one Stone and one Dirt and left a Log untouched. The Filter Splitter routed ore and stone into separate Caches and Dirt to a Strongbox. The ore Cache then fed the intact line through its Crusher, Sieve, two Refractory Furnaces and Constructor, leaving one Gravel and four Tungsten Rods. | 63.82 s in the dedicated-server rerun with no nearby players. |
| Organic recycling | Native Chainsaw harvest supplied eight Logs and eight Leaves. The Sawmill, Crusher and Constructor yielded 48 Planks, 32 Mulch and six Organic Fertilizers, and the fixture crafted all three soils. The produced Mulched Dirt grew three Wheat crops, depleted to ordinary Wet Soil, and refilled with four remaining Mulch. | 161 controlled grid seconds including Basic Industry startup. Material transfers to and from machines used belts and authority-bearing storage. The fixture changed batches through measured staging inventories. |

The shared electrical tests covered LV and MV allocation, partial power, full buffers, transformer direction and ownership, network changes, rollback and restart. Fluid tests covered Creosote drainage and round trips, shared Water, true plant consumption, powered Water extraction and 4 L/s intake from a stocked pipe. The item tests covered T1 and T2 paths, lifts, sharing rules, Cache identity, no-player operation, blocked outputs and fault recovery. Existing balance values were retained. [Progression and balance inputs](production_balance.md)

## Regression coverage and limits

| Area | Verified running on Luanti 5.18.1 |
| --- | --- |
| Power, fluid and multiblock | Transformer LV, transformer, shared-owner, fault and restart. Coal Power Plant lifecycle, generation, automation, restart and scale. Assembler lifecycle, production, automation, restart and scale. Thermal lifecycle, logistics, extended heavy line and restart. |
| Storage, logistics, processing and add-ons | Conveyor timing, isolation, machines and restart. Sieve and Sawmill core, live and restart. Basic Forge manufacturing and source-version recipe use. Forestry tests and the independent registry opt-in with Warfare loaded. Earlier storage-limit tests remain documented in the architecture. |
| Tools, geology and excavation | Native Drill fixture including restart, forestry all/mapgen/performance, powder metallurgy core/geology/network/restart, Quarry core/guards/network/factory/scan/scale/limits/faults/restart, and its filtered logistics. The seed-9056 metallurgy rerun reproduced the registered ore depth limits. |
| Model exports | 19 toolkit unit tests. Installed byte reproducibility and exact live registry comparison passed for all seven manifests. See the review below. |
| Agriculture | Core and progression with and without Warfare, restart, unload, Redo provider detection, representative natural timers, callback benchmarks, native English and Russian interactions and captures. |

Earlier Forge and Cache standalone probes remain historical evidence. The final native captures validate the current English and Russian wording. Both translation catalogs pass `msgfmt --check`.

### Modeling Toolkit review

Review mode used the installed assets without rebuilding them. Exact runtime definition comparisons covered each registered footprint, ports and four orientations. The 19 unit tests passed and `build ID --check` matched installed exports. Isometric and rear port-overlay previews were rendered to a temporary directory. The reviewed isometric exports show separate Sawmill byproduct exits, distinct Sieve product and gravel chutes, shared Assembler rails across cells, the Alloy Furnace's round top, the Coal Plant turbine, the segmented Refractory shell and the Quarry gantry. The advisory warnings concern existing geometry density. Validation does not measure rendered frame rate.

| Model | Cells | Unique meshes | Triangles |
| --- | ---: | ---: | ---: |
| Alloy Furnace | 12 | 12 | 1916 |
| Assembler | 16 | 16 | 1650 |
| Coal Power Plant | 24 | 24 | 2460 |
| Industrial Sawmill | 18 | 18 | 1690 |
| Industrial Sieve | 12 | 12 | 1676 |
| MV Quarry | 36 | 35 | 1512 |
| Refractory Furnace | 27 | 27 | 1724 |

### Native captures

- [Fertilizer icons](../../screenshots/agriculture/materials-en.png) · [Fertile plots](../../screenshots/agriculture/plots-en.png) · [Crop surviving depletion](../../screenshots/agriculture/depleted-en.png)
- [Russian fertilizer icons](../../screenshots/agriculture/materials-ru.png) · [Russian fertility status](../../screenshots/agriculture/fertility-ru.png)
- [Organic recycling factory](../../screenshots/agriculture/organic-factory-en.png) · [Operating MV Quarry](../../screenshots/agriculture/industrial-quarry-en.png)

## Reproduction

```sh
bash tests/tier2p10/run.sh core
LUANTI_TEST_GRAPH=/tmp/luantorio-progression.json bash tests/tier2p10/run.sh core
LUANTI_TEST_WARFARE=1 bash tests/tier2p10/run.sh core
bash tests/tier2p10/run.sh restart
bash tests/tier2p10/run.sh unload
LUANTI_TEST_REDO=/path/to/unpacked/farming bash tests/tier2p10/run.sh redo
bash tests/tier2p10/run.sh natural
bash tests/tier2p10/run.sh benchmark
bash tests/tier2p10/run.sh industry
bash tests/tier2p9_4/run.sh heavy
bash tests/tier2p9_6/run.sh network
bash tests/tier2p9_7/run.sh factory
LUANTI_CAPTURE_LANG=en python3 tests/tier2p10/capture.py /tmp/luantorio-agriculture-en
LUANTI_CAPTURE_LANG=ru python3 tests/tier2p10/capture.py /tmp/luantorio-agriculture-ru
```

The client fixture uses Pillow, python-xlib and Xvfb. Override its executable with `LUANTI_TEST_XVFB`. Server fixtures use independent disposable worlds. Set `LUANTI_TEST_PORT` when running several simultaneously. Generate the 32-pixel textures with `python3 tools/generate_agriculture_media.py`. Check any installed model with the documented runtime export and modeler CLI. [Modeling Toolkit commands](../../tools/README-modeler.md)
