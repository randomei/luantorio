# Advanced and powder metallurgy

[Architecture index](README.md)

## 25. Advanced and powder metallurgy

Molybdenite, Cobaltite and Wolframite scatter in `default:stone` at a lower limit of −31000 with cluster size 3. Molybdenite uses a −256 ceiling, scarcity 2744 and target of six ore nodes per cluster. Cobaltite uses −384, 4096 and five. Wolframite uses −512, 5832 and four. Molybdenite and Cobaltite inherit Gold Ore's `cracky = 2` and Wolframite inherits Diamond Ore's `cracky = 1`. Their matching ore nodes drop one lump. Each is explicitly eligible for geological excavation and costs two head units. In existing worlds, discover the minerals in newly generated underground terrain.

The Electric Crusher converts each ore block or lump into one corresponding crushed ore for 360 FE, 360 FE or 480 FE, respectively. The Industrial Sieve uses 120 FE per crushed ore to produce two Molybdenum, Cobalt or Tungsten Concentrates and one Gravel. Neither ordinary cooking nor Electric Smelter fallback provides a route from these ore blocks, lumps, crushed ores or concentrates to their metals. Cobalt Dust has a dedicated Electric Smelter recipe that produces one Cobalt Ingot for 320 FE. The Advanced Alloy Furnace turns eight industrial Steel Ingots and one Molybdenum Ingot into nine Molybdenum Steel Ingots for 2400 FE.

### Refractory Furnace

The 3×3×3 structure has 27 physical members. From bottom to top, its rows are `RRR/RRR/RRR`, `ICO/JBB/BBE`, and `BBB/BBB/BBB`, where R is Reinforced Casing and B is Refractory Casing. The controller C is front-center. I and J feed its `src_a` and `src_b` slots through the left face at local offsets (−1, 0, 0) and (−1, 0, 1). O exposes `dst` through the right face at (1, 0, 0). E is a rear MV inlet at (1, 0, 2). The layout and faces rotate together. The shaped controller recipe uses Reinforced Plates, an Induction Coil, Stamped Refractory Casings, a Reinforced Casing, Electrum Wires and the MV Assembler's Basic Control Circuit.

The controller owns three one-slot inventories, selected recipe, work, enable state and the 8000 FE buffer. It takes up to 160 FE per half-second MV cycle. The one-second timer invests at most 160 FE, including batches completed within the same callback. Complete inputs and room for the entire yield are required before spending. The shared batch transaction verifies inventory and metadata writes, rolls them back on failure, and invalidates the structure on failure. An uncertain rollback sets the recovery flag.

`luantorio.recipes.register_refractory(def)` takes a stable `id`, translated `label`, `input_a` and optional `input_b` tables with registered `items` and `count`, a complete output stack, and positive integer `energy` within the signed 32-bit limit. Costs can exceed the buffer through incremental work. `get_refractory(id)` and the `refractory` catalog return independent snapshots. Compatible work uses normalized recipe data and the actual identities of required inputs. A changed recipe signature gates invested work until cancellation. Existing unused Input B items stay visible and extractable. Insertion into unused B is rejected, and modifying that stock has no effect on work.

The graphical catalog exposes manual selection, ingredient and output counts, work, stored FE, live rate, duration, cancellation and maintenance. Disable and blockage pause spending while an intact furnace can still charge. Local catch-up uses up to 86400 eligible game seconds, compatible saved work, present ingredients, complete output space and stored FE. Historical network deliveries, extraction and effects are excluded. The stopped controller preserves compatible work until operation resumes.

| Recipe ID | Input A | Input B | Output | FE |
| --- | --- | --- | --- | ---: |
| `molybdenum_reduction` | 2 Molybdenum Concentrate | 1 Coal Coke | 2 Molybdenum Ingots | 1600 |
| `cobalt_reduction` | 2 Cobalt Concentrate | 1 Coal Coke | 2 Cobalt Dust | 1280 |
| `tungsten_reduction` | 2 Tungsten Concentrate | 1 Coal Coke | 2 Tungsten Dust | 2400 |
| `tungsten_sintering` | 1 Tungsten Dust | — | 1 Tungsten Ingot | 960 |
| `tungsten_carbide` | 2 Tungsten Dust | 1 Coal Dust | 2 Tungsten Carbide Powder | 1600 |
| `cemented_carbide` | 8 Tungsten Carbide Powder | 1 Cobalt Dust | 8 Cemented Carbide | 3200 |

### Components and formed presentation

Keep the six Constructor components and the three Assembler components exclusive to their respective recipe families.

The Electric Constructor makes Molybdenum Steel Plates, Shafts and Gears, Tungsten Rods and Wires, and Carbide Cutting Inserts. The latter consume Cemented Carbide. The MV Assembler makes Heavy-Duty Bearings with Bronze Bushings, Tungsten Heating Elements and Carbide Drill Heads. The Carbide head lasts 3600 units on all tiers and uses the existing replacement, charging, upgrade and ItemStack persistence paths.

The model has 27 formed mappings and an active controller with the same mesh and boxes. The controller swaps to its amber inspection slit and lit panel on live work and uses the existing smelter sound with a short particle near the front. Collision-aware release restores the original construction blocks and orientations. Regenerate with `python -m tools.multiblock_modeler build refractory_furnace` and `python tools/generate_metallurgy_media.py`. The report records geology counts, real balances from the factory fixture, independent export validation, and client images. [Verification and recipe details](../../tests/tier2p9_6/README.md)
