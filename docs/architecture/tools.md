# Handheld tools and charging

[Architecture index](README.md)

For T2 refueling, container returns and saved-state migration, see [Portable fuel and saved tools](fluids.md#portable-fuel-and-saved-tools).

## 21. Handheld mining drills and LV charging

Drill T1 uses the installed Minetest Game Diamond Pickaxe's `cracky` and Diamond Shovel's `crumbly` group capabilities and maximum digging levels. T2 divides the configured times by 1.5 and T3 divides them by 2. Minetest Game applies its usual material-level adjustment. All tiers have a four-node reach and zero engine digging and object-punch wear. The wear bar displays head condition. The tool body remains in the player's inventory at zero head durability, and generic tool repair excludes drills.

| Tool | Modes | Energy or fuel capacity | Cost per node |
| --- | --- | ---: | --- |
| `luantorio:drill_t1` | 1×1, 1×3 | — | Primary is free. Each extra node uses one coal unit. |
| `luantorio:drill_t2` | T1 modes, 2×3, 3×2 and 2×3 tunnels | 10 L Ethanol | 10 units (0.025 L) |
| `luantorio:drill_t3` (legacy) | All ordinary modes and 3×3 tunnels | 16000 FE | 20 FE |

One ordinary Coal Lump supplies 40 extra nodes. A T1 operation loads Coal from the player's main inventory only when an eligible extra node requires it. Each successful node also uses one head unit for ordinary ground and stone, two for the explicit vanilla and Luantorio ore-bearing stones, or three for hard natural material such as Obsidian. Eligible materials are explicitly listed in `drills.lua`. A crafted stonebrick, industrial machine, or unknown material can be dug as a primary if the native group capabilities and its callbacks permit it. Those nodes never expand the excavation.

### State, crafting and excavation

The Electric Crusher converts one Diamond into one `luantorio:diamond_dust` for 240 FE. The MV Assembler uses one Steel Drill Head in Input A and three Diamond Dust in Input B to make one Diamond-Coated Drill Head for 960 FE.

Each body stores a schema version, identity, selected mode, head material and remaining head units in its ItemStack metadata. T1 stores coal reserve, T2 stores integer Ethanol and its automatic refuel setting, and existing T3 stores FE. ModStorage tracks only the body identity allocator. Craft prediction validates source state before Luanti consumes ingredients. The craft callback uses the original ingredient snapshots. A new T1 starts in 1×3 mode with a 600-unit iron head and no reserve. T1 → T2 carries forward identity, head and mode and starts with an empty Ethanol tank. Ordinary movement and storage preserve the stack. Virtual item automation accepts only ordinary stacks.

Maintenance initializes a metadata-free and unworn T2 or legacy T3 as an empty body with zero head durability, no fuel or charge and 1×3 mode. The legacy charger can also initialize a plain T3 before transferring FE. An empty body needs an ordinary replacement head before mining. Existing metadata or wear must pass normal state validation.

`luantorio.drills.read(stack)` returns a validated state and the tier definition. `write(stack, state)` returns a separate stack with validated balances and derived display metadata. `pattern(pos, normal, direction, mode, tier)` returns primary-first candidate positions. The tier argument is required for tunnel modes. `replace_head(inv, list, index, expected, head_id)` requires the exact stack and an ordinary replacement in the player's main inventory. The caller authorizes the player and inventory location. [Drill state and inventory transactions](../../api_drills.lua)

A wrapped node punch captures the position, node name and param2, exact under/above face, wield slot and stack, and server time. For a drill completion, the wrapper checks that record and the current player, privilege, stack, range, loaded node, material capabilities, protection, and node-specific permission. It checks Luanti's effective dig time with a small allowance for event arrival jitter. Each additional node is checked independently and must take no longer to dig than the primary. Ordinary modes fall back to the primary when the face is unavailable. Even when the operation is shortened, the configured mode stays selected.

The pattern includes the target at offset (0, 0). On a wall V is world up and U points right as the player faces the wall. On a floor or ceiling V follows the dominant horizontal yaw axis, with Z chosen on an exact diagonal, and U points right. The 2×3 mode uses U offsets 0 and +1. The 3×2 mode uses V offsets −1 and 0. Other dimensions are centered. After the primary, the operation visits increasing V and then U in the selected plane. The maximum is nine candidates. Each actual excavation delegates to the original digging callback. The normal Luanti path handles drops, ore yields, overflow, callbacks, falling updates, and destruction particles. Geological area mining requires the standard digging handler and excludes nodes with custom metadata preservation.

The operation reserves the head and power cost before invoking the callback. A player-scoped guard prevents recursive mining. A failed operation restores a matching reserved stack in the player's inventories and returns coal if the debit can be reversed. If a custom callback changes the held tool, the loop stops and preserves the new stack. Mods that remove or rewrite the reserved ItemStack outside the player's inventories can prevent a safe rollback. Per-slot writes are checked synchronously and do not provide crash-atomic saving across players, maps, and mod storage.

### Tunnel mining

Keep the selected tunnel mode when the current face, material or resources block a cut. The player moves and aims to select the next slope section.

| Stored mode | Vertical offsets from the primary | Intended advance into the next wall |
| --- | --- | --- |
| `tunnel_horizontal` | −1, 0, +1 | One forward |
| `tunnel_up` | 0, +1, +2 | One forward and one up |
| `tunnel_down` | −2, −1, 0 | One forward and one down |

Tunnel modes are available to T2 and legacy T3. T2 extends right from horizontal offsets 0 and +1. T3 uses −1, 0 and +1. These offsets are measured in `U = world_up × forward`, with forward pointing into the wall. Each candidate is `primary + U × horizontal_offset + world_up × vertical_offset`. The current wall supplies one cross-section. The primary goes first and the other cells follow increasing vertical and then horizontal offset. The stored mode uses the existing ItemStack schema. Camera pitch aims at the next wall and never changes the pattern.

The tunnel punch requires a cardinal side face and a matching engine ray from the player's eye. The ray is four nodes long. Its bounded mapblock range must already be readable. Floor, ceiling, an ambiguous edge and a stale target reject tunnel digging. Both the primary and additional blocks must be plain geological whitelist entries with a stock digging handler. Custom permission callbacks, node metadata, liquids, protection, unavailable cells, range and hardness can block a section. Air needs neither resources nor a native dig. The preflight checks the complete section and its total durability and power. A full stone section costs six head units and 60 Ethanol units for T2, or nine head units and 180 FE for T3. The same per-block head costs apply to ore and hard material. T2 uses the existing automatic-refuel plan and requires room to return the empty 5 L canister.

Completion rechecks the face, exact tool, position, timing, resources and the saved cells. Each cut uses the existing native callback, resource debit and failure rollback. A change to a pending cell, the player or the held tool stops further cuts. Cuts already completed remain committed. The initial geometric and resource checks do not debit the player. The tunnel form has its own graphical mode selector. The existing held-tool HUD update shows the dimensions, eligible block count and total cost, with a compact colour grid beside the crosshair. The outlined tile is the primary. Green tiles are eligible, red tiles are blocked, amber tiles need resources, and dark tiles are air. The grid disappears when the target or tool is unavailable.

Each slope leaves a one-node floor step and three cells of clearance within the new section. Adjacent steps overlap by two vertical cells. Ascending requires jumping over the preserved floor step. Keep the two-cell overlap clear for a player using the normal collision box. Wider or taller vehicles and nonstandard player collision boxes may need additional transition clearance. [Tunnel mining verification](../../tests/tier2p10/tunnel_mining/README.md)

### Charging and maintenance

`luantorio.chargeable.register_item({name, capacity, max_input, read, write})` associates an item with validated state adapters. `inspect(stack)` returns current FE, capacity, free FE, and the per-second limit. `insert(stack, offered)` returns the accepted integer FE and a separate validated ItemStack. The caller commits both balances. Existing T3 drills accept power through the legacy LV Charging Station, including with exhausted heads. T2 drills refuel with Ethanol Canisters.

`luantorio:charging_station` is a single-block LV consumer with a 2000 FE buffer, 400 FE/s input, and one manual-only slot. The LV grid can deliver 200 FE per half-second cycle. Each live one-second timer callback transfers up to 400 FE, constrained by the stored buffer, the tool's charging limit, and its free battery space. Legacy T3 tools accept 400 FE/s and take 40 seconds to charge from empty with sufficient supply. The timer never multiplies delivery by elapsed offline time. Empty, disabled, unsupported, and full slots spend no FE. Stored FE and the inserted tool prevent dismantling until manually removed or the buffer is explicitly discharged. The station exposes no item-automation adapter.

Air right-click and sneak-right-click on a node open drill maintenance. Ordinary machine right-click still uses the node interaction. The formspec shows five ordinary grid-pattern modes, a separate tunnel selector for T2 and legacy T3, and four item-icon head choices in Iron, Steel, Carbide and Diamond-Coated order. Selecting a head icon changes the form's selection. Replace Head consumes one ordinary replacement head for that material's full durability and discards the old head. It preserves power and mode. Mode and replacement actions use a viewer token and the expected ItemStack at its original wield location. One shared 0.25-second HUD check updates selection and resource feedback while a drill is held.

The same player update drives the drill view. Luanti's built-in first-person wield swing is client-controlled, so the mod hides that layer while a drill is held and draws a steady two-handed HUD view with a six-frame auger rotation. The bit turns while the dig control is held and the drill has power and a usable head. Mining still uses native dig interactions and server-side authorization. The regular wield layer returns on switching items. A player can use `/drillview` to select the regular tool-only render, including when playing in third person. Each tier's Blender model supplies its 128×128 inventory icon and both 512×512 views. The HUD view follows the normal HUD visibility keys.

See the [Task 09.1 implementation and verification report](../../tests/tier2p9_1/README.md) for crafting diagrams, measured timing, and client captures.

## 24. Handheld chainsaws and the Universal Tree API

### Manufacturing and tool state

`luantorio:chainsaw_t1`, `luantorio:chainsaw_t2` and `luantorio:chainsaw_t3` are nonstackable tools with four-node reach. Their `choppy` groupcap times come from the installed Minetest Game Diamond Axe and are divided by 1, 1.5 and 2, respectively. They have zero digging and punch wear and are excluded from generic tool repair. `luantorio:saw_chain` is a manufacturing component. The Electric Constructor makes one Saw Chain from two ordinary Iron Ingots (`default:steel_ingot`) for 320 FE.

| Tool | Craft grid from top to bottom |
| --- | --- |
| T1 | Iron Plate / Saw Chain / Iron Plate. Iron Gear / Bronze Bushing / Induction Coil. Empty / Insulating Substrate / Empty. |
| T2 | Chainsaw T1 / Steel Shaft / Reinforced Plate. |

Each ItemStack stores its schema version, identity, mode and resource balance. T2 stores integer Ethanol and its automatic refuel setting. A new tool starts in `whole_tree` mode with empty fuel. The other stable mode is `single`. A plain administrative stack initializes to zero resources at first interaction. A plain legacy T3 can also initialize when it receives electric charge. Craft prediction validates the source, and the craft callback uses the original ingredient snapshot. Upgrading T1 to T2 preserves the mode and identity and starts with an empty Ethanol tank.

Air right-click or sneak-right-click opens the graphical mode selector. Other right-clicks delegate to normal node interaction. Mode submissions require the exact recorded stack, wield list, slot and interact privilege. The handheld HUD shows the mode and resource balance only while the saw is held. The inventory, control forms and feedback are available in English and Russian. A positional cutting sound plays once after a successful primary cut.

### Cutting and power

| Tool | Primary or Single Block cut | Additional wood | Whole Tree foliage | Capacity |
| --- | ---: | ---: | ---: | ---: |
| T1 | Free | 10 fuel units | 1 fuel unit | 400 units per ordinary Coal Lump |
| T2 | 10 Ethanol units | 10 Ethanol units | 1 Ethanol unit | 4,000 units (10 L) |
| T3 (legacy) | 20 FE | 20 FE | 2 FE | 16,000 FE |

T1 accepts ordinary Coal Lumps from `main`. Preflight counts plain lumps and stored reserve. Per-node transactions consume a lump only when the reserve cannot cover the next successful cut. With no reserve or eligible coal, an otherwise authorized primary cut is free. A positive balance below the whole plan's cost blocks it. T2 uses Ethanol Canisters. Legacy T3 accepts up to 400 FE per second through the existing `luantorio.chargeable` adapter. The LV Charging Station retains its 2,000 FE buffer, 400 FE/s intake and manual-only slot. Charging takes place in its existing live timer.

Single Block uses Diamond Axe-compatible cutting times and ordinary drops. Whole Tree starts with an authorized lower-trunk cut and adds `(0.20 × extra logs + 0.025 × foliage nodes) ÷ tier speed` to the first block's base time. The tool handles held dig input through its use callback. The HUD shows cutting progress. A positional motor loop plays during the cut, and a scoped sound filter suppresses the engine's break sound for the chainsaw's own digs. A loose upper branch, marked log or ambiguous structure permits an ordinary eligible primary cut. A valid plan blocked by protection, unavailable data, limits or a positive but insufficient budget requires the player to choose Single Block for an ordinary cut. A T2 primary requires 10 Ethanol units and a legacy T3 primary requires 20 FE.

### Tree API

Tree detection is read-only and bounded. Whole Tree cutting allows one bounded operation per player.

- `luantorio.trees.register_species(def)` declares a unique `id`, lists of exact registered `logs` and `leaves`, and optional `soil` selectors for exact nodes or `group:name`. `min_stem` accepts 2–8, `leaf_reach` 1–6, `rooting` accepts `column`, `buttressed` or `square`, and `diagonal = false` selects face-connected branches. `custom_log_dig = true` explicitly permits a wood callback that provides trustworthy ordinary results and notifications. Whole Tree foliage uses standard digging. Definitions register while mods load.
- `luantorio.trees.detect_tree(pos)` reads loaded map data and returns a status, ordered `logs` and `leaves`, counts and diagnostic metrics. A valid plan includes `root`, `species` and `ambiguous`. Each member records `pos`, `name` and `param2`. The first wood entry is the clicked primary. Detection has no resource or inventory side effects.
- `luantorio.trees.validate_plan(plan, player[, can_harvest])` rechecks node identity, provenance, metadata, protection and `can_dig` for each included member. Its optional `can_harvest(record, is_foliage)` predicate applies consumer-specific rules. `check_member(record, player)` revalidates one member for live execution. A successful validation is specific to the current world state.

Minetest Game's Apple, Jungle, Pine, Acacia and Aspen families have exact built-in registrations. A conventional addon namespace with one unclaimed `tree` group node and one `leaves` group node is paired automatically. Addons with several families, unusual soils, special root shapes or different callbacks need an explicit declaration. `luantorio:player_placed_tree_node` metadata records ordinary player placement of logs and foliage, including registered nonstandard species. The marker stores the node name. Normal replacement clears node metadata. World editors that use metadata-preserving replacements are responsible for clearing stale same-name placement records. The detector also reads Minetest Game's own placed-foliage `param2` convention. Historical unmarked log structures can still resemble trees.

### Ownership and harvest safety

A wood-only bounded traversal finds the stem and branches. A stable soil-supported column and compatible crown are required. Independent supported columns cause an ambiguous refusal. The Jungle rule admits short buttress columns around a dominant stem. Acacia allows a two-log stem because the installed schematic can omit three stem layers. Explicit square-root species can accept a complete 2×2 stem. The foliage graph visits only the selected family's foliage. A reverse pass starts from outside compatible wood and identifies shared foliage. Leaves reachable from both sides within the species reach are preserved. Distinct compatible branches are included through diagonal connectivity. Fruit nodes and attachments stay subject to their ordinary game behavior.

An accepted plan has at most 128 wooden nodes and 1,024 foliage nodes inside a Chebyshev radius of eight and a height of 32 nodes. Native buttresses may extend one node below the main root. The detector stops at 24,000 distinct node reads or 4,096 entries in any wave queue. A second foliage wave is the bounded neighbor inspection halo. The detector uses `get_node_or_nil`. Missing required boundary data stops detection without forcing mapblock loading.

The first press captures the resolved plan and checks available resources. The server checks continued dig input, aim, reach, wield slot and target while the cut advances. Release, loss of aim or a tool change cancels the cut and stops the motor. Once the timer elapses, the server stops the motor and revalidates the plan, permissions, protection and current resources. The first block, foliage, remaining wood and verified drops are processed in the same server operation, within the plan's limits. If a node callback invalidates the plan mid-harvest, earlier successful cuts and debits are retained.

Each node is revalidated and its charge reserved through the verified slot transaction before normal digging. A definitive failure refunds a reserved tool still identifiable in the player's inventory. A callback that removes or rewrites the reserved stack may make a safe refund impossible. ItemStack and map writes are separate engine operations. Stable identity and callback validation apply in live play and cannot make crash recovery atomic.

The regular engine drop calculation runs once. During exact authorized Whole Tree digs on standard nodes, a scoped `handle_node_drops` hook holds those results until removal succeeds. Foliage adds one matching item only if the ordinary list lacks it, preserving saplings and other outcomes. Exact items go into `main`. Any excess is grouped by complete ItemStack identity and dropped near the original player position. Ordinary single cuts retain the existing drop handler. Explicit custom wood callbacks retain their own ordinary delivery path. Protected and ambiguous foliage continue to follow the game's independent leaf-decay rules.

Luantorio does not depend on other forestry mods. See the [reference research](../../tests/tier2p9_5/research.md), [comparative measurements](../../tests/tier2p9_5/algorithm_comparison.md) and [implementation and verification report](../../tests/tier2p9_5/README.md).
