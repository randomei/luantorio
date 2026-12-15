# Tier 2 Task 09.5 implementation and verification

> This report records the original implementation. Task 10.1 changed T2 to Ethanol and moved new T3 tools and Charging Stations to Tier 3. [Current tool behavior and verification](../tier2p10/biofuel/README.md)

Chainsaw T1, T2 and T3 use the Diamond Axe's cutting times at 1×, 1.5× and 2× speed. All tiers have four-node reach and zero wear. Air right-click or sneak-right-click opens the graphical selector. Whole Tree is the default. Its first cut takes longer for each additional log and foliage block. The entire harvest finishes in the same operation as that first cut. Single Block is available for construction materials, small cuts and trees whose complete harvest is unsafe. The shared handheld HUD shows the selected mode and resource level in English and Russian.

## Manufacturing and power

| Registration | Recipe |
| --- | --- |
| `luantorio:saw_chain` | Electric Constructor uses 2 ordinary Iron Ingots and 320 FE to make one Saw Chain. |
| `luantorio:chainsaw_t1` | Iron Plate / Saw Chain / Iron Plate. Iron Gear / Bronze Bushing / Induction Coil. Empty / Insulating Substrate / Empty. |
| `luantorio:chainsaw_t2` | Chainsaw T1 / Steel Shaft / Reinforced Plate. |
| `luantorio:chainsaw_t3` | Empty / Gearbox / Empty. Bearing / Chainsaw T2 / Servo Motor. |

Crafting and upgrades preserve resource and mode semantics. T1 starts with zero fuel. Upgrading to T2 clears the coal reserve and starts with zero FE. Upgrading T2 to T3 preserves exact FE. T2 and T3 hold 8,000 and 16,000 FE respectively and use the existing 400 FE/s LV Charging Station. The station retains its manual-only slot and 2,000 FE buffer. Each electric wood cut costs 20 FE and each planned foliage cut costs 2 FE. T1 starts the first cut free and spends 10 units per additional log and 1 per foliage block. A plain Coal Lump supplies 400 units.

## Implementation files

- [`api_trees.lua`](../../api_trees.lua) implements species registration, read-only bounded detection, provenance and plan validation. Wood traversal never joins separate structures through foliage. An independent reverse wave protects foliage shared with compatible nearby wood. Unloaded required boundaries and exceeding search limits refuse mass harvesting.
- [`chainsaws.lua`](../../chainsaws.lua) registers tools, upgrades and battery adapters. It preflights the entire plan, scales the first cut with the tree size, and revalidates the plan before completing the harvest. Each node uses normal digging and its own resource reservation. The Whole Tree drop path verifies removal before delivery, adds the original foliage identity if required, and aggregates the exact overflow. Foliage and remaining wood are harvested in the same operation as the first cut. [`chainsaw_ui.lua`](../../chainsaw_ui.lua) handles the mode selector and HUD text.
- [`drills.lua`](../../drills.lua) shares the existing reach check, wield-slot verification, refund helper and node dispatch with the saw. [`drills_ui.lua`](../../drills_ui.lua) uses the existing handheld HUD refresh for both tools. [`components.lua`](../../components.lua), [`init.lua`](../../init.lua) and the English and Russian catalogs register the component and load the feature.
- Four original transparent 32×32 pixel sprites, two mode images and one short positional cutting sample were added. The motor loops during the held cut and stops on release or completion. The HUD shows progress during the cut. [Media generator](../../tools/generate_chainsaw_media.py)

## Verification on Luanti 5.18.1

- **Species and ownership.** Actual Minetest Game decoration schematics and sapling-growth functions produced 15 trees across Apple, Jungle, Pine, Acacia and Aspen. The detector accepted all 15 and found all generated wood and foliage in those isolated tests. It found diagonal branches and the normal buttressed Jungle form. A deterministic fixture also covered the two-log Acacia stem possible when the schematic omits all three optional stem layers. An emergent Jungle exceeded the approved limits. A one-family addon registered through groups, an explicit 2×2 addon worked through `register_species`, and an ambiguous addon namespace was refused. Synthetic ownership tests retained foreign wood and foliage, marked logs and foliage, and rejected rooted touching stems. The separate v7 sampling exercise is summarized below.
- **Costs and drops.** A 10-log, 50-leaf T1 cut left 260 units after consuming one Coal Lump, and the equivalent electric cut consumed exactly 300 FE. One FE short, positive insufficient fuel, custom coal, empty electric charge, and marked and protected nodes were checked. A deterministic addon foliage case yielded 50 of its matching leaves and all 50 ordinary saplings. The full-inventory test dropped the exact undelivered 128 logs and 1,024 foliage. Ordinary axe repair still worked, saw repair was rejected, and initialized saws remained metadata-bearing stacks.
- **Execution safety.** The fixtures covered initial reach and elapsed timing, protected primary and additional members, unavailable map data, a refused custom callback, recursive entry, callback removal of a planned leaf, exception handling, a moved tool with a changed wield item, changed protection, a switched slot and a disconnected player. Verified preceding work and its debits remained valid. Callback rollback only refunds a reservation whose exact uniquely matching stack can still be located. Engine and addon side effects cannot be made crash-atomic.
- **Real client and charging.** The client used the native mode button and executed all three shaped crafting transactions. A T3 retained its Single Block mode and exact 5,430 FE across a server restart. The client harvested an Apple tree and verified that its neighboring Pine and marked wooden construction remained. The depleted saw left the primary intact. The UI showed a charged saw in the existing station. The server fixture independently checked both electric tiers against the real station timer and capacity limits. Both gettext catalogs passed `msgfmt`.
- **Cutting audio.** With sound enabled in the client, the server started one motor loop per held cut and stopped it on release and on harvest completion. The server fixture verified that a whole-tree cut forwarded no individual block break sounds and that an ordinary axe still played the node's break sound.
- **Industrial regressions.** The existing Tier 2 transformer, Coal Power Plant automation, Assembler, both conveyor tiers, Sieve, Sawmill, Alloy Furnace and integrated Coke-to-Steel suites passed. The consolidated suite also verified Warfare Constructor registrations and crafting. The original drill capture passed its unchanged empty-body charging, replacement, manual station and restart run. Its optional combined Coal Power Plant-to-Charger setup failed the same assertion on the pre-change baseline and current code. In a disposable copy with that setup omitted, all ordinary drill craft, area, direct, charging and restart cases passed. The Coal Power Plant-to-Transformer integration passed in its own existing automation fixture.

| Fixed-seed v7 samples | Accepted | Result of other sampled candidates |
| --- | ---: | --- |
| Apple | 5 / 7 | 2 ambiguous |
| Jungle | 0 / 12 | 2 ambiguous, 10 over limits |
| Pine | 9 / 12 | 2 ambiguous, 1 unsuitable root |
| Aspen | 4 / 4 | All accepted |
| Acacia | 0 / 1 | The rooted wood candidate lacked a plausible root structure. Ordinary forms passed the schematic and sapling tests. |

Historical unmarked log structures can resemble a natural tree. The detector refuses uncertain trunk ownership, and shared foliage can remain even on a successfully harvested tree. Existing Minetest Game leaf decay still owns the behavior of any foliage left behind. Large native emergent Jungle structures remain outside the approved footprint. Mods with nonstandard tree forms or callbacks need an explicit species definition and a compatible digging path. The source research and measured completeness, false positives and server-step results are available separately. [Reference research](research.md) · [Comparative measurements](algorithm_comparison.md).

## Native screenshots

- [Inventory with all tiers and Saw Chain](../../screenshots/chainsaws/chainsaw-inventory.png) · [Coal HUD](../../screenshots/chainsaws/chainsaw-fuel-hud.png) · [T2 HUD](../../screenshots/chainsaws/chainsaw-t2-hud.png) · [T3 HUD](../../screenshots/chainsaws/chainsaw-t3-hud.png)
- [Whole Tree controls](../../screenshots/chainsaws/chainsaw-mode-selection.png) · [Single Block controls](../../screenshots/chainsaws/chainsaw-single-block-mode.png) · [Russian controls](../../screenshots/chainsaws/chainsaw-mode-selection-ru.png) · [Russian HUD](../../screenshots/chainsaws/chainsaw-t3-hud-ru.png)
- [LV Charging Station](../../screenshots/chainsaws/chainsaw-charging-station.png) · [Before harvest](../../screenshots/chainsaws/chainsaw-before-tree-harvest.png) · [After harvest, neighboring tree and construction preserved](../../screenshots/chainsaws/chainsaw-after-tree-harvest.png)
- [Collected logs and leaves](../../screenshots/chainsaws/chainsaw-collected-logs-and-leaves.png) · [Insufficient energy](../../screenshots/chainsaws/chainsaw-insufficient-energy.png)

## Running the fixtures

From the mod directory, use Luanti 5.18.1 with Minetest Game installed. The capture script also uses Xvfb, Pillow and Python Xlib. It needs a fresh output directory.

```bash
bash tests/tier2p9_5/run.sh all
bash tests/tier2p9_5/run.sh mapgen
bash tests/tier2p9_5/run.sh perf
python tests/tier2p9_5/capture.py /tmp/chainsaw-native-en
LUANTI_CAPTURE_LANG=ru python tests/tier2p9_5/capture.py /tmp/chainsaw-native-ru
```
