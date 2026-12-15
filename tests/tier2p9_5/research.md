# Tree-cutting reference research

The four reference implementations were inspected as source snapshots. The summarized behavior is from the cited code unless marked as an inference. No reference implementation or asset was copied into Luantorio, and none is required at runtime. The comparisons use independent approximations described in [the algorithm measurements](algorithm_comparison.md).

## TreeCapitator

HybridDog's repository at `a2c274cf96ed665fc44d21778c0e595334882c6d` declares MIT for its code and CC0 for the separately attributed fall sound. `api.lua` wraps registered trunk `after_dig_node` handlers. `trees.lua` declares separate Minetest Game species and optional More Trees and Ethereal families. `init.lua` and `moretrees34.lua` handle species geometry. [Source and license](https://github.com/HybridDog/treecapitator/tree/a2c274cf96ed665fc44d21778c0e595334882c6d).

- The regular path finds the trunk top through same-family upright log columns, supports declared single, 2×2 and cross-shaped stems, and builds a crown volume from species-specific vertical and horizontal ranges. It finds neighboring top logs using nearby leaf or fruit evidence and minimum stem height, then excludes overlapping crown boxes. Acacia has a separate branching algorithm. Palm and optional More Trees paths use their own shapes and bounds.
- It uses `param2` as trunk orientation evidence. There is no general placement provenance marker. Regular wood in the inventory path goes through `node_dig`. Direct drop and some foliage paths remove nodes themselves. `capitation_allowed` is a customization hook whose default policy can allow every tool. There is no general per-member area-protection pass for the raw removal paths.
- Crown work is bounded by the configured volumes and repeated node access uses a cache. The normal stem search continues upward while compatible wood exists. The optional connected More Trees traversal accepts a count limit. `drop_leaf` defaults off and preserves other evaluated foliage drops such as saplings. Sound and delayed start are configurable.
- A declared stem and neighboring-tree evidence made sense for Luantorio. Exclusion boxes can leave branches and foliage that could safely be harvested. Foliage boxes alone also cannot establish the historical origin of a log.

## Lumberjack

Joachim Stolberg's repository at `57a0e615d504ae0179ba1e0fc0c06f2e8fb3b46c` declares LGPL 2.1 or later. Its trunk API, protection, traversal and drop handling are in `init.lua`. Built-in registrations cover the five Minetest Game species and named optional Ethereal and More Trees species. [Source and license](https://github.com/joe7575/lumberjack/tree/57a0e615d504ae0179ba1e0fc0c06f2e8fb3b46c).

- `register_tree` binds the trunk and sapling, horizontal removal radius and minimum height. It installs `on_construct` on trunks, reserving `param1 = 7` as a placement marker. A vertical test above the clicked trunk decides whether to fell. A series of three-layer `find_nodes_in_area` windows then removes logs of that exact name until a window is empty. It does not collect foliage.
- A primary `can_dig` hook checks protection and can constrain unqualified players to top-down cuts. The subsequent slab removal scans by name, performs raw removals and offers aggregated trunk items to inventory or drops them, depending on settings. The scan does not separate adjacent independent stems of the same name within the chosen radius. It has no total node cap. This follows from the iteration and removal conditions in the code.
- Marking a trunk during ordinary player placement is useful. Luantorio places the marker in namespaced metadata so lighting and orientation fields stay available to the engine and other mods.

## Technic Chainsaw

The `mt-mods/technic` repository at `403d7b9b6bbf227cf3f0d73ed1a218fd4f7ef559` gives its code LGPL 2 or later by default. The relevant paths are `technic/tools/chainsaw.lua`, `technic/register.lua`, `technic/helpers.lua` and `technic/machines/compat/tools.lua`. [Chainsaw source](https://github.com/mt-mods/technic/blob/403d7b9b6bbf227cf3f0d73ed1a218fd4f7ef559/technic/tools/chainsaw.lua), [License](https://github.com/mt-mods/technic/tree/403d7b9b6bbf227cf3f0d73ed1a218fd4f7ef559#license).

- The tool uses Technic's stored charge and checks for at least 12 units before starting. Its default capacity is 30,000. It checks protection on the primary target. A recursive 26-neighbor walk then removes eligible nodes, charges 12 per node, and stops when the charge runs out. The search stays at or above the primary Y and within 12 horizontal nodes along both axes. It has no separate node-count or height bound.
- Candidate nodes come from tree, leaf, leaf-decay and vine groups and a list of compatible special nodes. Wood, leaves, and some attachments participate in the same graph. Adjacent crowns can therefore bridge distinct trunks, including other species. The code has no ownership or provenance pass or per-node protection check on the recursive path.
- It calls `get_node_drops`, removes nodes directly and checks falling. Drops are grouped by name and split into item stack sizes for world delivery. Per-node energy and consolidated output are useful design ideas. Luantorio's delivery preserves complete ItemStack identity and its preflight requires funding the accepted plan.

## Simple Woodcutter

The original NotABug repository returned HTTP 404. ContentDB still publishes version 1.2.8 at commit `b30e830038d691ce470d22b1f0ece560e999dde1`. Its release archive matched ContentDB's SHA-256. The GitHub mirror at `7b60b60e4850ef1429bbf8dd8946bfbb78443dbd` has a byte-identical `init.lua`. Both declare MIT. [ContentDB release](https://content.luanti.org/packages/luarocks/simple_woodcutter/releases/20594/), [Pinned source and license](https://github.com/minetestia/simple-woodcutter/tree/7b60b60e4850ef1429bbf8dd8946bfbb78443dbd).

- A global `on_dignode` handler checks the `tree` and `axe` groups. It schedules a search for the original node name near the previously cut point, with radius 1 by default, optionally rejects downward candidates, and calls normal `node_dig` for the next log. It uses no foliage, provenance or independent tree model.
- Default delay is 0.01 seconds with the `lumberjack` privilege and one second without it. It checks modifiers, estimated breakage, health and distance from the player, with a default distance of 40 blocks. It has no aggregate budget or explicit per-job count cap. It relies on `node_dig` for protection, permission and drops. Touching same-name wood can be followed across tree boundaries when it is reached by the next-node search.
- Delayed execution shows how a short step can keep input responsive. Luantorio schedules a validated plan, checks player and stack identity before each node, and shares a fixed processing budget across active players.

## Installed engine and game sources

Luanti 5.18.1 `builtin/game/item.lua` computes the drop list once, applies the wield callback, passes the list to `handle_node_drops`, removes the node, and invokes after-dig callbacks. The server calls craft prediction before accepting the craft and passes the original grid to the actual craft callback. Minetest Game's `default/{tools,nodes,trees,functions}.lua` defines the Diamond Axe, five trunk/foliage families, sapling placement and leaf decay. Standard foliage placement writes `param2 = 1`, which the existing decay system uses as a placed-leaf signal. The read-only tree detector recognizes that established signal for those five foliage IDs. [Luanti 5.18.1 Lua API](https://github.com/luanti-org/luanti/blob/5.18.1/doc/lua_api.md), [Luanti 5.18.1 standard digging](https://github.com/luanti-org/luanti/blob/5.18.1/builtin/game/item.lua).
