# Coal Power Plant and MV Assembler

[Architecture index](README.md)

## 17. Coal Power Plant

The Coal Power Plant is the first industrial MV generator. Assemble it using existing Constructor components, early alloys and universal construction blocks. Its only obtainable new block is `luantorio:coal_power_plant_controller`. The structure ID is `coal_power_plant`, version 1. Its construction controller becomes `luantorio:coal_power_plant_controller_formed` when wrench-formed and `luantorio:coal_power_plant_controller_active` while generating.

### Controller recipe and structure

Craft one controller in the ordinary crafting grid.

| Left | Center | Right |
| --- | --- | --- |
| Reinforced Plate | Induction Coil | Reinforced Plate |
| Brass Bushing | Steel Shaft | Steel Impeller |
| Brass Tube | Stamped Refractory Casing | Brass Tube |

Each layer reads front to back. Stack the layers from foundation to upper equipment.

| Foundation | Main equipment | Upper equipment |
| --- | --- | --- |
| `SSS` | `ICT` | `BB.` |
| `SSS` | `BBT` | `BBT` |
| `SSS` | `WBE` | `H..` |

Use nine Industrial Casings (`S`), eight Refractory Casings (`B` and `H`), three Reinforced Casings (`T`), one controller (`C`), one Item Input Port (`I`), one Fluid Input Port (`W`) and one MV Energy Port (`E`). Reserve the three actual air positions marked `.`. The controller is the center of the front row of the middle layer. Its three ports follow the structure rotation.

| Port ID | Controller-local offset | Outward face | Resource |
| --- | --- | --- | --- |
| `coal_input` | `(-1, 0, 0)` | Left | `fuel` inventory |
| `water_input` | `(-1, 0, 2)` | Left | `water` tank |
| `power` | `(1, 0, 2)` | Back | MV output from shared controller FE |

The formed design has a metallic foundation, cylindrical boiler and combustion chamber, turbine and generator, decorative Brass pipes, chimney and three functional connectors. Every mesh lies inside its own node. The generated mapping in `coal_plant_geometry.lua` lists all 24 position-specific hidden nodes with the `luantorio:coal_power_plant_` prefix. The additional active controller shares the idle controller mesh, for 25 hidden registrations, 24 original OBJ files and 2,460 triangles across a formed plant. There are two 64×64 atlases, one 32×32 construction front, and one three-second turbine sound. The three textures together use about 8 KiB. There are zero permanent decorative entities and at most one generation timer per plant. The Multiblock Modeling Toolkit reproduces the meshes, UV atlases and nodeboxes from the plant manifest and Python model. The compatibility entry point remains `tools/generate_coal_plant_assets.py`. Its optional `--sound` flag reproduces the original turbine loop using FFmpeg.

### Fuel, Water and MV

The controller has one slot for ordinary Coal Lumps, a 100 L Water tank with 4 L/s automated intake, and a 16,000 FE buffer with 320 FE/s maximum MV delivery. No startup power is needed. The timer generates precisely 320 FE and consumes 1 L Water per successful one-second step. A Coal Lump supplies ten steps, or 3,200 FE. The plant loads Coal only when a step can run. When blocked or disabled it preserves the remaining loaded fuel entitlement. Stored energy delivery continues while generation is disabled and the MV port is live. An entirely full buffer supplies up to 50 seconds of 320 FE/s output.

Manual or automated Coal goes to the same slot. A compatible Brass Pipe can feed the input directly. Vanilla Water and River Water buckets both supply 10 L of normalized Water and return an empty bucket. Water can be withdrawn in batches of 10 L, returning an ordinary Water bucket. Bucket controls require Minetest Game's Bucket items. Manual exchanges require a held plain bucket, proximity, permission, and space for the result. The plant can start on one bucket and then power an LV Water Pump through an MV–LV Transformer. The pump can produce up to 2 L/s at 10 FE/L. The plant itself uses 1 L/s at full generation.

Generation captures the controller identity and all four resource balances before committing. It checks the Fluid API's exact extraction result, updates the Coal slot, FE and remaining fuel, and verifies the new state. A failed commit restores previous resource balances where possible. If restoration cannot be verified, the fault requires inspection and disables further generation. The timer executes at most one live generation step per callback. Intake, inventory changes, enablement and FE withdrawal wake eligible work without accruing blocked production time. The UI shows recent actual generation and Water use separately from delivered FE and automatic Water intake. Generation reporting uses a one-second sample in the existing half-second grid scheduler.

### Catch-up, effects and maintenance

The steam lines, combustion glow, smoke and turbine sound are decorative.

This controller opts into the `clock = "game"` multiblock clock, so unavailable intervals use elapsed world game seconds. Catch-up is capped at 86,400 eligible game seconds. If `C` is available Coal, `R` loaded seconds, `W` liters, `E` stored FE and `T` eligible seconds, the commit runs for `N = min(T, R + 10*C, W, floor((16000-E)/320))`. It loads `ceil(max(0, N-R)/10)` new Coal, debits `N` Water and credits `320*N` FE. At most 50 steps fit in an empty buffer. Catch-up uses local stores and plays no effects. The normal timer drives the active panel, amber combustion grate, one positional loop and one short chimney puff every third successful step.

Right-click the controller for the operating or construction interface. Use the Factory Wrench to form and repair. Sneak-right-click to unform. The operating interface shows the fuel slot, remaining burn, Water, FE, rates, grid and bucket controls. Maintenance recovers unused Coal, allows confirmed disposal of remaining loaded fuel or stored FE, and opens the stored-fluid interface for bucket recovery and confirmed disposal of partial amounts. Drain FE into a compatible MV network with generation disabled if it should be retained. Dismantling requires a released structure, empty stores and zero loaded fuel. Forms track separate viewers and reject stale identities and binding generations.

### Files and verification

Code added in this task includes `api_multiblock_visuals.lua`, `coal_power_plant.lua`, `coal_power_plant_ui.lua`, `coal_plant_geometry.lua`, `tools/generate_coal_plant_assets.py`, and the two files under `tests/tier2p7/`. Existing files updated are `api_multiblock.lua`, `api_multiblock_ui.lua`, `api_fluids.lua`, `api_fluid_ui.lua`, `api_energy.lua`, `crafts.lua`, `init.lua`, both Luantorio PO catalogs, `AGENTS.md` and this architecture document. Original visuals are under `models/luantorio_coal_plant_*.obj`, `textures/luantorio_coal_plant_*.png` and `sounds/luantorio_coal_plant_turbine.ogg`. Captures are under `screenshots/coal-plant-*.jpg`.

Run `bash tests/tier2p7/run.sh lifecycle|generation|automation|restart|scale` with one suite name per invocation. Each suite uses a disposable world. Set `LUANTI_TEST_PORT` when running suites concurrently.

The numerical examples produced these final states. Each cell lists unused Coal, Water in L, stored FE and loaded fuel seconds. The tests use real node timers for live generation and the production callback for the specified catch-up inputs.

| Spec example | Live generation | Local catch-up |
| --- | --- | --- |
| A | 4 / 19 / 320 / 9 | 15 / 50 / 16000 / 0 |
| B | 0 / 0 / 3200 / 0 | 8 / 0 / 4160 / 7 |
| C | 5 / 0 / 640 / 8 | 3 / 12 / 3560 / 8 |
| D | 5 / 20 / 15700 / 4 | 9 / 97 / 15960 / 7 |
| E | 5 / 19 / 16000 / 3 | 0 / 6 / 1280 / 0 |
| F | 3 / 20 / 840 / 5 | 4 / 20 / 1000 / 5 |

- The lifecycle suite checked exact original casing alternatives and param2, all rotations, three real air cells, endpoint faces, idempotent formation, a failed mid-transformation swap, rejected stale bindings, partial appearance reconciliation, damage with stored resources and delayed collision cleanup. A real client also remained in an expanding foundation cell during damage and the casing was restored after the player moved away.
- The generation suite checked Coal filtering, Water-only storage, rollback after a short Water extraction and a late loaded-fuel write, and 160 FE per half-second into a real MV load while generation was disabled. The plant's MV port remained at zero stored FE. Two simulated viewers confirmed their own loaded-fuel and FE disposals independently, and an action from a stale formed session left stored FE intact.
- The logistics fixture loaded Coal from a Cache through a conveyor and started with one manual Water bucket and empty electrical buffers. The plant powered the existing MV–LV Transformer and LV Water Pump. A shared pipe fed two plants for a 30-second sample. The final run measured 2.00 L/s of pump production and 1.00 L/s into each plant. The plant tanks held 8 L and 1 L at the end. A stocked pipe independently demonstrated the full 4 L/s intake limit. Reported live generation peaked at 320 FE/s.
- Restart checks preserved placement UID, instance, generation, orientation, inventories and both stores. An intact construction port with a saved binding reformed on recovery. A released foundation mesh with a saved obstruction restored after its space cleared. Four additional seconds of temporary map unavailability accounted for 4 L of Water and 1,280 FE on resumption. A cloned legacy-format LV grid regained its membership index without changing equipment resource metadata.
- Previous fixtures passed for LV allocation, MV cable and transformer operation, shared-owner reservations, late energy rollback, the Alloy Furnace's 18 ingredient combinations and Bronze, Coke Oven, conventional Coal and Coal Coke fuel durations, Forge, LV generators and electric machines, Brass Pipe and fluid equipment, item routing and lifts, and Warfare's Constructor integration.

Measured on Luanti 5.18.1 in a local singlenode test world. Times are the total server-side time for each batch of plants. Formation includes binding and persistence, and release includes safe appearance restoration. These are sample times for isolated plants. They exclude player rendering and the cost of a connected 100-plant fluid and power grid.

| Plants | Form | Recheck | One live step per plant | Unform |
| ---: | ---: | ---: | ---: | ---: |
| 1 | 1.22 ms | 0.28 ms | 0.34 ms | 1.24 ms |
| 10 | 14.39 ms | 4.38 ms | 2.41 ms | 6.53 ms |
| 100 | 198.30 ms | 24.51 ms | 33.84 ms | 169.10 ms |

A 1280×900 Luanti client rendered the boiler seams and connector boundaries in all four rotations. The client also checked collision-safe restoration after damage. English and Russian text, gauges and all four player inventory rows fit in the operating UI. Client verification covered one plant at a time. The 100-plant benchmark measured structural and generation work on the server. Targeted save faults covered partial visual persistence and temporary map unavailability. The sound asset is three seconds of mono Vorbis. The screenshot fixture ran with sound output disabled.

- World views [Before forming](../../screenshots/coal-plant-before.jpg), [Generating](../../screenshots/coal-plant-generating.jpg), [Following damage](../../screenshots/coal-plant-damage.jpg).
- Formed orientations [0](../../screenshots/coal-plant-orientation-0.jpg), [1](../../screenshots/coal-plant-orientation-1.jpg), [2](../../screenshots/coal-plant-orientation-2.jpg), [3](../../screenshots/coal-plant-orientation-3.jpg).
- Operating forms [English](../../screenshots/coal-plant-operating-en.jpg), [Русский](../../screenshots/coal-plant-operating-ru.jpg).
- Construction forms [English](../../screenshots/coal-plant-construction-en.jpg), [Русский](../../screenshots/coal-plant-construction-ru.jpg).

## 20. MV Assembler

The MV Assembler has nine exclusive recipes for advanced mechanical and electronic components and one for the Diamond-Coated Drill Head. Advanced metallurgy adds three recipes. The Electric Constructor supplies the parts needed to craft the first controller. The Coal Power Plant supplies MV electricity. The Assembler uses neither fuel nor fluids. Tier 2 Task 08 specification (`Tier2p8.md`, absent from this checkout) · [Handheld mining drills](tools.md#21-handheld-mining-drills-and-lv-charging)

### Construction and ports

Structure `assembler` version 1 occupies a fixed 3×3×2 footprint in four horizontal orientations. Each layer below is front to back and left to right. Layers are bottom to top.

```text
SSS  ICO  RR.
SSS  JRE  RR.
```

| Symbol | Construction member | Quantity |
| --- | --- | ---: |
| `S` | `luantorio:industrial_casing` | 6 |
| `R` | `luantorio:reinforced_casing` | 5 |
| `C` | `luantorio:assembler_controller` | 1 |
| `I`, `J` | `luantorio:item_input_port` | 2 |
| `O` | `luantorio:item_output_port` | 1 |
| `E` | `luantorio:energy_port_mv` | 1 |
| `.` | Reserved air | 2 |

Craft one controller with Reinforced Plate, Electrum Wire, Reinforced Plate on the top row, Steel Gear, Reinforced Casing, Steel Shaft on the middle row, and Induction Coil, Insulating Substrate, Induction Coil on the bottom row. The crafting casing is additional to the five Reinforced Casings in the footprint.

| Port ID | Controller-relative offset | External face | Resource |
| --- | --- | --- | --- |
| `input_a` | `(-1, 0, 0)` | Left | `src_a` |
| `input_b` | `(-1, 0, 1)` | Left | `src_b` |
| `output` | `(1, 0, 0)` | Right | `dst` |
| `power` | `(1, 0, 1)` | Rear | MV input |

The MV port accepts up to 160 FE per 0.5-second distribution cycle, or 320 FE/s. It charges the controller's single 8000 FE buffer while formed, including while idle, blocked or disabled. The Assembler has no energy output and spends zero FE while idle. The scheduler shares available generation with other consumers such as the MV–LV Transformer. The controller owns all three one-slot inventories, recipe selection, enable state, FE, signatures, work and timing. Bound ports validate identity and outward face before access. Bulk insertion splits offers at the registered stack limit and returns the remainder. Output extraction can take only completed items from `dst`.

### Assembly Recipe API

`luantorio.recipes.register_assembling(def)` accepts a stable unique `id`, translated `label`, `input_a` and `input_b` tables with `items` and `count`, a complete `output` ItemStack or equivalent representation, and integer `energy` per batch. Alternatives are explicit and use the same required count per ingredient role. Inputs and a complete output batch must fit one inventory slot. Costs up to the signed 32-bit metadata limit can exceed 8000 FE through incremental work. Register extensions after Luantorio and all referenced items are loaded.

`luantorio.recipes.get_assembling(id)` and `luantorio.recipes.assembling` return independent deep copies. The catalog uses registration order, including extensions present when the catalog refreshes. Work signatures cover recipe ID, sorted alternatives, counts, output item identity, count, wear and sorted metadata, cost, and the actual accepted identities of A and B. Labels and the order of alternatives are irrelevant to compatibility. Removing a required quantity or changing an actual ingredient resets work. A changed recipe signature keeps old work gated until explicit cancellation. Customized inputs are available for authorized extraction.

| Component and recipe ID | Input A | Input B | Yield | FE per batch | Full-power seconds |
| --- | --- | --- | ---: | ---: | ---: |
| `rotor` | 1 Steel Shaft | 1 Reinforced Plate | 1 | 480 | 3 |
| `stator` | 1 Reinforced Plate | 2 Induction Coils | 1 | 640 | 4 |
| `electric_motor` | 1 Rotor | 1 Stator | 1 | 1200 | 7.5 |
| `bearing` | 1 Steel Shaft | 1 Brass Bushing | 2 | 480 | 3 |
| `gearbox` | 1 Electric Motor | 2 Steel Gears | 1 | 1000 | 6.25 |
| `printed_circuit_board` | 1 Insulating Substrate | 2 Electrum Wires | 1 | 600 | 3.75 |
| `contact_module` | 1 Electrum Wire | 1 Solder Wire | 1 | 480 | 3 |
| `basic_control_circuit` | 1 Printed Circuit Board | 2 Contact Modules | 1 | 960 | 6 |
| `servo_motor` | 1 Electric Motor | 1 Basic Control Circuit | 1 | 1600 | 10 |

Each output uses the `luantorio:` namespace. The cumulative assembly costs from Constructor components are 2320 FE for an Electric Motor, 3320 FE for a Gearbox, 2520 FE for a Basic Control Circuit and 6440 FE for a Servo Motor. In a continuously supplied four-stage line the Electric Motor's theoretical eight-per-minute rate limits Gearbox output. Four Assembler controllers can draw 640 FE/s in working demand. At eight completed Gearboxes per minute the calculated assembly-work average is 442.67 FE/s, excluding buffer changes and upstream surplus production.

### Production and maintenance

The new controller starts enabled and selects Rotor. Recipes change only by player selection and require zero unfinished work and compatible occupied inputs. Inventory access checks the controller placement UID and binding generation, player distance and protection. Drag-and-drop filters are the same as conveyor filters. Shift-click can target A or B per viewer and extract from each of the three inventories. The English and Russian interfaces show the selected recipe, ingredients, output, exact progress, buffer, measured work during live assembly, nominal duration, and power limits. The shared catalog retains scroll and input destination across refreshes.

One one-second controller timer spends at most 160 FE per live callback, even after a delayed trigger. With both complete inputs and room for the full yield, it computes supported batches from actual inventory counts and output capacity. It invests the minimum of the budget, stored FE and FE needed for those batches. Work left after a completion carries into the next eligible batch. Unused budget expires. The Alloy Furnace and Assembler use the same two-input transaction, which writes and verifies both ingredient debits, full output, buffer and work. A failure attempts every rollback and invalidates the structure. An uncertain rollback sets a persistent recovery flag and requires manual inspection. This synchronous transaction does not provide crash-atomic durability across persisted map data and ModStorage.

Blockage, no electricity, disable, damage, suspension and unforming preserve compatible work. Cancelling or resetting incompatible inputs discards invested work without refund. The Universal Multiblock API stops transfers during invalidation or suspension. Damage requires explicit repair with the Factory Wrench. Maintenance shows inventories, recipe, enable state, work and stored FE. An authorized player can recover inventories, cancel work or confirm stored FE discharge after unforming or damage. Digging requires a released structure, empty inventories and FE, cleared work, and a suitable tool.

Catch-up uses at most 86400 eligible world game seconds when a valid structure resumes. It uses the same transaction with a time budget of `floor(seconds * 160)`. It consumes only persisted ingredients, compatible prior work, stored FE and actual output capacity. Historical network deliveries, extraction, replenishment and effects are excluded. Time is accounted once through the Multiblock API.

### Formed appearance and verification

Keep the manipulator static and the formed appearance free of permanent decorative entities.

The 16 member mappings use the standard Formed Mesh Variants API. The controller's hidden `luantorio:assembler_controller_formed` and `luantorio:assembler_controller_active` variants share one mesh and differ in atlas and light. The orange static manipulator and gripper sit above a work surface on a shared platform. The blue and green item feeds and the right output have belt-height guides. The rear gold connector marks the MV input. All geometry and nodeboxes fit their physical cells. Damage and unforming use the existing collision-aware restoration logic. The active atlas, task light and one positional mechanical loop follow successful live work and stop when operation pauses.

The repository Modeling Skill was used in Create mode. Sources, generated files, runtime verification details, reproducible commands, screenshot links and remaining limits are in the [Task 08 verification report](../../tests/tier2p8/README.md). [Model source](../../tools/machine_models/assembler/model.py) · [Manifest](../../tools/machine_models/assembler/manifest.json) · [Formed preview](../../screenshots/modeler/assembler.png)
