# Luantorio — Task 10.1h.2
## Minecarts T1 & T2

**Status:** Approved for production implementation.

### 1. Objective

Introduce two tiers of general-purpose open freight minecarts using the implemented Universal Railway API.

Both minecarts must provide normal slot-based inventories, collect dropped items through their open tops and display a simple visual representation of their cargo.

The user explicitly rejected separate specialized Cargo Minecart and Ore Minecart storage policies.

Both production minecarts must accept ordinary inventory items without artificial item-type restrictions or aggregate item-count limits.

Cargo visualization must remain technically simple.

### 2. Repository inspection

Follow the current `AGENTS.md` and its agent orchestration requirements.

Read:

- `Luantorio Technical Architecture.md`
- `docs/architecture/README.md`
- `docs/architecture/railway.md`
- `docs/architecture/storage.md`
- `docs/architecture/materials.md`
- `docs/architecture/core.md`
- `docs/architecture/modeling.md`
- `Task 10.1g.md`
- `Task 10.1h.1.md`
- `Task 10.1h.1a.md`
- `api_railway.lua`
- `railway_geometry.lua`
- `railway_routes.lua`
- `railway_passengers.lua`
- `railway_fuel.lua`
- `locomotive.lua`
- `coal_rolling_stock.lua`
- `biofuel_rolling_stock.lua`
- `api_storage.lua`
- `api_conveyor.lua`
- `strongbox.lua`
- `api_maploading.lua`
- `api_fluid_containers.lua`
- `crafts.lua`
- `wrench.lua`
- `init.lua`
- Existing railway and locomotive verification reports.

Inspect the installed Luanti version's Lua API and builtin dropped-item implementation.

The current verified engine baseline is Luanti 5.18.1 with Minetest Game release 38214.

The existing railway cargo implementation stores item names and counts. This task must extend it to support full ItemStacks while preserving compatibility with existing count-based fixture profiles.

### 3. Scope

Implement:

- Minecart T1.
- Minecart T2.
- Slot-based railway inventories.
- Ordinary inventory formspecs.
- Manual loading and unloading.
- Passive collection of dropped items from above.
- Minimal cargo visualization.
- Production meshes and textures.
- Crafting and upgrade recipes.
- Minecart placement and basic coupling.
- Empty minecart retrieval.
- Persistence and resource conservation.
- Runtime verification.

Do not implement:

- Separate Ore Minecart and Cargo Minecart classes.
- Mineral cargo whitelists.
- Aggregate cargo count restrictions.
- Cargo weight or locomotive load penalties.
- Production railway stations.
- Automated station loading and unloading.
- Passenger Minecart.
- New industrial rails.
- Cargo physics.
- Moving hopper collection.
- Changes to approved locomotive fuel consumption.

### 4. Production vehicle registrations

Register:

```text
luantorio:minecart_t1
luantorio:minecart_t2
```

English descriptions:

- Minecart T1
- Minecart T2

Russian descriptions:

- Вагонетка T1
- Вагонетка T2

Both inventory items stack to one.

Both are unpowered wagons without passenger seats.

Newly crafted and placed minecarts start with completely empty inventories.

| Parameter | T1 | T2 |
|---|---:|---:|
| Technology tier | 1 | 2 |
| Inventory slots | 8 | 16 |
| Cargo collection interval | 0.25 s | 0.25 s |
| Maximum decorative cargo objects | 3 | 3 |
| Propulsion | None | None |
| FE consumption | 0 | 0 |

Both minecart types must be compatible with both production locomotives.

Do not introduce a wagon technology compatibility restriction.

### 5. Minecart T1 recipe

Use the ordinary 3×3 crafting grid.

| | | |
|---|---|---|
| Iron Plate | Wood | Iron Plate |
| Iron Plate | Industrial Casing | Iron Plate |
| Bronze Bushing | Iron Rod | Bronze Bushing |

Exact recipe:

```lua
{
    {
        "luantorio:iron_plate",
        "group:wood",
        "luantorio:iron_plate",
    },
    {
        "luantorio:iron_plate",
        "luantorio:industrial_casing",
        "luantorio:iron_plate",
    },
    {
        "luantorio:bronze_bushing",
        "luantorio:iron_rod",
        "luantorio:bronze_bushing",
    },
}
```

Output: one `luantorio:minecart_t1`.

Bronze Bushings establish the Tier 1 Constructor dependency.

The recipe must remain obtainable without Industrial Steel, MV electricity or MV Assembler.

### 6. Minecart T2 upgrade recipe

Upgrade an ordinary empty Minecart T1 inventory item.

| | | |
|---|---|---|
| Reinforced Plate | Empty | Reinforced Plate |
| Bearing | Minecart T1 | Bearing |
| Empty | Steel Shaft | Empty |

Exact recipe:

```lua
{
    {
        "luantorio:reinforced_plate",
        "",
        "luantorio:reinforced_plate",
    },
    {
        "luantorio:bearing",
        "luantorio:minecart_t1",
        "luantorio:bearing",
    },
    {
        "",
        "luantorio:steel_shaft",
        "",
    },
}
```

Output: one `luantorio:minecart_t2`.

The upgrade requires Tier 2 Industrial Steel production and MV assembly.

Do not implement in-place upgrades of deployed wagons.

An existing T1 wagon must be emptied, uncoupled and retrieved before crafting its upgrade.

### 7. Slot-based railway storage

Extend the railway cargo registry with a slot-based storage mode.

Suggested definitions:

```lua
-- Minecart T1
cargo = {
    mode = "inventory",
    slots = 8,
}
```

```lua
-- Minecart T2
cargo = {
    mode = "inventory",
    slots = 16,
}
```

Adapt field names to repository conventions if necessary.

Maintain the existing count-based cargo mode for compatibility with existing fixtures and registered profiles.

Do not represent production minecart contents as aggregate name/count tables.

Production minecarts must preserve:

- Item name.
- Stack count.
- Wear.
- Complete ItemStack metadata.
- Inventory slot position.
- Empty slots.
- Normal item-specific stack limits.

Do not introduce an additional total item-count limit.

Do not introduce a distinct-item limit beyond the normal number of inventory slots.

Use native ItemStack compatibility and stacking behavior.

### 8. Authoritative inventory ownership

The railway vehicle record remains the sole persistent owner of its inventory.

Store a fixed-length, ordered collection of serialized ItemStacks.

Use a lossless serialization format that preserves metadata and wear.

An explicit empty-slot representation must survive JSON serialization.

Do not persist ObjectRefs or detached inventory references.

Do not maintain an independent persistent cargo inventory on the visible vehicle entity.

The inventory belongs to the stable vehicle identity, not to the current consist identity.

Preserve every slot across:

- Movement.
- Coupling.
- Uncoupling.
- Direction reversal.
- Mapblock unload.
- Projection removal.
- Orderly server restart.

Unknown or malformed saved stacks must not be silently deleted.

Use existing quarantine and recovery conventions when a stored inventory cannot be safely interpreted.

Update vehicle removal checks to account for slot-based storage correctly. An inventory containing serialized empty slots is still empty.

### 9. Native inventory interface

Right-clicking a stationary minecart opens an ordinary inventory formspec.

Minecart T1:

```text
8 columns × 1 row
```

Minecart T2:

```text
8 columns × 2 rows
```

Display the player's ordinary inventory beneath the minecart inventory.

Support standard Luanti inventory interactions:

- Drag and drop.
- Partial stack movement.
- Stack splitting.
- Slot rearrangement.
- Shift-click through listring.
- Ordinary ItemStack merging.

Do not replace native inventory behavior with custom Load Stack or Unload Stack buttons.

Use an appropriate detached inventory or equivalent native inventory mechanism.

The detached inventory must act as a synchronized runtime interface to the authoritative railway record, not as a second independent resource owner.

Avoid creating detached inventories for every wagon permanently.

Create or activate them as needed, and clean them up safely when no longer required.

### 10. Inventory authorization and transactions

All manual cargo mutations require:

- A connected authorized player.
- Current vehicle identity.
- Current consist generation.
- Stationary consist.
- Valid interaction distance.
- Applicable protection checks.
- No unresolved inventory or transfer conflict.

Opening a formspec once does not permanently grant access.

Recheck authorization and state for every inventory operation.

Reject stale detached-inventory callbacks.

Handle multiple viewers without allowing competing copies of the inventory to overwrite one another.

If the train departs or its generation changes, invalidate the old inventory session.

Reuse or generalize the existing guarded inventory transaction infrastructure in `locomotive.lua`.

Account for the actual ordering of native detached-inventory callbacks.

Do not assume that an `allow_put`, `allow_take` or `allow_move` callback is itself a committed transfer.

If a checkpoint or inventory write fails, restore the matching previous state where possible.

If the result is uncertain, fence the affected inventory workflow and railway resources.

Never resolve an ambiguous mutation by silently creating or deleting cargo.

### 11. Railway cargo API compatibility

Preserve the existing public name/count methods:

```lua
luantorio.railway.insert_cargo(...)
luantorio.railway.extract_cargo(...)
luantorio.railway.get_cargo(...)
```

Support slot-based inventories through compatible adapters.

Name/count insertion may fill compatible ordinary stacks and empty slots.

Name/count extraction must extract only eligible plain stacks.

Items with wear or metadata must remain at their source when accessed through a name/count-only interface.

Do not strip metadata or wear to satisfy an automated transfer.

Expose appropriate full-ItemStack operations for manual interactions and dropped-item collection.

Suggested capabilities:

```lua
get_inventory_snapshot(vehicle_id, context)

insert_stack(vehicle_id, stack, context)

extract_stack(vehicle_id, slot, count, context)

get_free_inventory_space(vehicle_id, stack, context)
```

These are suggested contracts, not mandatory method names.

Use detached snapshots and clearly documented return values.

Review every existing cargo access path, including persistent validation, empty vehicle retrieval and external transfer reconciliation.

The current transfer-intent implementation assumes name/count cargo. Either adapt it safely for eligible plain stacks in slot inventories or explicitly reject unsupported slot-based transactions until the station task implements the appropriate adapter.

Do not permit an old cargo path to bypass the new storage rules.

### 12. Passive dropped-item collection

Both minecarts act as passive open-top item collectors.

A player may throw ordinary dropped items into the minecart using the standard drop action.

Items may also fall into the minecart from a platform above.

No separate Hopper node is required.

The collection mechanism:

- Detects actual supported builtin dropped-item entities.
- Reads the complete dropped ItemStack.
- Calculates how much fits into the current inventory.
- Transfers the accepted portion.
- Leaves any unaccepted remainder in the world.

Collection interval: approximately 0.25 seconds.

Collection requires no electricity or fuel.

### 13. Collection volume

Define one simple wagon-local rectangular collection volume.

Its dimensions must correspond to the actual open cargo body.

The volume covers:

- The interior of the cargo body.
- A small region immediately above its opening.

Use the actual wagon transform when converting world positions into local coordinates.

Use a small bounded world-space query followed by a simple local-space inclusion test.

The collection volume must not extend underneath the wagon or significantly beyond its sides.

Do not magnetically pull distant objects toward the wagon.

Do not collect through walls, closed barriers or the terrain above the wagon.

Use simple obstruction checks where required by the actual collection geometry.

Do not implement a general-purpose physics or item trajectory simulation.

### 14. Collection conditions

Enable dropped-item collection only when:

- The minecart belongs to a stationary consist or stationary wagon group.
- Its real projection is present in an active mapblock.
- Its authoritative record is valid.
- Its inventory is not held for recovery.
- The item is inside the collection volume.
- At least part of the stack fits.

Respect existing ownership and protection policies.

Anonymous world-item collection does not require fabricating a player ObjectRef.

Use the actual persisted wagon owner and the applicable protection checks.

Respect any supported dropped-item pickup restrictions provided by the installed engine or game.

Do not collect from unsupported custom entities.

Do not force-load mapblocks solely to collect dropped items.

Do not collect items from moving minecarts in this task.

### 15. Dropped-item transfer

For a complete accepted stack:

- Commit the exact ItemStack to the minecart.
- Remove the corresponding world item exactly once.

For a partially accepted stack:

- Commit only the accepted portion.
- Update the existing dropped entity with the exact remaining ItemStack.

For a rejected stack:

- Leave the entity and its ItemStack unchanged.

Preserve all metadata and wear.

Use the actual builtin item mutation interface available in the installed engine version.

Do not reconstruct a customized dropped stack from its name alone.

Do not spawn a new remainder entity unless the existing implementation genuinely requires it and resource conservation is preserved.

### 16. Collection transaction safety

A world item and a railway inventory belong to different persistence domains.

Implement a guarded transfer operation with exact source and destination snapshots.

Before mutation, recheck:

- Live world item identity.
- Exact source ItemStack.
- Current vehicle identity.
- Current inventory contents.
- Available capacity.

Prevent reentrant collection of the same item.

Two nearby minecarts must not credit the same dropped stack.

An ordinary failed transfer must leave resources at their original owner.

If a source update or railway checkpoint has an uncertain result, hold the affected railway operation and preserve reconciliation evidence.

Do not automatically repeat an ambiguous pickup.

Do not claim crash-atomicity across independently persisted map entities and ModStorage.

Test ordinary runtime failures and orderly restart. Report unresolved abrupt-process-termination windows explicitly.

### 17. Bounded collection scheduling

Reuse the existing railway lifecycle and scheduling infrastructure.

Prefer one shared collection service.

Do not install an independent unrestricted globalstep for every minecart.

Only inspect eligible stationary projected minecarts.

Skip full inventories before querying nearby objects.

Use bounded object queries and a shared processing budget.

If many minecarts or dropped entities are present, defer remaining collection work fairly.

Do not perform historical collection catch-up.

Do not scan the entire world or all saved wagon inventories every 0.25 seconds.

### 18. Production models

Both wagons use the appearance of a traditional open mining cart.

Create original models with:

- Four visible railway wheels.
- Compact metal chassis.
- Open trapezoidal cargo body.
- Visible interior floor.
- Visible inner side walls.
- Front and rear coupler points.
- Industrial construction details.

Minecart T1 uses a simpler iron construction.

Minecart T2 uses reinforced steel construction and additional structural ribs.

The two tiers should be visually distinguishable.

Prefer the same external dimensions and axle geometry for both tiers.

An empty wagon must visibly have an empty interior.

Do not use a permanently filled ore texture or an opaque cargo cover.

### 19. Geometry targets

Start from the existing production locomotive geometry and tested railway profiles.

Suggested initial wagon targets:

| Parameter | Target |
|---|---:|
| Body length | 0.90 nodes |
| Body width | approximately 0.72 nodes |
| Body height | approximately 0.50 nodes |
| Axle spacing | 0.80 nodes |
| Preferred coupling pitch | 1.95 nodes |
| Endpoint reserve | approximately 0.55 nodes |

These are initial modeling targets rather than mandatory final geometry.

Derive the exact body offset, wheel bounds, wheel position and coupler pivots from the actual exported model.

Reuse the existing `rail_surface` alignment and integrated wheel support.

Match the production locomotive coupler height and compatible coupling geometry.

Preserve straight and graded 2×3 tunnel compatibility.

Minor visual overlap between neighboring vehicles is permitted.

### 20. Simple cargo visualization — mandatory design policy

The user explicitly requires minimal technical complexity for cargo visualization.

Implement only a lightweight visual representation.

An empty inventory displays no cargo objects.

A nonempty inventory displays up to three representative item types.

Do not simulate the actual inventory contents physically.

Do not create a visual entity for every item or stack.

Do not calculate packing arrangements.

Do not calculate a realistic fill level.

Do not inspect arbitrary item mesh geometry.

Do not implement collision checks between decorative cargo items.

Do not perform dynamic mesh fitting or per-item size analysis.

Do not introduce a separate cargo geometry solver.

Minor clipping, overlap and imperfect decorative placement are acceptable.

Cargo visualization must never prevent an otherwise valid loading operation or train departure.

### 21. Representative item selection

Use a simple inventory pass.

Aggregate counts by registered item name.

Select up to three distinct item names with the highest total counts.

Use inventory slot order or another stable inexpensive tie-breaking rule.

Ignore wear and metadata when choosing the decorative item type.

The actual inventory must retain wear and metadata unchanged.

Selection rules:

```text
No items       -> 0 visual objects
One item type  -> 1 visual object
Two item types -> 2 visual objects
Three or more  -> up to 3 visual objects
```

Do not attempt to represent every metadata variation as a separate decorative object.

### 22. Fixed decorative positions

Define up to three fixed wagon-local cargo positions.

Choose their positions once during model development.

Suggested arrangement:

- One position near the center or front portion of the cargo floor.
- Two additional positions distributed across the remaining interior.

Use a small fixed scale, or a single simple scale configuration per wagon profile.

Use fixed rotations if they improve appearance.

Render item representations through the ordinary Luanti `wielditem` mechanism.

If three visual objects look crowded, use two.

If only one can be placed convincingly, use one.

Do not build an automatic fit-analysis system to determine how many objects fit.

Choose the maximum suitable number once for the production model.

### 23. Decorative entity behavior

Cargo visual objects must be:

- Nonphysical.
- Nonpointable.
- Noncollectible.
- Nonpersistent.
- Free of authoritative ItemStack ownership.

Attach them to the wagon projection using fixed local offsets.

They must inherit the wagon's position, yaw and pitch.

They must not interfere with player collision, railway motion or dropped-item collection.

The collection mechanism must recognize only eligible real dropped-item entities, never cosmetic cargo objects.

Use a dedicated lightweight decorative entity or reuse a suitable existing visual-item implementation if its lifecycle and behavior are compatible.

Do not modify conveyor visual behavior unnecessarily.

### 24. Cargo visual updates

Update decorative cargo only when:

- The wagon projection is created.
- Inventory contents change sufficiently to change the selected visual item names.
- A required visual object has disappeared.

Do not recompute the displayed cargo every movement substep.

Keep a small cached selection of displayed item names.

Reuse existing visual objects where convenient.

Remove unnecessary visual objects when the inventory becomes empty.

Clean up decorative children when the wagon projection disappears.

Reconstruct them when a new projection is created.

An unobserved, unprojected wagon must have zero cargo visual entities.

If an item cannot be displayed normally, omit that decorative representation.

A cosmetic rendering failure must not block railway operation.

### 25. Visual performance limits

The maximum number of cargo visual entities is three per projected wagon.

For an eight-wagon train:

```text
Maximum additional cargo visual entities: 24
```

This is an upper bound, not a required entity count.

Do not add per-cargo-object movement schedulers.

Use native attachment for movement synchronization.

Verify basic visual correctness and cleanup.

Do not spend substantial development time on decorative overlap tests or exact item placement.

Authoritative inventory correctness remains mandatory even when the decorative representation is approximate.

### 26. Placement and coupling

Reuse the existing railway route commissioning and vehicle placement infrastructure.

Support placement of an empty minecart on a valid free section of an owned reserved route.

Provide a convenient way to place a new wagon at a free terminal coupler of a stationary consist.

Calculate the exact new wagon position using the registered coupling pitch.

Do not require the player to manually achieve 0.05-node alignment.

Do not reposition existing vehicles to accommodate the new wagon.

Validate the complete resulting occupation, route extent, terrain clearance and locomotive wagon limit.

Use an atomic logical membership operation or equivalent guarded railway transaction for placement directly into a consist.

A failed coupled placement must not leave a stray wagon or consume an item without creating the intended vehicle.

Reuse the existing logical coupling API for separately placed compatible groups.

Provide basic Factory Wrench coupling and uncoupling interactions where necessary for ordinary survival use.

More extensive rolling-stock controls remain part of the later integration task.

### 27. Retrieval

A minecart may be returned to the player's inventory only when:

- Stationary.
- Isolated from other vehicles.
- Completely empty.
- Authorized for removal.
- Free from unresolved resource conflicts.
- Within valid interaction reach.
- The receiving inventory has sufficient room.

Use the existing railway vehicle removal lifecycle.

Return exactly one corresponding minecart item.

Do not serialize loaded wagon contents into the returned item.

Remove its detached inventory interface and decorative cargo projections safely.

### 28. Locomotive compatibility

Preserve the approved limits:

```text
Coal Locomotive: 4 wagons
Biofuel Locomotive: 8 wagons
```

Each minecart counts as one wagon regardless of its tier or inventory contents.

Do not change:

- Locomotive acceleration.
- Locomotive speed.
- Fuel coefficients.
- Gradient multipliers.
- Fuel tank capacities.

Do not introduce additional consumption based on inventory contents.

### 29. Capacity reference

For items with a stack maximum of 99:

| Consist | Inventory slots | Maximum item count |
|---|---:|---:|
| Coal + 4 Minecart T1 | 32 | 3,168 |
| Coal + 4 Minecart T2 | 64 | 6,336 |
| Biofuel + 8 Minecart T1 | 64 | 6,336 |
| Biofuel + 8 Minecart T2 | 128 | 12,672 |

These are illustrative capacities for a particular native stack size.

Do not hard-code these item totals as storage limits.

Actual capacity depends on the native stack limits, metadata compatibility and occupied slots.

### 30. Inventory verification

Test both wagon tiers with:

- Empty inventory.
- Fully occupied inventory.
- Several item types.
- Items with different stack limits.
- Partial stacks.
- Nonstackable items.
- Worn tools.
- Customized ItemStack metadata.
- Filled portable fuel tools and containers where applicable.
- Slot rearrangement.
- Native shift-click.
- Partial transfers.
- Full player inventory.
- Unauthorized access.
- Stale viewers.
- Simultaneous viewers.
- Departure while a formspec is open.

Verify exact slot contents, counts, wear and metadata.

Test movement, reversal, coupling, splitting and ordinary restart with mixed customized cargo.

Verify legacy name/count fixture compatibility.

### 31. Dropped-item collection verification

Test:

- A single dropped item.
- Multiple dropped stacks.
- A complete accepted stack.
- Partial acceptance.
- A full inventory.
- Different stack limits.
- Worn tools.
- Metadata-bearing items.
- Items falling from above.
- Items dropped directly into the opening.
- Items beside the wagon.
- Items underneath the wagon.
- Items separated by terrain.
- Two nearby collecting wagons.
- Collection while stationary on a slope.
- Rejection while moving.
- Unauthorized or unsupported item pickup.
- Projection removal.
- Orderly restart.
- Injected transaction failures.

Verify that collection never duplicates or silently deletes an unaccepted remainder.

### 32. Basic visual verification

Keep decorative verification proportional to the simple design.

Use a native Luanti client to inspect:

- Empty wagon interior.
- One representative item.
- Two representative items.
- Three representative items, where practical.
- Cargo updates after inventory changes.
- Cargo movement with the wagon.
- Cargo pitch on a 45-degree grade.
- Cargo disappearance after unloading.
- Cleanup and reconstruction after projection removal.

Confirm that decorative objects cannot be picked up or collected.

Minor intersections are acceptable.

Do not introduce expensive geometric certification for decorative item representations.

The actual wagon body and wheel geometry still require the existing railway clearance verification.

### 33. Native survival workflow

Use actual Luanti clients to verify that players can:

1. Craft Minecart T1.
2. Upgrade an empty T1 item into Minecart T2.
3. Place a wagon on an owned route.
4. Attach it to a locomotive.
5. Open its native inventory.
6. Transfer items manually.
7. Throw items into its open top.
8. Transport the loaded wagon.
9. Unload the cargo.
10. Uncouple and retrieve the empty wagon.

Test both locomotive types.

Include level routes, graded 2×3 tunnels, reverse journeys and supported widened bends.

Verify mixed-tier minecart consists.

### 34. Autonomous transport and persistence

Run loaded freight consists using both locomotive types.

Include:

- Coal Locomotive with four minecarts.
- Biofuel Locomotive with eight minecarts.
- Mixed T1 and T2 minecarts.
- Cold intermediate mapblocks.
- Orderly restart during dispatch.
- Exact endpoint arrival.
- Cargo recovery after projection reconstruction.

Verify complete inventory equality before and after each journey.

Include worn and metadata-bearing stacks.

Verify fuel consumption remains consistent with the previously approved distance-based model.

No permanent activation of intermediate route mapblocks is permitted.

### 35. Regression tests

Run relevant existing suites:

- Railway core.
- Coal Locomotive.
- Biofuel Locomotive.
- Constant-rate cargo fixture profiles.
- Passenger attachment and recovery.
- Route reservations.
- Coupling and consist limits.
- Storage API.
- Conveyor transport.
- Industry progression.
- Shared Mapblock Loading API.

Preserve the existing name/count automation restrictions.

Full ItemStack support inside railway minecarts must not silently change the contracts of Cache, Conveyor or other existing logistics systems.

### 36. Documentation

Create:

```text
Task 10.1h.2.md
tests/tier2p10/minecarts/README.md
```

Add reproducible model generation sources and exported assets.

Update:

- `docs/architecture/railway.md`
- `docs/architecture/storage.md`
- `docs/architecture/materials.md`
- `docs/architecture/core.md`
- Architecture and verification indexes.
- `AGENTS.md`, where shared contracts require updates.
- Project roadmap.

Document:

- Exact recipes and item IDs.
- Slot-based cargo schemas.
- Full ItemStack persistence.
- Native inventory interaction.
- Name/count compatibility.
- Dropped-item collection.
- Collection geometry.
- Resource transaction behavior.
- Simple cargo visualization.
- Placement and coupling.
- Actual verification results.
- Remaining crash-recovery limitations.

### 37. Acceptance criteria

Task 10.1h.2 is complete when:

1. Minecart T1 provides eight native inventory slots.
2. Minecart T2 provides sixteen native inventory slots.
3. Both tiers use their approved recipes.
4. Both accept ordinary inventory items without artificial cargo type or aggregate count restrictions.
5. Wear and metadata survive transport and restart.
6. Native inventory interaction works.
7. Stationary minecarts collect eligible dropped items from above.
8. Partial collection preserves the world-item remainder.
9. Empty minecarts visibly have empty cargo bodies.
10. Loaded minecarts display a simple representation of one to three item types.
11. Decorative visualization remains lightweight and non-authoritative.
12. Cargo visualization never blocks railway movement or resource operations.
13. Both locomotive types support both minecart tiers.
14. Automatic coupled placement preserves existing vehicle positions.
15. Loaded consists pass required graded 2×3 tunnel checks.
16. Inventory and fuel accounting conserve resources.
17. Relevant existing regression tests pass.
18. Documentation reflects actual implementation.

Report any unsupported configuration, unresolved blocker or unexecuted verification.

Do not fabricate test success.

Do not automatically start the next task.

### 38. Next task

After acceptance:

**Task 10.1h.3: Passenger Minecart**

Implement the Tier 1 passenger wagon using the already verified direct native player attachment with inherited wagon pitch and yaw.

### Implementation and verification

[Railway implementation and controls](docs/architecture/railway.md#minecarts) · [Recipes](docs/architecture/materials.md#minecart-crafting) · [Asset, runtime and client verification](tests/tier2p10/minecarts/README.md)
