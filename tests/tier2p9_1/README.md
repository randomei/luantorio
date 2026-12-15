# Task 09.1 implementation and verification

> This report records the original implementation. Task 10.1 changed T2 to Ethanol and moved new T3 tools and Charging Stations to Tier 3. [Current tool behavior and verification](../tier2p10/biofuel/README.md)

Implemented the three handheld drills, three replaceable heads, the LV Charging Station, and the portable charging API. Tools use the installed Minetest Game Diamond Pickaxe and Diamond Shovel capabilities. The original packets, callbacks and client-side animation follow Luanti 5.18.1's normal digging flow. [Version-matched Lua API](https://github.com/luanti-org/luanti/blob/5.18.1/doc/lua_api.md) · [Dig interaction source](https://github.com/luanti-org/luanti/blob/5.18.1/src/network/serverpackethandler.cpp) · [Craft transaction source](https://github.com/luanti-org/luanti/blob/5.18.1/src/inventorymanager.cpp)

## Registered items and recipes

| Registered item | Crafting method | Inputs | Yield | Cost |
| --- | --- | --- | ---: | ---: |
| `luantorio:iron_drill_head` | Electric Constructor | 2 Iron Ingots (`default:steel_ingot`) | 1 | 240 FE |
| `luantorio:steel_drill_head` | Electric Constructor | 2 industrial Steel Ingots | 1 | 480 FE |
| `luantorio:diamond_dust` | Electric Crusher | 1 Diamond (`default:diamond`) | 1 | 240 FE |
| `luantorio:diamond_drill_head` | MV Assembler | A is 1 Steel Drill Head. B is 3 Diamond Dust. | 1 | 960 FE |
| `luantorio:drill_t1` | Shaped | Iron Drill Head, 2 Induction Coils, Brass Bushing, Insulating Substrate, Brass Tube | 1 | — |
| `luantorio:drill_t2` | Shaped | Drill T1, Steel Shaft, Reinforced Plate | 1 | — |
| `luantorio:drill_t3` | Shaped | Gearbox, Bearing, Drill T2, Servo Motor | 1 | — |
| `luantorio:charging_station` | Shaped | 2 Iron Plates, Induction Coil, 2 Copper Wires, Industrial Casing, LV Copper Cable | 1 | — |

The Charging Station has a hidden `luantorio:charging_station_active` appearance that drops the ordinary station item.

| Shaped output | Top row | Middle row | Bottom row |
| --- | --- | --- | --- |
| Drill T1 | —, Iron Drill Head, — | Induction Coil, Brass Bushing, Induction Coil | Insulating Substrate, Brass Tube, — |
| Drill T2 | Drill T1, Steel Shaft, Reinforced Plate | — | — |
| Drill T3 | —, Gearbox, — | Bearing, Drill T2, Servo Motor | — |
| LV Charging Station | Iron Plate, Induction Coil, Iron Plate | Copper Wire, Industrial Casing, Copper Wire | —, LV Copper Cable, — |

An Iron head lasts 600 ordinary stone nodes, Steel lasts 1800, and Diamond-Coated lasts 5400. Any head works in any tier. T1 starts in 1×3 mode with a full Iron head and an empty coal reserve. T1 → T2 keeps the head and mode, drops the remaining coal reserve, and starts at 0 FE. T2 → T3 keeps the head, mode and exact FE. The first two drills and the LV station are available before Assembler production. Native crafting excludes the tool repair recipe.

## Mining and resource accounting

| Capability | T1, ratings 1 / 2 / 3 | T2, ratings 1 / 2 / 3 | T3, ratings 1 / 2 / 3 |
| --- | --- | --- | --- |
| `cracky` | 2.000 / 1.000 / 0.500 s | 1.333 / 0.667 / 0.333 s | 1.000 / 0.500 / 0.250 s |
| `crumbly` | 1.100 / 0.500 / 0.300 s | 0.733 / 0.333 / 0.200 s | 0.550 / 0.250 / 0.150 s |

Both groups have `maxlevel = 3` and `uses = 0` for every tier. The tool has four-node reach, empty damage groups and zero object-punch wear. The table shows configured group times before the engine applies a material's level adjustment. The wear bar is rendered from the installed head and the body survives full displayed wear.

The server checks the recorded native punch position, face, node and wielded stack against the completion and applies Luanti's effective dig time with a bounded arrival allowance. It checks interaction privilege, loaded map data, reach, digging groups, protection, the node's `can_dig`, and available head and power. Only an eligible geological primary can expand. Each extra is checked independently, including whether it takes longer to dig than the primary. The target is always first. Walls use V = world up and U = player right. Floors and ceilings use the dominant horizontal yaw axis as V, with Z on a tie, and player right as U. The following offsets are visited in increasing V and then U after the primary.

| Mode | Minimum tier | U | V |
| --- | ---: | --- | --- |
| 1×1 | T1 | 0 | 0 |
| 1×3 | T1 | 0 | −1, 0, +1 |
| 2×3 | T2 | 0, +1 | −1, 0, +1 |
| 3×2 | T2 | −1, 0, +1 | −1, 0 |
| 3×3 | T3 | −1, 0, +1 | −1, 0, +1 |

The explicit expanded-mining set includes stone, desert stone, natural sandstone variants, dirt and grass variants, sand, clay, gravel, permafrost variants, and Obsidian. Each costs one unit except hard `cracky=1` natural material, which costs three. The two-unit ore set contains Minetest Game Coal, Iron, Copper, Tin, Gold, Mese and Diamond ores and Luantorio Zinc, Saltpeter, Sulfur, Lead and Silver ores. Eligibility is node-type based, so manually placed blocks of the same natural type behave identically. Constructed nodes, industrial parts and nodes with custom digging or metadata preservation are excluded from expanded mining.

A T1 primary requires head durability and zero coal. Each extra costs one reserve unit. A plain Coal Lump from the main inventory contributes 40 units at the moment an extra is attempted. T2 and T3 spend 20 FE on every successful node. Power and head units are reserved before the original dig handler. Ordinary drops, ore yields, overflow, callbacks and falling updates use the native path. The operation has a per-player recursion guard and checks successful destruction before retaining the debit. A rejected operation restores the reserved stack if it can still identify it. One short original mechanical sound plays after a successful operation.

## Item state and charging

| Metadata | Meaning |
| --- | --- |
| `drill_version` | Schema version 1 |
| `drill_id` | Per-body identity, retained during upgrades |
| `drill_mode` | Tier-permitted stable mode ID |
| `drill_head`, `drill_head_remaining` | Head material and remaining integer units |
| `drill_energy`, `drill_fuel` | Stored integer FE and T1 reserve units |

The tool item ID determines tier. Legitimate crafted stacks are initialized in the craft callback. An unworn T2 or T3 with entirely empty metadata is accepted by charging and maintenance as an empty body. It starts with zero head durability and zero FE, and accepts an ordinary replacement head through maintenance. Other malformed state is rejected. Preview inspects the original craft grid and denies upgrades containing invalid source state. The final craft callback commits the validated state from the ingredient snapshot. The allocator keeps only its last identity in mod storage. All balances belong to their corresponding ItemStack.

`luantorio.chargeable.register_item` takes the item name, capacity, per-second intake and state read/write adapters. `inspect` exposes current charge, capacity, remaining space, and the intake limit. `insert` returns the accepted integer amount and an updated copy for the caller to commit. The LV station has a separate 2000 FE buffer, a 400 FE/s input, a 400 FE/s charging limit, and a single manual-only tool inventory. T2 and T3 accept up to 400 FE/s. The station validates and commits both balances. Disabled, empty, unsupported and full slots spend zero. Idle stations can receive FE. An empty station with a nonzero buffer requires a confirmed discharge to dismantle. No logistics adapter is exposed.

Air right-click and sneak-right-click on a node open maintenance. Ordinary node right-click remains available. The mode selector displays five graphical patterns. The replacement selector displays three actual item icons with stock, tooltips and one highlight. An explicit replacement consumes one ordinary head, updates the wear and head, and preserves charge, reserve and mode. Mode and replacement actions recheck an exact stack at its original slot under a per-viewer token. A shared HUD check runs every 0.25 seconds while mining itself is event-driven.

## Files

- Runtime and interfaces in [api_drills.lua](../../api_drills.lua), [api_chargeable.lua](../../api_chargeable.lua), [drills.lua](../../drills.lua), [drills_ui.lua](../../drills_ui.lua), [charging_station.lua](../../charging_station.lua), and [init.lua](../../init.lua).
- English and Russian strings in [luantorio.en.po](../../locale/luantorio.en.po) and [luantorio.ru.po](../../locale/luantorio.ru.po).
- The three redesigned tools use 128×128 inventory icons and separate 512×512 tool-only and two-handed renders. The [Blender models and render script](../../tools/render_drill_wield.py) generate the icons, poses, and spin frames. The [frame packer](../../tools/pack_drill_spin.py) builds the animation sheets. The [media generator](../../tools/generate_drill_media.py) builds the head sprites, mode icons, station tiles, and 0.31-second mono Ogg Vorbis sound.
- Runtime fixture and actual client capture script in [init.lua](init.lua) and [capture.py](capture.py). The [existing Assembler regression](../tier2p8/init.lua) accounts for the new catalog entry. Handbook and maintenance rules in [Technical Architecture](../../Luantorio%20Technical%20Architecture.md) and [AGENTS.md](../../AGENTS.md).

## Verification

Run the client fixture with the installed Luanti and Minetest Game, Pillow, python-xlib and Xvfb. The longer full-charge measurement takes about 40 seconds. The command creates its own loopback world.

```sh
LUANTI_TEST_FULL_CHARGE=1 python tests/tier2p9_1/capture.py /tmp/luantorio-drill-verification
```

Measured from empty to full with separate LV grids, each with a prefilled 2000 FE station buffer and five Solid-Fuel Generators supplying their stored energy at up to 80 FE/s each.

| Drill | Battery | Nominal | Measured |
| --- | ---: | ---: | ---: |
| T2 | 8000 FE | 20 s | 19.872 s |
| T3 | 16000 FE | 40 s | 40.016 s |

The Coal Power Plant and MV–LV Transformer independently charged a station from an empty buffer in the runtime fixture. The client extracted and reinserted a partially charged drill through the station slot, rejected a head item, and disabled the station. A clean server restart preserved both a player's drill state and the station's separate stored FE and inserted tool, including unrelated test metadata.

The empty-body regression inserted a metadata-free T2 directly and shift-clicked a metadata-free T3 into the charger. Both received FE and kept zero head durability. Air right-click on another empty body initialized its maintenance state. Run these focused checks with `LUANTI_TEST_EMPTY_ONLY=1 LUANTI_CAPTURE_LANG=en`.

The client created T1 through ordinary crafting and upgraded worn T1 and exhausted T2 through shift-click crafting. It mined all five patterns, held the mining button while walking through a three-block-deep tunnel, and verified floor and ceiling excavation. The runtime fixture also evaluated all five patterns on all six faces, including cardinal and diagonal yaw and nearly vertical aim. The English UI changed mode, selected Steel, and installed one replacement while keeping exact battery FE. Both catalogs pass `msgfmt --check`.

The runtime fixture rejected unstarted and early digging, protected primary and secondary targets, out-of-range candidates, harder candidates, and constructed secondary nodes. It checked ordinary Coal Ore drops, 40 extra nodes per Coal Lump, 19 FE rejection, one-block and expanded-area FE debits, exhaustion survival, occupied-machine restrictions, and a custom callback that moved the drill before refusing the dig. Charging checks covered 37 FE input, 400 FE in one step, a battery with 25 FE free, full batteries, disabled charging, malformed stacks, T1, and MV rejection. The current transport tier isolation, industrial/Warfare interoperability, Assembler production, and Coal Power Plant generation suites pass.

### Single-node mining measurements

The server timestamps span the client's native punch to successful digging callback in local Luanti 5.18.1 runs. Each median and range below uses five observations across development runs. Frame timing and occasional repeat attempts contribute to the observed ranges. The tested effective engine parameters match the specified 1×, 1.5× and 2× capability multipliers. Player movement and the game's repeat-dig delay separately affect tunnel throughput.

| Tool | Stone median (range), ms | Dirt median (range), ms |
| --- | ---: | ---: |
| Diamond Pickaxe / Diamond Shovel | 174.1 (167.4–182.8) | 100.6 (84.3–101.0) |
| Drill T1 | 167.6 (151.4–427.7) | 84.8 (84.3–100.0) |
| Drill T2 | 101.0 (100.8–103.2) | 67.7 (67.4–218.4) |
| Drill T3 | 84.6 (70.1–188.7) | 51.2 (50.3–101.2) |

### Limits of verification

The measured sessions used one active miner at a time. Multi-player mining throughput, mapblock unload during a click, an injected station inventory-write failure, dropped-tool pickup, and full-inventory and falling-node edge cases were outside the executed runs. The stock mod offers no standalone LV storage node to exercise as a station supply. The audio file and positional event were exercised with sound enabled in the client. The listening impression remains unmeasured.

The native timing allowance accounts for network and simulation jitter. A missing usable face limits an operation to the primary. Custom dig callbacks that move an ItemStack beyond the player's inventories or rewrite its reserved metadata can prevent a safe refund. The common paths use synchronous checked Lua writes. Crash atomicity across player, map and mod-storage saves remains unverified.

### Client captures

[Drill T1](../../screenshots/drills/drill-t1-wield.png) · [Drill T2](../../screenshots/drills/drill-t2-wield.png) · [Drill T3](../../screenshots/drills/drill-t3-wield.png)

[Drill activation in the Luanti client](../../screenshots/drills/drill-activation.gif) shows the steady housing and animated bit. Client checks covered activation on all three tiers, release, swapping to a regular item, the `/drillview` preference, and a nine-block dig costing 180 FE.

[1×3 tunnel](../../screenshots/drills/drill-t1-tunnel.png) · [2×3 wall](../../screenshots/drills/drill-t2-wide.png) · [3×2 wall](../../screenshots/drills/drill-t2-horizontal.png) · [3×3 wall](../../screenshots/drills/drill-t3-tunnel.png) · [Floor](../../screenshots/drills/drill-floor.png) · [Ceiling](../../screenshots/drills/drill-ceiling.png)

[Head selector, English](../../screenshots/drills/drill-head-selector-en.png) · [Head selector, Russian](../../screenshots/drills/drill-head-selector-ru.png) · [Head replaced](../../screenshots/drills/drill-head-replacement.png)

[Station block](../../screenshots/drills/drill-charging-station-block.png) · [Station UI, English](../../screenshots/drills/drill-charging-station-en.png) · [Station UI, Russian](../../screenshots/drills/drill-charging-station-ru.png)

[HUD without extra fuel](../../screenshots/drills/drill-no-fuel.png) · [HUD without enough FE](../../screenshots/drills/drill-no-energy.png) · [HUD with an exhausted head](../../screenshots/drills/drill-exhausted.png)
