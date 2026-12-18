# Item storage

[Architecture index](README.md)

## 3. Storage System & Universal API (`api_storage.lua`)

Caches and strongboxes are passive. Their inventories change through player interaction or calls to `luantorio.storage`.

### Universal Storage API Methods

* `luantorio.storage.insert(pos, item_name, count, source_pos)` returns the leftover count. It routes items to caches, strongboxes, belts, lifts, the generator's fuel slot, electric machine inputs, or custom handlers in `luantorio.logistics.inserters`. Splitters, mergers, and the Basic Turret use those handlers. Pass the optional `source_pos` during automation so the receiving block can validate its input face.
* `luantorio.storage.extract(pos, item_name, count)` returns the count extracted from a cache or strongbox.
* `luantorio.storage.extract_any(pos, max_count, target_pos)` returns the item name and extracted count, or `nil, 0` on failure. Belt tails and lift entrances use it to pull from caches, strongboxes, and electric machine outputs. Pass the optional `target_pos` for the output face check.
* Cache deposits and automated pulls from Strongboxes and machine outputs accept stacks with zero wear and empty metadata. Preserve those checks when carrying stacks through the name-and-count APIs.

### Multiblock Cache Network (`luantorio:cache`)

* A cache holds 5,000 items of one type. Orthogonally adjacent caches can form a network of up to 100 blocks with a capacity of 500,000 items.
* When more than 100 caches are physically connected, each cache operates on its local contents until the component is split into groups of 100 or fewer. The size check includes existing unloaded mapblocks.
* Adjacent caches with matching orientation and compatible contents share a continuous front panel. Hidden variants encode a four-edge connection mask, preserve facedir and metadata, and drop the standard Cache. The separate `luantorio:cache_icon` entity shows the locally stored item on the front and is recreated on mapblock activation.
* `get_cache_network(start_pos, forced_item)` uses breadth-first search to find the connected caches that are empty or hold the matching item. It returns the member positions, item name, total count, and total capacity. Member positions are sorted by hash.
* `set_cache_network(network, item_name, new_total)` fills each member up to its capacity in order and updates the network infotext with the item and total.

### Node Interaction & Mining Protection (`cache.lua` & `strongbox.lua`)

* Digging a cache or strongbox requires permission, empty local storage, and a tool with the `cracky` capability. A cache can be dug if its local count is zero while other members still hold items.
* Left-click a cache with an empty hand or a tool without `cracky` to withdraw up to one stack, prioritizing the selected hotbar slot. Hold Sneak to withdraw as much as the inventory can hold. A tool with `cracky` uses the click for digging.
* Right-click a cache to deposit the wielded stack. Right-click the same cache twice within one second to deposit matching items from the entire player inventory.
* A strongbox has an 8×4 `main` inventory and supports shift-clicking via `listring`.
* Both storage nodes call `luantorio.conveyor.update_adjacent(pos)` after placement and removal.

---

## Freight minecart inventories

The railway vehicle owns each minecart's ordered ItemStack slots. The detached UI is temporary and uses the native player inventory interactions. Both tiers preserve item counts, wear, metadata and empty positions. The railway name/count adapter accepts and extracts plain stacks only. Cache, Strongbox and conveyor transfers continue to use their existing storage contracts. [Railway cargo API and recovery](railway.md#minecarts)

## Station coal

Each railway station tier registers a rear `machine_input` and a custom Storage inserter. Automation passes the adjacent rear source position and a plain `default:coal_lump` count. The station revalidates the placement, source, owner and protection, accepts up to the free part of its 99-lump buffer and returns the exact remainder. Conveyor admission and delivery keep their existing timing. The station never exports coal into logistics. Its formspec deposits ordinary coal from the player's main inventory and recovers as much as fits. The railway checkpoint owns the balance and can transfer it to a docked locomotive in one logical write. Player inventory and conveyor queue persistence remain separate engine save domains. [Station ownership and recovery](railway.md#stations)

## Minecart Loaders and Unloaders

The conveyor scheduler uses the rear machine input or output. The Loader's Storage inserter returns the rejected count. The Unloader's Storage extractor returns the item name and count for one conveyor admission. Both validate the current device ID, owner permissions and conveyor direction at the rear face.

Direct Cache and Strongbox exchanges use `prepare_container_transfer(pos, item, select, authorized)`. When `item` is set, the selector receives the item's available capacity. Without an item, the selector receives a candidate plain stack or Cache balance. The plan reports the actual count and exact before and after values. The caller verifies and applies the plan and can restore it while the external owner still matches the expected state. Connected caches are individually authorized. The same planner can be queried without applying a write. If the bounded component walk still encounters `ignore` after existing-data loading, the planner returns `nil, "unavailable_map"`. Authorization denial returns a separate error. Empty or incompatible storage yields no plan. The railway checks direct storage when wagon transfers would otherwise stop and can reuse a positive result for up to one external exchange interval (0.25 seconds). Independent buffer exchanges continue after the train window closes. The railway checkpoint owns the four-slot buffer, and the engine saves the external container and conveyor independently. [Freight device ownership and reconciliation](railway.md#freight-devices)
