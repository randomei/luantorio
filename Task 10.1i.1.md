# Luantorio — Task 10.1i.1
## Railway Station T1 & Station Infrastructure

**Status:** Approved for production implementation.

### 1. Objective

Implement the production Tier 1 Railway Station with integrated automatic Coal Locomotive refueling.

Establish the common station infrastructure required for the future timetable system, cargo loading and unloading, and Tier 2 liquid-fuel stations.

Railway stations must be compact, easy to configure, and independent of the electrical network.

A station automatically discovers its associated rail directly in front of its facing direction.

Do not require manual rail linking with the Factory Wrench.

### 2. Source of truth

Follow the current repository and `AGENTS.md`.

Read the relevant architecture documents, production implementation and verification reports:

- `Luantorio Technical Architecture.md`
- `ROADMAP.md`
- `docs/architecture/README.md`
- `docs/architecture/railway.md`
- `docs/architecture/storage.md`
- `docs/architecture/materials.md`
- `docs/architecture/core.md`
- `docs/architecture/modeling.md`
- `Task 10.1g.md`
- `Task 10.1h.1a.md`
- `Task 10.1h.2.md`
- `Task 10.1h.3.md`
- `api_railway.lua`
- `railway_routes.lua`
- `railway_geometry.lua`
- `railway_fuel.lua`
- `railway_passengers.lua`
- `railway_player_inventory.lua`
- `coal_rolling_stock.lua`
- `biofuel_rolling_stock.lua`
- `locomotive.lua`
- `api_storage.lua`
- `api_conveyor.lua`
- `api_maploading.lua`
- `wrench.lua`
- `init.lua`

Use the installed Luanti version's Lua API.

The currently documented verification environment is Luanti 5.18.1 with Minetest Game release 38214.

Prefer current implementation and architecture over superseded historical specifications.

### 3. Preserve existing railway functionality

Preserve:

- Unassigned rolling-stock placement.
- Local powered travel without commissioned routes.
- Manually commissioned routes.
- Shared rails and overlapping routes.
- Virtual routed travel.
- Existing coupling and uncoupling.
- Locomotive-specific wagon limits.
- Existing fuel consumption.
- Freight ItemStack inventories.
- Passenger seating and offline reservations.
- Automatic passenger restoration.
- Moving passenger exit.
- Existing rolling-stock contact behavior.

Do not restore passenger geometry validation.

Do not introduce train collision avoidance or signal blocks in this task.

### 4. Approved railway station architecture

The railway system will contain:

1. Physical tracks.
2. Named stations.
3. Timetables containing ordered station IDs.
4. Train dispatch and station service.

Keep these responsibilities separate internally.

A station is not a commissioned track path or a timetable.

Several timetables may reference the same station.

Several trains may use the same timetable.

The existing Railway Core remains responsible for authoritative motion, fuel consumption, track validation and virtual transport.

### 5. Implementation scope

Implement:

- Railway Station T1.
- Stable station identities.
- Persistent station registry.
- Automatic rail association.
- Station naming.
- Station configuration UI.
- Coal storage.
- Coal input through the existing logistics infrastructure.
- Automatic Coal Locomotive refueling.
- Station arrival and service ownership.
- Safe handling of station lifecycle and persistence.
- Common interfaces for future timetable and station upgrades.
- Documentation, ROADMAP correction and verification.

Do not implement the complete timetable editor in this task.

Do not implement production Station T2, Minecart Loader or Minecart Unloader yet.

### 6. Railway Station T1 registration

Register the node:

```text
luantorio:railway_station_t1
```

English description: Railway Station T1.

Russian description: Железнодорожная станция T1.

| Parameter | Value |
|---|---:|
| Technology tier | 1 |
| Dimensions | 1×1×1 nodes |
| Coal capacity | 99 items |
| Maximum refueling rate | 4 Coal Lumps/s |
| Electrical consumption | 0 FE |
| Electrical buffer | None |
| Electrical connection | None |
| Rail association | Automatic |
| Station naming | Supported |
| Compatible arriving trains | All supported rolling stock |
| Compatible refueling target | Coal Locomotive |

The station can serve as an ordinary passenger stop without any stored fuel.

### 7. Crafting recipe

Use the ordinary 3×3 crafting grid.

| | | |
|---|---|---|
| Iron Plate | Iron Gear | Iron Plate |
| Industrial Casing | Chest | Industrial Casing |
| Iron Plate | Bronze Bushing | Iron Plate |

Registration:

```lua
{
    {
        "luantorio:iron_plate",
        "luantorio:iron_gear",
        "luantorio:iron_plate",
    },
    {
        "luantorio:industrial_casing",
        "default:chest",
        "luantorio:industrial_casing",
    },
    {
        "luantorio:iron_plate",
        "luantorio:bronze_bushing",
        "luantorio:iron_plate",
    },
}
```

Output: one Railway Station T1.

Verify all exact item IDs against the repository.

Verify that the entire recipe is obtainable at Tier 1 without Industrial Steel or MV production.

### 8. Production model

Create an original compact industrial station model.

Visual requirements:

- Iron structural frame and casing.
- Visible coal bunker or loading compartment.
- Mechanical fuel handling mechanism.
- Front station control panel.
- Clearly distinguishable rear coal input.
- Industrial railway appearance consistent with Luantorio.

Keep the entire physical model within its 1×1×1 node volume.

Do not extend static geometry into the adjacent track.

Provide an appropriate inventory icon.

Use existing modeling conventions and reproducible asset generation.

No animated refueling arms, hoses or auxiliary entities are required.

### 9. Placement and orientation

Use standard horizontal `facedir` orientation.

When placed, the station's front face must face the placing player.

Support all four horizontal orientations.

Do not allow upside-down or vertical station orientations.

Use existing Luantorio placement and rotation conventions.

The Factory Wrench may rotate a station by 90 degrees after validating the station lifecycle conditions.

### 10. Automatic rail association

The station associates with the single adjacent node immediately in front of its front face.

Conceptual calculation:

```lua
local front = vector.multiply(
    core.facedir_to_dir(node.param2), -1
)

local rail_pos = vector.add(pos, front)
```

Verify the exact front-face convention against the actual model and registered node orientation.

Use the existing railway track registry and validation functions.

Do not search surrounding rails in multiple directions.

Do not require manual rail linking.

Do not introduce a special station rail node.

Support ordinary registered railway tracks, including standard compatible Carts rails.

### 11. Station track requirements

A valid station must face a supported horizontal rail.

The associated rail must belong to a straight horizontal section running perpendicular to the station's front direction.

Permit a horizontal terminal rail with a valid continuation along that axis.

Reject:

- Sloped station rails.
- Curved station rails.
- Unsupported rails.
- Ambiguous junctions.
- Rails directed toward the station block.
- A rail already associated with another station.
- Unavailable or unverifiable map data.

The route itself may contain ordinary supported grades and curves.

Do not require the entire railway route to be horizontal.

Use existing track topology validation rather than implementing a second track interpretation system.

### 12. Port configuration

| Face | Function |
|---|---|
| Front | Automatically associated rail |
| Rear | Coal input |
| Left | Unused |
| Right | Reserved for future T2 fluid input |
| Top | Unused |
| Bottom | Unused |

Accept automated coal insertion only through the rear face.

Manual access uses the station formspec.

Do not register an electrical port.

### 13. Station identity and registry

Every placed station receives a stable unique ID.

A station record should contain the necessary authoritative information:

- Stable station ID.
- Owner.
- Placement position.
- Placement identity or generation.
- Station tier.
- Display name.
- Orientation and associated rail position.
- Refueling enabled state.
- Authoritative resource state or a reference to its single authoritative owner.

Use stable station IDs in future timetable references.

Do not use the display name or coordinates alone as persistent identity.

Maintain position and rail-position indexes.

A station name is presentation data. Renaming must not change its ID.

Use the existing monotonic railway identity allocator where practical.

Do not reuse an old station ID for an unrelated replacement at the same position.

### 14. Station naming

Provide a sensible default station name.

Allow the owner to rename the station through its interface.

Station names:

- May contain spaces.
- Must have a reasonable bounded length.
- Must be safely escaped in formspecs.
- Must support UTF-8.
- Must not serve as authorization tokens.

Where identical names exist, distinguish stations through their coordinates or another short identifier in future selection interfaces.

Do not invalidate a station merely because another station has the same display name.

### 15. Station lifecycle

A station may be constructed before the adjacent rail.

Support the following behavior:

| Event | Required behavior |
|---|---|
| Compatible rail already exists | Associate automatically |
| Rail does not yet exist | Remain registered but disconnected |
| Compatible rail is placed later | Recognize the connection automatically |
| Rail is removed | Suspend station service |
| Rail is restored | Revalidate and restore the connection |
| Station is rotated | Recalculate the front rail |
| Station is renamed | Preserve stable identity |
| Mapblock is unloaded | Preserve the station record |
| Station is removed | Invalidate its service and future timetable references |

Do not treat `ignore` as air or as confirmed station deletion.

Do not delete station resources because its mapblock is temporarily unavailable.

Avoid permanent per-node polling timers.

Prefer existing topology notifications and validation at configuration, route compilation and service boundaries.

### 16. Station rotation and removal

Integrate station rotation into the existing Factory Wrench handling.

Require owner authorization and applicable protection checks.

Reject rotation or removal during an active station resource transaction.

Do not rotate a station into a conflicting rail association.

Reject dismantling while coal remains stored.

Do not allow station removal to delete or duplicate fuel.

Return one ordinary station item when dismantled through the approved node lifecycle.

A replacement station must receive a new identity.

Preserve unrelated trains, cargo and passenger reservations when a station becomes unavailable.

### 17. Station interface

Provide a compact native formspec.

Display:

- Railway Station T1.
- Editable station name.
- Connection state.
- Associated rail position.
- Coal amount and capacity.
- Automatic refueling state.
- Current service status.
- Serviced train, if any.
- Relevant failure or waiting reason.

Provide manual coal deposit and recovery using the appropriate existing inventory exchange mechanisms.

Provide an Automatic Refueling toggle.

Automatic refueling is enabled by default.

Use the shared station configuration interface as the future foundation for Station T2.

Do not implement the timetable editor yet.

### 18. Coal buffer

The station stores up to 99 ordinary Coal Lumps:

```text
default:coal_lump
```

Accept only plain coal with zero wear and empty metadata.

Do not accept arbitrary solid fuels.

Do not consume coal as station operating energy.

Coal is exclusively a stored locomotive fuel resource.

Do not create a second authoritative copy of the coal balance in UI metadata, detached inventories or cosmetic entities.

Prefer keeping the station's authoritative fuel balance in the same railway checkpoint as locomotive fuel, if this can be integrated cleanly with the current persistence model.

The node and UI may expose derived views.

If a node-owned inventory is chosen instead, preserve exact guarded exchange and explicitly document the independent persistence boundary.

### 19. Automated coal input

Integrate with the existing Storage API and conveyor infrastructure.

Use:

```lua
luantorio.storage.insert(
    station_pos,
    item_name,
    count,
    source_pos
)
```

Register the appropriate station inserter and receiving-face information.

Requirements:

- Accept only ordinary coal.
- Accept only through the rear face.
- Respect the 99-item capacity.
- Return the exact unaccepted remainder.
- Revalidate the actual station identity.
- Preserve applicable protection and logistics contracts.
- Reject insertion into an unavailable, removed or replaced station.

Use existing conveyor throughput rules.

Do not create a separate station item transport network.

Automatic input must not consume customized ItemStacks.

### 20. Station arrival and docking

The associated rail is the station's stopping marker.

The approved stopping convention is that the leading end of an arriving consist stops at the station marker, accounting for the existing railway extent and endpoint reserve calculations.

Use the current consist distance axis.

Conceptually, if:

- `s` is the station marker distance.
- `left` and `right` are the actual consist extents returned by the existing railway geometry.
- Positive movement follows increasing route distance.

Then the target reference coordinate is:

```text
Positive approach: s - right
Negative approach: s + left
```

Verify the calculation against the actual `extent()` and `destination()` contracts.

Do not teleport or snap the complete train into the station.

Use the existing braking and dispatch solver.

The entire consist must fit within its legal path interval.

Station service must support arrival from either direction.

A reversal while parked must not silently relocate the train.

For this task, exercise station arrival using existing commissioned routes and numeric destination support.

The full named-station dispatch UI belongs to Task 10.1i.2.

### 21. Station service ownership

A station can service at most one consist at a time.

A consist may hold at most one station service claim at a time.

Service ownership must reference the actual current station and consist identities.

Use a generation-fenced service session or another equivalent bounded mechanism.

A train merely passing the station must not receive fuel.

A train stopped somewhere else must not receive fuel.

Acquire service only when the train is stationary and correctly aligned with the station's stopping marker.

Do not require the locomotive itself to stand directly in front of the station.

The station services the locomotive belonging to the accepted consist.

This is intentional and supports bidirectional shuttle operation.

### 22. Multiple arriving trains

Preserve the existing behavior allowing independent trains to pass through each other.

Station service exclusivity must not become a track reservation or a physical collision system.

If several trains are eligible for the same station, choose one deterministically.

Use a simple stable arrival order or equivalent fair arbitration.

Other trains remain unserviced until the station becomes available.

Release service when the accepted train departs, is no longer correctly aligned, or its service claim becomes invalid.

Do not permanently reserve a station for a missing or stale consist.

The future timetable system will consume these service states.

### 23. Automatic Coal Locomotive refueling

Use the registered locomotive fuel definition.

Current Coal Locomotive profile:

```text
Fuel item: default:coal_lump
Fuel units per lump: 400
Locomotive capacity: 8000 units
Equivalent capacity: 20 Coal Lumps
```

Transfer whole Coal Lumps only.

Maximum transfer rate: 4 Coal Lumps per second per station.

At the approved rate:

- Empty Coal Locomotive refueling takes approximately 5 seconds.
- A full station holds four complete locomotive refills and 19 additional Coal Lumps.

Do not modify existing locomotive capacity, speed or fuel consumption.

### 24. Exact fuel accounting

Calculate available locomotive capacity using the existing integer fuel and prepaid fractional credit representation.

Conceptual calculation:

```lua
local space = math.max(
    0,
    capacity - fuel_units - math.ceil(fuel_credit)
)

local amount = math.min(
    station_coal,
    transfer_budget,
    math.floor(space / units_per_item)
)
```

Adapt this to the actual shared fuel implementation.

The transfer must debit exactly `amount` Coal Lumps from the station and credit exactly `amount * units_per_item` to the locomotive.

Do not discard fractional fuel credit.

Do not overfill the locomotive.

A residual space smaller than one Coal Lump must remain unused.

Do not consume an entire Coal Lump for a partial denomination.

### 25. Automatic resource authorization

The current `change_fuel()` operation uses a live player authorization context.

Automatic station refueling requires a narrowly scoped internal service operation.

Do not fabricate a Player ObjectRef.

Do not weaken the existing public player authorization checks.

The automatic operation must validate:

- Station identity.
- Station owner authorization.
- Consist identity and generation.
- Valid station service claim.
- Stationary locomotive.
- Compatible fuel profile.
- Actual fuel capacity.
- Available station coal.
- Applicable protection.
- Absence of unresolved resource conflicts.

For this initial implementation, service only consists owned by the station owner.

Design the authorization boundary so explicit shared-station access can be added later without bypassing protection.

### 26. Transaction and persistence integrity

Prefer an atomic logical update of the station coal balance and locomotive fuel balance within the existing authoritative railway checkpoint.

Reuse the shared checkpoint failure handling.

Do not implement automatic fueling as an unguarded sequence of independent resource mutations.

On confirmed failure, restore the previous coherent state.

On ambiguous failure, preserve the existing railway reconciliation and fencing policy.

Prevent retry from crediting the same fuel twice.

Station insertion from player inventory or external logistics may cross independent engine persistence domains.

Use the appropriate existing guarded transaction contracts.

Do not claim crash atomicity across independent map, inventory and ModStorage saves.

Document any remaining interruption window.

### 27. Refueling conditions

Automatic refueling proceeds only when:

- The station is connected.
- Refueling is enabled.
- A valid service claim exists.
- The accepted consist contains a compatible Coal Locomotive.
- The locomotive is stationary.
- The station has coal.
- At least one complete Coal Lump fits.

Stop refueling when any condition ceases to be satisfied.

A station without coal remains usable as an ordinary railway stop.

A Biofuel Locomotive may stop at Station T1 but receives no fuel.

Lack of station fuel must not itself prohibit departure.

Future timetable departure conditions determine whether a train waits for fuel.

### 28. No electrical requirements

Station T1 consumes zero FE.

Do not:

- Register an energy consumer.
- Create an FE buffer.
- Require an LV cable.
- Require a generator.
- Charge FE for automatic refueling.
- Introduce idle energy consumption.

The future Station T2 also operates without FE.

Locomotive propulsion continues consuming its own fuel normally.

### 29. Scheduling and maploading

Integrate station service into a shared bounded railway service cycle.

Do not introduce one permanent globalstep callback per station.

Use indexes or bounded active work queues.

Do not scan every registered station against every train on every movement substep.

Refueling must work while the owner is offline, subject to valid station and protection authorization.

Reuse existing bounded maploading functionality.

Do not require full-route activation.

Do not generate terrain.

Prefer existing-data loading for logical refueling when the authoritative resource balance and live node identity can be verified without activation.

Use temporary activation only when genuinely required.

Release station-related requests and leases when no longer needed.

No historical refueling catch-up is permitted.

Idle or unavailable stations do not accumulate unlimited transfer credit.

### 30. Future timetable compatibility

Prepare station APIs sufficient for the next task to:

- List authorized stations.
- Resolve stable station IDs.
- Query station name and location.
- Query connection availability.
- Calculate legal train stopping coordinates.
- Query station service ownership.
- Query refueling status.
- Release service before departure.

Use detached read-only snapshots for external queries.

Do not expose mutable authoritative tables.

The next task will compile existing track paths between selected stations and dispatch trains using numeric stopping coordinates.

Do not implement a general railway graph search, switches or alternative route selection now.

### 31. Approved future Station T2 design

Document the following approved design without registering Station T2 yet:

```text
luantorio:railway_station_t2
```

| Parameter | Value |
|---|---:|
| Technology tier | 2 |
| Dimensions | 1×1×1 |
| Coal capacity | 99 items |
| Ethanol capacity | 200 L |
| Coal refueling | 4 items/s |
| Ethanol refueling | 4 L/s |
| Electrical consumption | 0 FE |

Station T2 retains all Station T1 functionality.

The rear face remains the coal input.

The right face becomes the Ethanol input.

Use the existing fluid network and integer-liter contracts.

Approved future recipe:

| | | |
|---|---|---|
| Reinforced Plate | Brass Tube | Reinforced Plate |
| Bearing | Railway Station T1 | Steel Impeller |
| Reinforced Plate | Fluid Tank | Reinforced Plate |

Output: one Railway Station T2.

Automatic ethanol refueling will transfer liquid directly without requiring portable canisters.

The Tier 2 Biofuel Locomotive retains its existing 50 L tank.

### 32. ROADMAP.md correction and expansion

Updating `ROADMAP.md` is mandatory.

The current roadmap still lists separate planned Coal Refueling Station and Ethanol Refueling Station devices.

Remove these obsolete separate-device entries.

Replace them with:

| Railway component | Tier | Status |
|---|---:|---|
| Coal Locomotive | 1 | Available |
| Minecart T1 | 1 | Available |
| Passenger Minecart | 1 | Available |
| Railway Station T1 with integrated coal refueling | 1 | Available after verified completion |
| Station timetable system | 1 | Planned |
| Minecart Loader | 1 | Planned |
| Minecart Unloader | 1 | Planned |
| Biofuel Locomotive | 2 | Available |
| Minecart T2 | 2 | Available |
| Railway Station T2 with integrated coal and Ethanol refueling | 2 | Planned |

Use accurate final status based on actual implementation and verification.

Update the Tier 1 and Tier 2 scope descriptions.

Document that:

- Both station tiers operate without electricity.
- Stations automatically associate with adjacent front-facing rails.
- Named stations form the foundation of automatic timetables.
- Station refueling is integrated rather than implemented through separate refueling devices.
- Cargo loading and unloading remain separate scalable devices.

### 33. ROADMAP development sequence

Record the current railway development sequence.

| Task | Description | Status |
|---|---|---|
| 10.1g | Railway Core | Implemented |
| 10.1h.1 | Biofuel Locomotive | Implemented |
| 10.1h.1a | Coal Locomotive | Implemented |
| 10.1h.2 | Freight Minecarts | Implemented |
| 10.1h.3 | Passenger Minecart and passenger simplification | Implemented |
| 10.1h.4 | Rolling Stock Integration | Substantially covered by completed tasks |
| 10.1i.1 | Railway Station T1 and station infrastructure | Current task |
| 10.1i.2 | Timetable System and Automatic Dispatch | Planned |
| 10.1i.3 | Minecart Loader and Minecart Unloader | Planned |
| 10.1i.4 | Railway Station T2 and Ethanol refueling | Planned |
| 10.1i.5 | Automated Railway Integration and Balancing | Planned |
| 10.1j | Railway Integration and Acceptance | Planned |
| 10.2 | Technology Progression Audit | Planned |
| 10.3 | Tier 2 System Integration | Planned |
| 10.4 | Tier 2 Balance | Planned |
| 10.5 | Performance and Persistence Verification | Planned |
| 10.6 | Final Tier 2 Acceptance and Freeze | Planned |

Move remaining Rolling Stock Integration checks into the relevant final integration stages rather than creating a redundant large implementation task.

Do not claim that all historical railway acceptance tests have passed.

Preserve existing Tier 0 through Tier 6 progression and unrelated agriculture plans.

Distinguish approved future features from implemented functionality.

Add links to relevant task specifications, architecture documents and verification reports.

Do not invent completion dates or verification results.

### 34. Future timetable requirements to record

The roadmap or relevant planning section must record the approved direction for Task 10.1i.2:

- Named stations with stable IDs.
- Ordered station selection.
- Reusable named timetables.
- Multiple trains per timetable.
- Intermediate station stops.
- Passing stations not included in the timetable.
- Automatic direction reversal where required.
- Single Journey mode.
- Repeat Timetable mode.
- Shuttle mode.
- Per-stop departure conditions.

Planned departure conditions:

- Wait for time.
- Full cargo.
- Empty cargo.
- Refuel to a specified level.
- Manual departure.

Cargo-related conditions become fully operational when the corresponding loading infrastructure is implemented.

Preserve Local Travel and existing Manual Route operation.

Complex branching, switches, signal blocks, closed physical rail loops and automatic alternate-path selection remain future work.

### 35. Functional verification

Verify:

- Exact crafting recipe.
- Tier 1 survival reachability.
- Placement facing the player.
- All four orientations.
- Correct front rail association.
- Correct rear coal input.
- Placement before rail construction.
- Automatic recognition of subsequently placed rails.
- Rail removal and restoration.
- Invalid slope and curve rejection.
- Duplicate rail association rejection.
- Station renaming.
- Stable identity after renaming.
- Safe rotation.
- Removal and replacement identity.
- Protected station interaction rejection.
- Manual coal deposit and recovery.
- Conveyor delivery.
- Coal capacity enforcement.
- Rejection of non-coal and customized stacks.
- Station operation without an electrical network.

### 36. Refueling verification

Test:

- Empty Coal Locomotive refueling.
- Partially fueled locomotive.
- Full locomotive.
- Fractional residual fuel credit.
- Station with fewer than four Coal Lumps.
- Empty station.
- Refueling disabled.
- Train passing without stopping.
- Train stopping at an unrelated position.
- Arrival from both directions.
- Mixed freight and passenger consists.
- Maximum supported Coal Locomotive consist.
- Locomotive located at the opposite end of the arriving consist.
- Incompatible Biofuel Locomotive.
- Competing trains at the same station.
- Departure during service.
- Offline owner.
- Protected or unauthorized consist.

Measure actual transfer rate and verify exact conservation of Coal Lumps and locomotive fuel units.

### 37. Persistence and fault verification

Test:

- Station registration after orderly restart.
- Exact coal balance after restart.
- Correct rail association reconstruction.
- Unloaded station mapblocks.
- Removed and replaced station nodes.
- Unavailable map data.
- Invalid or stale service claims.
- Confirmed checkpoint rejection.
- Ambiguous checkpoint handling where applicable.
- No repeated fuel credit after retry.
- Station removal during pending work.
- Release of temporary maploading resources.

Do not report independent engine save crash atomicity unless it is actually established.

### 38. Regression requirements

Run relevant existing verification suites:

- Railway Core.
- Shared tracks.
- Coal Locomotive.
- Biofuel Locomotive.
- Freight Minecarts.
- Passenger Minecart.
- Fuel accounting.
- Conveyor and Storage API integration.
- Maploading.

Verify that station infrastructure does not alter ordinary local train travel.

Verify that no passenger geometry validation has been reintroduced.

Exercise native player interactions in disposable worlds where practical.

### 39. Documentation

Create:

```text
Task 10.1i.1.md
tests/tier2p10/railway_station_t1/README.md
```

Update:

- `ROADMAP.md`
- `docs/architecture/railway.md`
- `docs/architecture/storage.md`
- `docs/architecture/materials.md`
- `docs/architecture/core.md`
- `docs/architecture/README.md`
- Relevant verification indexes.
- `AGENTS.md` only where new persistent station invariants need to be recorded.

Maintain English and Russian translation catalogs.

Document station identities, lifecycle, orientation, service ownership, automatic refueling, exact resource accounting and maploading behavior.

Include reproduction commands and actual verification results.

### 40. Acceptance criteria

Task 10.1i.1 is complete when:

1. Railway Station T1 is available in survival.
2. It occupies one node.
3. It faces the placing player.
4. It automatically associates with the rail in front.
5. It supports stable station identity and naming.
6. It stores up to 99 ordinary Coal Lumps.
7. Coal can be supplied manually and through existing logistics.
8. Correctly arriving Coal Locomotives are automatically refueled at up to four Coal Lumps per second.
9. Resource conservation is maintained.
10. Refueling works without FE.
11. Station service supports arrival from either direction.
12. Multiple arriving trains cannot consume the same station resources simultaneously.
13. Station lifecycle and restart preserve authoritative state.
14. Existing railway behavior remains intact.
15. Future timetable integration has a clear station API foundation.
16. Relevant tests pass.
17. ROADMAP.md reflects the approved architecture and development sequence.
18. Documentation accurately distinguishes implemented and planned functionality.

Perform an independent review of resource ownership, persistence, authorization and regression risks according to `AGENTS.md`.

Report unresolved blockers, unexecuted tests, assumptions and limitations.

Do not fabricate evidence.

### 41. Next task

After acceptance, proceed to planning:

**Task 10.1i.2 — Timetable System & Automatic Dispatch**

Do not automatically begin its implementation.

The next task will introduce named reusable timetables, ordered station selection, automatic station-to-station dispatch, departure conditions and repeated or shuttle operation.
### Implementation and verification

Railway Station T1 is registered and available through the Tier 1 crafting chain. Its coal buffer, numeric arrival handling and automatic refueling use the railway checkpoint and shared service scheduler. The Factory Wrench rotates the station and the rear input uses the existing conveyor infrastructure. The roadmap records the planned timetable, minecart cargo and Station T2 work.

The verification report records the executed Luanti 5.18.1 fixture, checkpoint fault outcomes, native client check and remaining coverage. [Station T1 verification](tests/tier2p10/railway_station_t1/README.md) · [Station architecture](docs/architecture/railway.md#stations)
