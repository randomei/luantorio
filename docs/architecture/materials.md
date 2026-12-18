# Starter resources and Tier 2 components

[Architecture index](README.md)

## Biofuel railway components

The Ethanol Engine is a passive stackable component (99). The standard 3×3 recipe makes one from Reinforced Plate / Brass Tube / Reinforced Plate, Bearing / Steel Shaft / Bearing, and Steel Gear / Basic Control Circuit / Steel Gear.

The Biofuel Locomotive stacks to one and starts empty. Its 3×3 recipe uses Reinforced Plate / Brass Tube / Reinforced Plate, Industrial Casing / Ethanol Engine / Industrial Casing, and Bearing / Steel Gear / Bearing. Industrial Steel and Brass enter through their existing recipes. The Basic Control Circuit is made in the MV Assembler. The progression fixture checks both recipes against the installed production chain. [Railway controls and fuel](railway.md#biofuel-locomotive) · [Verification](../../tests/tier2p10/biofuel_locomotive/README.md)

## 6. Starter Resources and Construction

The Tier 1 Coal Locomotive stacks to one and starts empty. Craft it with Iron Plate / Iron Rod / Iron Plate, Industrial Casing / Furnace / Industrial Casing, and Bronze Bushing / Iron Gear / Bronze Bushing. The ordinary Furnace and Forge supply the early pieces. Craft Bronze Ingots from Copper and Tin and make both bushings from one Bronze Ingot in the LV Constructor. The progression fixture proves reachability with the Tier 2 production paths disabled. [Coal Locomotive verification](../../tests/tier2p10/coal_locomotive/README.md)

The ordinary 3×3 recipe for one Railway Station T1 uses Iron Plate / Iron Gear / Iron Plate, Industrial Casing / Chest / Industrial Casing and Iron Plate / Bronze Bushing / Iron Plate. The Forge, ordinary recipes and LV Constructor cover the prerequisites. The progression fixture verifies the exact grid and reachability with Industrial Steel and MV production excluded. The placed station has no electrical requirement. [Station verification](../../tests/tier2p10/railway_station_t1/README.md)

The opening ore-processing description records the original starter route. The current Crusher and Sieve route supersedes its direct-to-dust step. [Current recipes and migration](machines.md#22-industrial-sieve-and-ore-processing)

* Lead, silver, zinc, saltpeter, and sulfur generate in newly explored Minetest Game stone. Their ores and lumps yield two dusts in the Electric Crusher. Tin recipes use Minetest Game's tin.
* Zinc dust and copper dust craft two Brass Blend. Each blend smelts into one Brass Ingot in a furnace or Electric Smelter.
* When the TNT mod is enabled, one each of Coal Dust, Saltpeter Dust, and Sulfur Dust craft five Gun Powder. This replaces Minetest Game's coal lump and gravel recipe.
* The Tier 0 Forge makes basic components with solid fuel. The Forge itself uses only Minetest Game materials. Its parts let players craft their first Solid-Fuel Generator, LV cables, and Tier 1 Electric Constructor at the crafting grid.
* The Electric Constructor retains the same basic component recipes and supports Constructor-exclusive recipes, including Warfare ammunition parts.
* The wrench, belt, lift, and Solid-Fuel Generator each use one Iron Gear per craft. The Crusher and Constructor use two. Splitters and mergers each use one Iron Gear and one Tin Gear. Belt and lift recipes yield four and two blocks per craft respectively. Warfare's Basic Turret uses one Iron Gear.

### Minecart crafting

The Tier 1 Passenger Minecart stacks to one. Its 3×3 recipe is Iron Plate / Wool / Iron Plate, Wood / Industrial Casing / Wood, and Bronze Bushing / Iron Rod / Bronze Bushing. Wool and wood use the ordinary Minetest Game groups. The LV Constructor supplies the Iron Plate, Iron Rod, Iron Gear and Bronze Bushing. Industrial Casing uses the Iron Gear and ordinary iron ingots. [Passenger Minecart](railway.md#passenger-minecart)

Both freight minecart items stack to one. Craft each in the ordinary 3×3 grid. The T1 recipe uses Bronze Bushings from the LV Constructor. The T2 upgrade uses Industrial Steel components and Bearings from the MV Assembler. Retrieve an emptied and uncoupled T1 wagon to use its ordinary item in the upgrade. The native crafting guard rejects a T1 with wear or metadata. [Freight controls](railway.md#minecarts)

| Output | Top row | Middle row | Bottom row |
| --- | --- | --- | --- |
| `luantorio:minecart_t1` | `luantorio:iron_plate`, `group:wood`, `luantorio:iron_plate` | `luantorio:iron_plate`, `luantorio:industrial_casing`, `luantorio:iron_plate` | `luantorio:bronze_bushing`, `luantorio:iron_rod`, `luantorio:bronze_bushing` |
| `luantorio:minecart_t2` | `luantorio:reinforced_plate`, empty, `luantorio:reinforced_plate` | `luantorio:bearing`, `luantorio:minecart_t1`, `luantorio:bearing` | empty, `luantorio:steel_shaft`, empty |

Each Tier 1 freight device has a one-row shaped craft using the T1 Conveyor, vanilla Chest and a matching item port. The Minecart Loader uses `luantorio:conveyor` / `default:chest` / `luantorio:item_input_port`. The Minecart Unloader uses `luantorio:item_output_port` / `default:chest` / `luantorio:conveyor`. Each craft yields one device. The progression fixture checks reachability with Tier 2 production excluded. [Freight devices](railway.md#freight-devices)

## 11. Tier 2 materials and components

### Vanilla Iron display names

Vanilla items keep their original registered IDs, recipes, and saved stacks. Luantorio changes descriptions after the optional vanilla modules have registered their items. Existing Luantorio recipes still use `default:steel_ingot` for Iron. Industrial recipes use the separate `luantorio:steel_ingot`. [vanilla_overrides.lua](../../vanilla_overrides.lua)

| English display name | Registered vanilla IDs |
| --- | --- |
| Iron Axe | `default:axe_steel` |
| Iron Ladder | `default:ladder_steel` |
| Iron Pickaxe | `default:pick_steel` |
| Iron Shovel | `default:shovel_steel` |
| Iron Sign | `default:sign_wall_steel` |
| Iron Ingot | `default:steel_ingot` |
| Iron Block | `default:steelblock` |
| Iron Sword | `default:sword_steel` |
| Iron Hoe | `farming:hoe_steel` |
| Iron Door | `doors:door_steel`, `doors:door_steel_a`, `doors:door_steel_b`, `doors:door_steel_c`, `doors:door_steel_d` |
| Iron Trapdoor | `doors:trapdoor_steel`, `doors:trapdoor_steel_open` |
| Flint and Iron | `fire:flint_and_steel` |
| Iron Block Slab | `stairs:slab_steelblock` |
| Inner Iron Block Stair | `stairs:stair_inner_steelblock` |
| Outer Iron Block Stair | `stairs:stair_outer_steelblock` |
| Iron Block Stair | `stairs:stair_steelblock` |
| Empty Heavy Iron Bottle | `vessels:steel_bottle` |
| Iron Bars | `xpanes:bar`, `xpanes:bar_flat` |
| Iron Bar Door | `xpanes:door_steel_bar`, `xpanes:door_steel_bar_a`, `xpanes:door_steel_bar_b`, `xpanes:door_steel_bar_c`, `xpanes:door_steel_bar_d` |
| Iron Bar Trapdoor | `xpanes:trapdoor_steel_bar`, `xpanes:trapdoor_steel_bar_open` |

### Registered materials and production

| Material | ID | Role or production |
| --- | --- | --- |
| Steel Ingot | `luantorio:steel_ingot` | Heavy machinery and structural parts. Produced in the Advanced Alloy Furnace. |
| Electrum Ingot | `luantorio:electrum_ingot` | MV equipment and electronics. Produced in the Advanced Alloy Furnace. |
| Solder Ingot | `luantorio:solder_ingot` | Electrical assembly. Produced in the Advanced Alloy Furnace. |
| Coal Coke | `luantorio:coal_coke` | Metallurgical feedstock made in the Coke Oven. Burns for 30 seconds as solid fuel. |
| Refractory Mix | `luantorio:refractory_mix` | 2 Clay Lumps and 1 Sand make 3 Mix in the shapeless crafting grid recipe. |
| Refractory Brick | `luantorio:refractory_brick` | 1 Mix makes 1 Brick in a Furnace in 4 s, or in the Electric Smelter for 160 FE through the cooking fallback. |

Brass supplies fluid pipes, valves, pumps, and fittings. Its existing dust-blend recipe and Warfare uses continue to apply. Copper supplies LV conductors and windings. Tin and lead feed Solder production. Silver and gold feed Electrum production. The industrial components have 32×32 inventory icons and English and Russian names.

### Constructor production

These recipes use the existing Constructor registry and appear in its scrollable catalog. The components in this table are Constructor-exclusive. Forge recipes remain for starter components.

| Component ID | Input per batch | Yield | Energy per batch |
| --- | --- | ---: | ---: |
| `luantorio:stamped_refractory_casing` | 2 Refractory Mix | 1 | 200 FE |
| `luantorio:induction_coil` | 2 Copper Ingots | 1 | 240 FE |
| `luantorio:iron_mesh` | 2 Iron Ingots | 1 | 200 FE |
| `luantorio:bronze_bushing` | 1 Bronze Ingot | 2 | 160 FE |
| `luantorio:reinforced_plate` | 2 Steel Ingots | 1 | 320 FE |
| `luantorio:steel_shaft` | 1 Steel Ingot | 2 | 200 FE |
| `luantorio:steel_gear` | 2 Steel Ingots | 2 | 320 FE |
| `luantorio:brass_bushing` | 1 Brass Ingot | 2 | 160 FE |
| `luantorio:brass_tube` | 1 Brass Ingot | 2 | 160 FE |
| `luantorio:electrum_wire` | 1 Electrum Ingot | 4 | 240 FE |
| `luantorio:solder_wire` | 1 Solder Ingot | 4 | 120 FE |
| `luantorio:insulating_substrate` | 1 Refractory Brick | 2 | 160 FE |
| `luantorio:steel_impeller` | 1 Steel Ingot | 1 | 240 FE |

### Metallurgy and assembly

The Advanced Alloy Furnace makes these alloys. See the dedicated furnace section for input alternatives, energy costs and Bronze.

| Alloy | Input | Yield |
| --- | --- | ---: |
| Steel Ingot | 4 Iron Ingots and 1 Coal Coke | 4 |
| Brass Ingot | 1 Copper Ingot and 1 Zinc Ingot | 2 |
| Electrum Ingot | 1 Gold Ingot and 1 Silver Ingot | 2 |
| Solder Ingot | 1 Tin Ingot and 1 Lead Ingot | 2 |

The MV Assembler makes nine advanced components from Constructor components and intermediate assemblies. It also makes Diamond-Coated Drill Heads and three advanced metallurgy components. [Component recipes](mv-machines.md#20-mv-assembler) · [Drill recipes and behavior](tools.md#21-handheld-mining-drills-and-lv-charging)

* The Coke Oven uses Iron, refractory parts and available Constructor components to produce Coal Coke and Creosote. The LV Advanced Alloy Furnace is buildable before the first industrial alloys and adds a Brass route using either ingots or dust.
* The Coal Power Plant and MV Assembler use available Constructor components for construction. The plant supplies MV electricity for assembly.
* Tier 2 and later industrial components stay out of the Forge. Rotor and Stator are Assembler-exclusive. The first Coal Power Plant and MV Assembler must remain craftable without Assembler-exclusive components.
* Conveyor T2 uses a Gearbox and Bearing. Conveyor Lift T2 uses an Electric Motor and Gearbox. Tier 3 power belongs to a later stage. Tier 2 Task 01 specification (`Tier2p1.md`, absent from this checkout)
