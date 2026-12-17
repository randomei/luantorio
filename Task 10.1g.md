# Luantorio — Tier 2 Heavy Industry

> Task 10.1h.3 supersedes this document’s passenger movement geometry and disconnect and reconnect requirements. The earlier results below remain historical. [Task 10.1h.3](Task%2010.1h.3.md)
## Task 10.1g: Universal Railway API

**Status:** Production core implemented. See the [verification report](tests/tier2p10/railway_core/README.md) for completed and outstanding acceptance checks.

**Objective:** Implement an extensible, authoritative railway framework for Luantorio using standard Minetest Game rails and the verified principles established by Tasks 10.1f through 10.1f.3.

The framework must support autonomous freight trains, passenger trains, mixed consists, steep underground railways, bidirectional movement, persistent cargo and future locomotive technologies.

This task implements the railway core. Final rolling stock, crafting recipes, production stations and gameplay fuel balance belong to subsequent tasks.

## 1. Repository inspection

Follow the current `AGENTS.md` and its agent orchestration requirements.

Read:

- `Luantorio Technical Architecture.md`
- `docs/architecture/README.md`
- `docs/architecture/core.md`
- `docs/architecture/storage.md`
- `docs/architecture/transport.md`
- `docs/architecture/mining.md`
- `docs/architecture/tools.md`
- `docs/architecture/fluids.md`
- `api_maploading.lua`
- `api_storage.lua`
- `api_transport.lua`
- `api_conveyor.lua`
- `api_tool_fuel.lua`
- `api_fluid_containers.lua`
- `wrench.lua`
- `init.lua`
- `mod.conf`
- `Task 10.1e.md`

Inspect the locally available railway research implementation and verification reports:

- `tests/railway_research/recommendation.md`
- `tests/railway_research/final_railway_geometry.md`
- `tests/railway_research/passenger_geometry_optimization.md`
- `tests/railway_research/coupler_optimization.md`
- `tests/railway_research/passenger_recovery.md`
- `tests/railway_research/station_interruption_results.md`
- Existing prototype source and fixtures.

The railway research files may exist only in the local working tree or a research branch. Locate and preserve them before implementation.

Do not assume that experimental files are already committed to main.

If a research source is unavailable, report the missing source and distinguish reconstructed behavior from reused implementation.

Use the installed Luanti API version. The research baseline was Luanti 5.18.1 with Minetest Game release 38214.

## 2. Approved architecture

The following decisions are approved:

- Independent Luantorio railway engine.
- Standard Minetest Game rails.
- Recorded, validated, bidirectional routes.
- One authoritative logical consist.
- One locomotive and up to eight wagons.
- Individual vehicle geometry and resource definitions.
- Freight, passenger and mixed consists.
- Autonomous cargo movement without nearby players.
- Native player attachment for passenger transportation.
- Existing-only map data loading.
- Exclusive routes for the first implementation.
- No mandatory Minecart or Advtrains dependency.
- No new industrial rail family at Tier 2.
- Compatibility with existing 2×3 Drill T2 tunnels for approved vehicle profiles.

### Mandatory visual-overlap policy

The user explicitly permits minor visual overlap between neighboring vehicles belonging to the same consist.

Do not require mathematically perfect separation between every decorative body, wheel, buffer or coupler component.

The railway engine must not stop a train merely because two adjacent decorative vehicle models slightly intersect.

Continue enforcing:

- Track validity.
- Supporting terrain validity.
- Environmental clearance.
- Passenger safety clearance.
- Logical vehicle ordering.
- Separation between independent consists.
- Valid route reservations.
- Stable resource ownership.

Significant visual overlap remains a rolling-stock modeling issue. It is not a reason to implement a complete rigid-body railway simulator.

## 3. Scope exclusions

Do not implement:

- Final Biofuel Locomotive.
- Final Ore Minecart or Cargo Minecart.
- Final Passenger Minecart.
- Survival crafting recipes for rolling stock.
- Final locomotive tank capacities or fuel consumption.
- Production loading and unloading machines.
- Production refueling stations.
- Automatic railway switches.
- Multi-train signaling.
- Shared-route dispatch.
- Railway electrification.
- New industrial rails.
- Changes to existing drill excavation patterns.
- Physical force-based coupling.
- Wheel physics simulation.

Use isolated test profiles to exercise the production API.

Experimental vehicles must not become obtainable survival items.

## 4. Module organization

Suggested module layout:

```text
api_railway.lua
railway_tracks.lua
railway_routes.lua
railway_geometry.lua
railway_consists.lua
railway_motion.lua
railway_validation.lua
railway_storage.lua
railway_visuals.lua
railway_passengers.lua
```

Adapt this layout to actual repository conventions.

Avoid unnecessary fragmentation and duplicate abstractions.

Load railway modules after their required storage, fluid, maploading and tool dependencies.

Keep internal mutable tables private.

Expose validated public methods rather than direct access to authoritative records.

Use English identifiers and source strings, the `core` namespace and the existing translator.

Maintain English and Russian translations for user-visible status messages.

## 5. Optional Carts integration

Add `carts` as an optional dependency if required by the actual registered-node initialization order.

The initial supported standard track types are:

```lua
carts:rail
carts:powerrail
carts:brakerail
```

Resolve registered aliases, including `default:rail` where applicable.

Register only track nodes that actually exist.

If the Carts mod is unavailable:

- Preserve normal Luantorio operation.
- Keep the generic railway registry available.
- Disable unavailable standard-track functionality gracefully.
- Do not register replacement vanilla rails.

Never modify global Carts movement parameters or ordinary cart behavior.

Powered Rail provides no free acceleration or fuel to a Luantorio locomotive.

Brake Rail applies a railway-specific speed restriction. Use a configurable default of 4 geometric nodes/s for the initial test profiles.

Do not copy external railway implementations without verifying their licenses.

## 6. Public railway API

Use the namespace:

```lua
luantorio.railway
```

Suggested public contracts:

```lua
register_track(def)
register_vehicle(def)

get_track(pos)
get_route(route_id)
get_consist(consist_id)
get_vehicle(vehicle_id)

request_route(start_pos, end_pos, context)
get_route_job(job_id)
cancel_route_job(job_id, context)
release_route(route_id, context)

create_vehicle(type_id, placement, context)
couple(first_id, first_end, second_id, second_end, context)
uncouple(consist_id, boundary, context)

assign_route(consist_id, route_id, context)
request_departure(consist_id, destination, context)
request_stop(consist_id, context)
request_reverse(consist_id, context)

insert_cargo(vehicle_id, item_name, count, context)
extract_cargo(vehicle_id, item_name, count, context)
get_cargo(vehicle_id)

board(player, vehicle_id, seat_id, context)
request_exit(player, context)

get_status(consist_id)
get_statistics()
```

These are proposed contracts, not existing methods.

The agent may refine names and signatures to match established Luantorio conventions.

Document the final contracts, return values, authorization requirements, failure codes and ownership semantics.

Do not expose a public method that bypasses protection, resource accounting, route validation or identity checks.

## 7. Track definitions

Track definitions should describe:

- Registered node name.
- Connection geometry.
- Supported horizontal and inclined connections.
- Optional speed restriction.
- Support requirements.
- Relevant node-state signature.
- Compatibility with other registered track types.

Do not infer compatibility solely from membership in a generic rail group.

Reuse the experimentally verified standard rail adjacency rules.

Support:

- Four cardinal directions.
- Horizontal straight tracks.
- Horizontal right-angle turns.
- Ascending and descending 1:1 grades.
- Horizontal-to-grade transitions.
- Grade-to-horizontal transitions.

Reject ambiguous junctions, unsupported connections and unresolved neighboring track data.

A visually connected rail is not automatically a valid logical connection.

Never rely on the current facing of a moving entity to determine the route.

## 8. Route representation

A route is an ordered, versioned record of existing connected rail positions.

Store:

- Stable route ID.
- Owner.
- Access policy.
- Route revision.
- Ordered rail positions.
- Cumulative geometric distance.
- Endpoint definitions.
- Track geometry version.
- Relevant topology signatures.
- Route validation status.

For the initial implementation, routes are non-branching and non-looping.

Maximum route length: **16,384 rail positions**.

Horizontal cardinal segments have length 1.

Cardinal 45-degree segments have length `sqrt(2)`.

Use geometric distance consistently for:

- Vehicle spacing.
- Travel distance.
- Movement speed.
- Braking.
- Fuel accounting.
- Station stopping positions.

Do not use rail-node count as geometric distance on slopes.

Reject duplicate positions, invalid coordinates, discontinuities and self-intersecting route definitions.

## 9. Bounded route compilation

Route discovery and compilation must be asynchronous within the running game server, using a bounded incremental job.

Do not scan an entire long route in one callback.

Suggested job states:

```text
pending
discovering
waiting_for_map
validating
completed
rejected
cancelled
```

Each job must have:

- Stable request identity.
- Owner.
- Authorized endpoints.
- Maximum route length.
- Bounded work per scheduler pass.
- Bounded pending state.
- Cancellation and timeout handling.
- Clear failure reason.

Start with a configurable processing budget, for example 128 rail positions per job slice, subject to a shared global limit.

Treat this budget as a technical tuning parameter, not a gameplay characteristic.

Do not generate terrain during route discovery.

Unknown map data suspends the job.

Compile cumulative distances once and use efficient indexed or binary-search lookups.

Separate route compilation measurements from steady-state movement measurements.

## 10. Exclusive route reservations

Persist exclusive reservations using stable route identities.

A route must not be assigned if it conflicts with another reserved route.

Check:

- Shared rail positions.
- Conflicting track connections.
- Insufficient separation between independently occupied swept corridors.
- Endpoint and station access conflicts.
- Existing parked vehicles.

Use hashed positions or bounded spatial indexes.

Reject ambiguous reservations rather than accepting unsafe overlap.

A disabled, blocked or stopped train retains its route reservation.

Do not release reservations solely because the owner disconnects or mapblocks unload.

Route release requires explicit authorization and confirmation that no vehicle still depends on the reservation.

Rebuild and validate reservation indexes after restart before allowing movement.

If persisted reservations conflict, hold all affected records for reconciliation.

### External carts

Standard Carts and third-party railway mods do not honor Luantorio reservations.

The first version requires physically separated routes.

Detect relevant active external objects ahead where supported and stop safely.

Do not claim that active-object detection guarantees collision prevention against every third-party object.

Do not delete, modify or take ownership of external carts.

## 11. Vehicle registration

Every vehicle type has a stable namespaced ID and a validated definition.

Suggested fields:

```lua
{
    id = "test:passenger_wagon",
    version = 1,
    role = "wagon",

    geometry = {
        body_length = 0.70,
        body_width = 0.70,
        body_height = 0.66,
        axle_spacing = 0.84,
        body_offset_y = 0.65,
        preferred_pitch = 1.95,
    },

    seats = {},
    cargo = {},
    propulsion = {},
    visuals = {},
}
```

The example is illustrative.

Vehicle definitions must support:

- Locomotive or wagon role.
- Geometry version.
- Individual axle geometry.
- Body and wheel placement.
- Coupler attachment points.
- Vehicle spacing requirements.
- Environmental clearance envelope.
- Passenger safety envelope.
- Optional cargo storage.
- Optional fuel storage.
- Optional passenger seats.
- Optional propulsion capabilities.
- Visual projection definition.

Reject malformed, unbounded or unsupported definitions.

Geometry changes must invalidate affected route-profile acceptance records.

Do not silently migrate an occupied train to incompatible geometry.

## 12. Geometry layers

Keep these geometry layers separate.

### A. Visual geometry

Rendered body, wheels, buffers, couplers and decorations.

Minor neighboring-vehicle overlap is permitted.

Visual geometry does not own train state and does not determine movement authority.

### B. Environmental clearance geometry

Conservative required space for the vehicle relative to:

- Terrain.
- Supporting steps.
- Roofs.
- Side walls.
- Infrastructure.
- Applicable node collision boxes.

The vehicle must not intentionally move through obstructing terrain.

### C. Passenger safety geometry

Include:

- Actual seated collision box.
- Audited player mesh components.
- Head and limb bounds.
- Seat and footrest.
- Relevant first-person eye clearance.
- Intersections with neighboring vehicles and occupants.

Passenger safety is not relaxed by the decorative-overlap policy.

### D. Logical occupation

Track-relative vehicle positions, consist extent and reserved movement corridor.

Independent consists must not occupy conflicting routes or movement envelopes.

## 13. Reference research profile

Use the verified Task 10.1f.3 profile as a historical geometry baseline. The production-core passenger fixture uses the revised direct attachment in Sections 31 and 32. Its certification comes from the direct-attachment tests.

| Parameter | Value |
|---|---:|
| Body length | 0.70 nodes |
| Body width | 0.70 nodes |
| Body height | 0.66 nodes |
| Axle sample separation along track | 0.84 nodes |
| Body datum above axle midpoint in world Y | 0.65 nodes |
| Vehicle center spacing along track | 1.95 nodes |
| Endpoint reserve | 0.55 nodes per end |
| Coupler pivots | Local `(0, 0, ±0.35)` |
| Seat origin | Local `(0.10, -0.15, 0.00)` |
| Seat orientation | Upright, 90° right |
| Seated collision box | 0.60 × 1.00 × 0.60 |
| Seated eye height | 0.80 nodes |

Preserve the complete verified environmental and passenger geometry where available in the research source, including the measured asymmetric limb bounds and footrest.

Do not reconstruct the complete certified envelope from the abbreviated table alone.

The research profile established at least 0.04 nodes of terrain separation for accepted straight and graded 2×3 configurations.

It is not a mandatory geometry for every future vehicle.

The research wheels visibly floated above the rails. Do not treat their visual placement as finalized.

Final wheel and rail contact alignment belongs to the rolling-stock implementation and must trigger fresh geometry validation.

## 14. Compact spacing

Make spacing configurable per vehicle pair or consist profile.

For the initial reference fixture, retain the verified 1.95-node spacing.

Do not globally enforce the experimental coupler's 89.5-degree articulation limit or perfect rigid-body separation as gameplay requirements.

Evaluate compact spacing candidates, including approximately 1.40 nodes, as a targeted performance and visual experiment.

Do not register an unverified compact passenger profile as accepted.

A shorter spacing must preserve:

- Positive, ordered vehicle offsets.
- Stable coupling relationships.
- Environmental clearance.
- Passenger-to-vehicle and passenger-to-passenger safety.
- Valid station stopping extents.
- Bidirectional travel.

Cache deterministic inter-vehicle geometry results by route revision, ordered vehicle geometry versions, spacing configuration and passenger profile.

Changes invalidate the cache.

Live terrain checks and live passenger-state guards remain mandatory.

## 15. Authoritative consist state

A consist owns one ordered sequence of vehicle records.

Suggested schema:

```lua
{
    schema_version = 1,
    id = "train_0001",
    owner = "player_name",
    generation = 1,

    route_id = "route_0001",
    route_revision = 1,

    distance = 152.75,
    direction = 1,
    speed = 0,

    state = "stopped",
    reason = nil,

    vehicles = {
        {
            id = "vehicle_0001",
            type = "test:locomotive",
            definition_version = 1,
            offset = 0,
            fuel = {},
        },
        {
            id = "vehicle_0002",
            type = "test:cargo_wagon",
            definition_version = 1,
            offset = 1.95,
            cargo = {},
        },
    },
}
```

The exact schema may be refined.

Maintain stable vehicle IDs independent of consist membership.

A vehicle may belong to exactly one authoritative consist or stationary vehicle group.

Vehicle identity allocation must survive restart.

Never reuse an identity while an older record, recovery ticket or pending operation can still refer to it.

Do not store ObjectRefs in persistent state.

Return defensive snapshots through inspection APIs.

## 16. Consist limits

Initial production limits:

- One locomotive per powered consist.
- Up to eight wagons.
- Up to nine total vehicles.
- One passenger per registered seat.
- Up to eight passengers with the initial one-seat wagon profiles.
- One dispatched consist per exclusive route.

The core may support registered stationary groups without a locomotive.

Such groups cannot move autonomously.

Keep future multi-locomotive support possible without implementing it now.

Validate limits during creation, route assignment, coupling, splitting and restart recovery.

## 17. Coupling and uncoupling

Implement guarded coupling and splitting operations.

The future rolling-stock UI will use Factory Wrench interaction with vehicle ends.

At the core level require:

- Both affected groups stationary.
- Valid vehicle and group identities.
- Authorized actor.
- Compatible track positions.
- Compatible coupling ends.
- Sufficient route space.
- No conflicting occupations.
- Approved resulting vehicle count.
- No occupied seats or unresolved passenger claims during consist restructuring.
- No pending cargo or fuel transfer.

Preserve each vehicle's cargo, fuel, identity and geometry.

Commit the complete membership change as one guarded logical operation.

A failed operation must not leave the same vehicle in two groups.

Do not teleport a wagon or silently change its position to make a coupling succeed.

If alignment is required, provide explicit feedback.

### Stationary split groups

Uncoupling can create stationary wagon groups.

Do not interpret these as additional independently dispatched trains on the same exclusive route.

A route containing a detached stationary group must remain in a maintenance or held state until a safe, nonconflicting complete movement envelope is available.

Reservations must not be discarded during splitting.

Support subsequent authorized recoupling.

No independent wagon propulsion is required.

## 18. Bidirectional movement

Use a fixed route orientation and a stable vehicle ordering.

Changing travel direction must not reverse the stored vehicle list or move cargo between vehicles.

The locomotive can push or pull the consist.

Define the authoritative distance datum precisely and derive every vehicle's position from it.

For each movement direction, compute the legal interval using the full consist extent, axle samples and endpoint reserves.

A train must never extend beyond its verified route.

Use axle-based poses to calculate body yaw and pitch.

Do not simulate each wagon as an independently propelled physical entity.

## 19. Movement parameters

Approved initial Tier 2 reference parameters:

| Parameter | Value |
|---|---:|
| Level maximum speed | 8 geometric nodes/s |
| Uphill maximum speed | 4 geometric nodes/s |
| Downhill maximum speed | 4 geometric nodes/s |
| Curve maximum speed | 4 geometric nodes/s |
| Acceleration | 4 nodes/s² |
| Service braking | 8 nodes/s² |
| Scheduler interval | 0.05 seconds |

Store capabilities in propulsion or vehicle profiles rather than hard-coding Tier 2 limits into the core.

Effective speed is constrained by:

- Locomotive capabilities.
- Vehicle restrictions.
- Track geometry.
- Route policy.
- Passenger restrictions.
- Verified movement distance.
- Processing budget.
- Braking requirements.

Future locomotive profiles must be able to request higher speeds without replacing ordinary rails.

Test 16, 32 and 64 nodes/s as experimental core stress bands where geometry permits.

These are not approved Tier 2 gameplay speeds.

## 20. Motion integration and braking

Use a bounded common movement scheduler.

Do not create a separate unlimited globalstep or timer for every wagon.

Integrate acceleration and braking using elapsed simulation time.

Calculate stopping distance using:

```text
stopping_distance = speed² / (2 × braking_deceleration)
```

Account for discrete updates, consist extent and a conservative validation margin.

Reduce speed before entering a slower segment, not only after reaching it.

Arrive at the configured station stopping coordinate without overshooting the authorized route.

Reverse only after stopping.

Separate normal service braking from emergency hold.

If a newly detected obstruction invalidates the available stopping distance, stop at the last verified position.

Never advance into known or unverified obstruction merely to preserve a smooth braking animation.

## 21. Delayed update handling

The movement solver must remain safe under long server steps.

Test:

```text
0.05 s
0.10 s
0.20 s
0.50 s
1.00 s
3.00 s
```

Validate every required traversed interval.

Use bounded substeps or a proven swept-path method.

Do not validate only the final position.

If the processing budget is exhausted:

- Commit only verified movement.
- Debit only its associated resources.
- Hold or slow the train.
- Discard unserved simulation time.

Never accumulate unlimited movement debt or teleport across unchecked track.

## 22. Route validation

Validate live track, support and required environmental clearance before advancing.

Check:

- Rail identity and geometry.
- Connected predecessor and successor.
- Supporting terrain.
- Current occupied interval.
- Proposed swept interval.
- Relevant collision boxes.
- Passenger envelope.
- Required map availability.
- Route revision.
- Current profile acceptance.

Use the existing research interval bounds where verified.

Conservative rejection is preferable to missed obstruction.

Treat inconclusive geometry, unsupported collision boxes and budget exhaustion as safe hold conditions.

Do not claim continuous collision guarantees for unsupported node geometry or untested third-party behavior.

Ordinary registered rail and support contact must not be mistaken for body obstruction.

## 23. Route invalidation

Use normal placement and digging callbacks where appropriate to mark affected route regions dirty.

Keep invalidation local and bounded.

A route may be edited by an external mod that bypasses normal player callbacks.

Therefore dirty notifications are an optimization, not the sole integrity mechanism.

Live movement must still validate required track and terrain.

Test:

- Missing rail.
- Replaced rail.
- Missing support.
- Added side obstruction.
- Added roof obstruction.
- Changes under a stationary vehicle.
- Changes behind the locomotive but ahead of a following wagon.
- Unavailable map data.
- Repaired geometry.

Damage does not delete cargo, fuel, vehicle identity or reservations.

After repair, revalidate the affected route and require an appropriate authorized resume action.

If geometry changes, compile a new route revision before movement.

## 24. Corner and grade-transition admission

Support the experimentally demonstrated straight level and graded routes.

For the revised passenger profile, revalidate the existing construction rules:

- Straight 2×3 tunnels.
- Continuous 45-degree grades.
- Straight level-to-grade-to-level transitions.
- Local widening around sharp bends.
- Flat approaches where the cabin and terrain checks require them.

The research widening footprint includes the approaching legs within two rail columns of the corner and a centered 3×3 opening at the corner.

Certain rising elbows require one or two flat approach cells, depending on the consist and occupied seats.

Descending elbows require the verified widened layout and a flat approach.

Do not treat these construction rules as a substitute for checking actual geometry.

Do not automatically excavate or remove terrain to admit a route.

Only enable a bent route for a profile after the required terrain, occupation and passenger clearance checks pass.

Native client acceptance through bends remains required before that configuration is declared production-ready.

## 25. Map loading integration

Reuse `luantorio.maploading`.

The current implementation provides:

```lua
valid_position(pos)
block(pos)
is_ready(pos)
request(owner, positions, ahead)
preload(owner, pos)
acquire(owner, pos)
release(owner, pos)
release_all(owner)
get_statistics(owner)
register_service(callback)
discover(pos)
```

Inspect the actual implementation before modifying it.

Important existing semantics:

- Mapblocks are normalized using floor division.
- Lease references are shared between owners.
- `request` replaces an owner's complete desired lease set.
- The current service cycle runs every 0.25 seconds.
- `is_ready` requires an active mapblock.
- `preload` and `discover` have different request and processing semantics.
- Existing manager budgets also serve Quarry operations.

Do not weaken these contracts.

### Required extension

Add a bounded data-only loading service suitable for railway discovery and movement.

Distinguish:

- Existing data readable.
- Data load requested.
- Data unavailable.
- Mapblock active.
- Mapblock force-activated.

A successful request or completed queue entry does not itself prove that required node data is available.

Recheck actual nodes and reject `ignore`.

Share the existing loading budget fairly between railway work and autonomous mining.

Do not introduce a separate unlimited disk-loading budget.

Release or cancel obsolete requests when a train is removed, stopped permanently or changes route.

## 26. Autonomous operation

Unoccupied freight trains must travel through existing unloaded terrain without nearby players.

Intermediate route mapblocks require readable data, not persistent activation.

Do not force-activate the complete route.

Use existing-only bounded loading.

Never call `emerge_area` or otherwise generate missing terrain during railway operation.

If required terrain is unavailable, hold the train.

Station activation leases may be used later for actual station machinery.

The railway core should provide the necessary integration hooks without implementing production station activation policy.

Verify that Railway activity does not starve Quarry loading requests or leak shared leases.

## 27. Resource ownership

Use one authoritative owner for each resource.

- Train position belongs to the consist.
- Cargo belongs to the individual vehicle.
- Fuel belongs to the locomotive.
- Route reservations belong to route records.
- Passenger assignments belong to the seat registry.
- Visual entities own no resources.

Maintain integer item counts.

Reject negative, nonfinite or overflowing values.

Follow existing ordinary-item restrictions:

- Registered item names.
- Zero wear.
- Empty custom metadata.

Do not convert customized ItemStacks into plain item counts.

Support different registered cargo capacities and storage policies without finalizing production wagon balance.

## 28. Cargo API

Implement validated internal cargo insertion and extraction.

Define exact accepted and remaining count semantics.

Require:

- Stable vehicle identity.
- Correct membership generation.
- Stationary or otherwise explicitly permitted operation state.
- Compatible cargo definition.
- Capacity verification.
- Authorized caller.
- No conflicting pending transaction.

Keep failed transfers at their original owner.

Test mixed item types and partial acceptance.

Reuse the current Storage API when exercising external test integrations:

```lua
luantorio.storage.insert(
    pos, item_name, count, source_pos
)

luantorio.storage.extract(
    pos, item_name, count, target_pos
)

luantorio.storage.extract_any(
    pos, max_count, target_pos
)
```

Preserve current face restrictions and return-value contracts.

The actual production station transaction layer belongs to Task 10.1i.

Do not enable unattended production transfers directly between a wagon and an arbitrary external inventory unless both ownership and interruption handling are covered.

## 29. Propulsion and fuel interface

The core must support registered propulsion models.

A propulsion definition supplies:

- Maximum speeds.
- Acceleration.
- Braking.
- Available energy or fuel.
- Cost calculation for verified movement.
- Resource debit and persistence rules.

Use an experimental integer fuel balance for testing.

Where helpful, reuse the established Ethanol convention:

```text
400 fuel units = 1 L Ethanol
```

Do not reuse handheld-tool tank limits for locomotives.

Do not establish final locomotive consumption or tank size.

Before committing movement, verify the required propulsion resources.

Debit only the actual committed distance.

Keep fractional distance accounting bounded and deterministic.

Avoid free movement through repeated short steps or rounding.

No fuel is consumed for rejected movement.

No movement is credited for fuel that has not been successfully debited.

Fuel exhaustion stops the train, including on a 45-degree grade.

Do not allow uncontrolled downhill rolling.

Powered Rails cannot bypass propulsion accounting.

## 30. Operating states

Use explicit, validated states.

Suggested states:

```text
stopped
preparing
moving
braking
at_station
blocked
recovery
```

Store the specific blockage reason separately.

Suggested reason codes:

```text
missing_rail
invalid_connection
missing_support
obstructed
unavailable_map
validation_budget
route_conflict
out_of_fuel
attachment_lost
passenger_recovery
invalid_definition
ambiguous_transaction
```

Do not encode every reason as a separate movement state.

Expose meaningful status information for future interfaces.

Preserve resources during blocked and recovery states.

## 31. Passenger seat definitions

Implement the generic passenger subsystem using registered test profiles.

Every seat has:

- Stable seat ID.
- Parent vehicle ID.
- Seat origin and orientation.
- Supported player profile.
- Clearance definition.
- Attachment requirements.
- Access policy.

A player may occupy at most one seat.

A seat may hold at most one player.

Validate the live player, current attachment state, vehicle identity, access permission and boarding distance.

Reject boarding while moving.

Reject boarding if an unrelated attachment is present.

The production-core passenger fixture uses longitudinal seating relative to the fixed wagon orientation. Evaluate transverse seating with inherited wagon pitch as a secondary option.

Do not flip seating orientation during reverse travel.

## 32. Native player attachment

Use supported engine attachment methods.

Prefer direct native `set_attach()` to the wagon projection. The full-scale avatar inherits the wagon's pitch and yaw. Use a separate seat projection only if technically necessary. Recalculate the occupied swept envelope from the actual attachment transform and independently revalidate straight 2×3 tunnels, continuous grades, grade transitions and widened curves. Optimize seat position and footrest where needed. Report any remaining geometric limitation before changing drill patterns or switching back to upright seating.

Use the native sitting animation and associated properties for supported Minetest Game models.

The tested seated collision height is 1.00 nodes and eye height is 0.80.

Verify actual live player properties rather than assuming every model matches the research profile.

Use the visible wagon as an orientation-capable, unit-scale attachment parent. Keep seat authority in the logical passenger registry.

The previous billboard parent did not reliably establish the intended avatar yaw.

Do not use repeated player teleportation as ordinary train movement.

Keep an occupied attachment parent alive while its passenger is attached.

Preserve independent camera look controls where supported.

Do not globally change player models, physics, damage or collision behavior.

For unsupported model, pose or attachment changes, hold the train and offer controlled recovery.

## 33. Passenger departure and stopping

Implement core methods for:

- Board.
- Start journey.
- Request stop.
- Request exit.

Production formspecs, schedules and station controls belong to later tasks.

Before departure, verify:

- Passenger assignments.
- Attachment validity.
- Occupied profile acceptance.
- Available route.
- Required propulsion resources.
- Recovery status.

Passenger presence must not duplicate or replace the logical movement engine.

Use the same consist solver for occupied and unoccupied trains.

An occupied train must stop if required attachment or terrain validation becomes unavailable.

## 34. Passenger map loading

Prefer ordinary player-driven map loading during occupied travel.

The research completed matched 16-node/s local journeys without requiring explicit map loads or forced activation.

Use additional bounded data-only preload when actual conditions require it.

Do not assume that server map data readiness guarantees client-rendered terrain readiness.

Do not require a client-side mod for normal railway operation.

If the boarding mapblock is not active, defer creation or use of the attachment parent until the required state is available.

No permanent force-activation of the route is permitted.

## 35. Passenger exit and recovery

Ordinary exit requires a stopped consist and a verified local exit position.

Validate:

- Standing player collision box.
- Suitable support.
- Available terrain.
- Protection and access.
- Environmental hazards.
- Other vehicle and passenger occupancy.

Use surveyed station exit positions where supplied.

Restore the ordinary standing animation and properties after safe exit.

Restore only properties owned by the railway attachment system.

Do not overwrite unrelated changes made by another mod.

If no valid exit exists:

- Hold the train.
- Preserve the passenger claim.
- Provide actionable feedback.
- Permit bounded local recovery or operator assistance.

Do not leave the player indefinitely trapped without a recovery mechanism.

Do not teleport passengers to arbitrary distant positions.

## 36. Passenger interruption policy

Default policy: hold the consist after passenger disconnect or attachment loss.

Persist a recovery ticket containing:

- Player identity.
- Consist identity and generation.
- Route identity and revision.
- Vehicle identity.
- Seat identity.
- Saved track distance.
- Last verified local anchor.

Do not serialize ObjectRefs.

After reconnect or restart:

- Start the train held.
- Treat seats as unoccupied until explicitly reclaimed.
- Validate the exact recovery ticket.
- Require the same player and compatible location.
- Require a valid free seat.
- Require explicit boarding or recovery confirmation.

If authorized dispatch continues without an offline passenger, invalidate the old travel claim.

The returning player must not be automatically attached to a distant train.

Use only a verified bounded recovery near the previous anchor.

Handle death, respawn, external reattachment and removed seat parents.

Preserve cargo and fuel throughout these events.

## 37. Visual projection

Visible vehicles are projections of authoritative consist records.

Create transient visual entities only where needed for observers or passenger attachments.

Use the axle-based transform.

Visual entities must be:

- Non-authoritative.
- Nonpersistent unless a specific engine requirement is demonstrated.
- Free of cargo and fuel ownership.
- Reconstructible.
- Protected against duplication.

Ordinary observation cleanup must not remove occupied seat parents.

Use simplified test assets in this task.

Do not implement final rolling-stock artwork.

Minor overlap between neighboring decorative models is explicitly allowed.

Use visual couplers as representations of logical relationships, not physical constraints.

## 38. Persistence

Store versioned railway records using the existing repository persistence conventions.

Persist:

- ID allocator.
- Routes and revisions.
- Reservations.
- Vehicle identities and definitions.
- Consist membership.
- Logical position.
- Direction.
- Operating state.
- Cargo.
- Fuel.
- Passenger recovery tickets.
- Pending operation records.

Do not persist cosmetic entity state.

Use bounded checkpoint writes.

Suggested initial movement checkpoint interval: five seconds, plus orderly shutdown.

Checkpoint structural and resource mutations at their appropriate transaction boundaries.

Do not serialize every train on every 50 ms scheduler update.

After restart, validate stored definitions, references, membership and reservations before movement.

Restore saved logical positions without offline movement or historical deliveries.

Start interrupted occupied trains in a held recovery state.

Unknown definitions or inconsistent records require quarantine rather than destructive reset.

## 39. Transaction and crash recovery

Do not claim crash-atomicity across independently persisted map, player inventory and ModStorage records.

For changes within the railway store, use coherent guarded records or a bounded transaction journal.

Cover:

- Vehicle creation and removal.
- Coupling and splitting.
- Cargo ownership changes.
- Fuel changes.
- Route assignment.
- Reservation updates.

Identify operations crossing independent persistence domains.

Implement a reusable bounded transfer-intent contract and fault-injection fixtures.

An ambiguous external transfer must hold affected railway resources.

Do not automatically replay an ambiguous delivery.

Do not consider the recovery safe if potentially duplicated resources remain accessible through an unrestricted external inventory.

Production external endpoints must support a compatible lock and reconciliation contract before Task 10.1i enables unattended transfers.

Do not globally lock or rewrite existing Cache and Strongbox behavior for unrelated users.

Document the remaining cross-store crash window and required station integration work.

## 40. Authorization

Reuse current Luantorio authorization and protection conventions.

Validate:

- Actor identity.
- Ownership or explicitly granted access.
- Required interaction privileges.
- Live entity and record identity.
- Applicable node protection.
- Current route revision.
- Operation state.

An autonomous train must not rely on a fabricated player ObjectRef.

Support approved offline-owner operation for freight trains.

Do not let route reservations silently override another player's protection permissions.

Separate nonmutating transit authorization from infrastructure modification rights.

Define conservative integration behavior for unsupported custom protection systems.

No arbitrary rail placement, removal, terrain modification or ownership transfer through the railway core.

## 41. Performance and bounded scheduling

Use a shared, fair railway scheduler.

Bound work in:

- Route discovery.
- Existing-map loading.
- Track validation.
- Environmental sweeps.
- Passenger checks.
- Movement substeps.
- Entity creation.
- Persistence.
- Recovery processing.

Inactive worlds without railway work should incur negligible overhead.

Do not repeatedly scan all world nodes, entities or persisted routes.

Maintain targeted indexes and active work queues.

Cache static geometry computations where safe.

Never use cached terrain acceptance to bypass live obstruction checks.

Measure the effect of removing mandatory decorative inter-vehicle separation checks.

Retain expensive inter-vehicle passenger checks only where required by occupied safety and route-profile acceptance.

## 42. Required verification

Create production-core verification under:

```text
tests/tier2p10/railway_core/
```

Adapt the directory structure to repository conventions.

Cover at least:

### Registration and geometry

- Standard rails and aliases.
- Missing optional Carts dependency.
- Four cardinal directions.
- Horizontal and 45-degree track.
- Route reversal.
- Straight grade transitions.
- Supported widened turns.
- Unsupported and ambiguous junctions.
- Maximum route length.
- Invalid coordinates and malformed definitions.

### Coupling and occupation

- One, four and eight wagons.
- Stationary coupling and splitting.
- Rejection while moving.
- Stable IDs and exact cargo retention.
- No duplicated membership.
- Persistent route exclusivity.
- Stationary detached groups.
- Overlapping independent reservations.
- Permitted decorative overlap without false movement rejection.

### Motion

- Acceleration and service braking.
- Emergency hold.
- Exact endpoint stopping.
- Speed transitions.
- Fuel exhaustion.
- Delayed updates.
- Missing intermediate rails.
- Damage beneath a following wagon.
- Unsupported terrain and map data.
- Safe budget exhaustion.

### Passenger transportation

- One passenger.
- Multiple passengers.
- Mixed consists.
- Native sitting properties.
- Straight 2×3 tunnels.
- Ascent and descent.
- Grade transitions.
- Reverse travel.
- Occupied-seat stability.
- Duplicate seat claims.
- Safe local exit.
- Blocked exits.
- Disconnect and reconnect.
- Stale recovery tickets.
- Death and respawn.
- Lost attachment parent.
- External reattachment.

### Resources and persistence

- Exact cargo insertion and extraction.
- Partial capacity.
- Rejection of customized stacks.
- Fuel conservation.
- Coupling and splitting with resources.
- Orderly restart.
- Cold autonomous route.
- Unknown definitions.
- Conflicting persisted reservations.
- Injected transaction interruption.
- No offline movement credit.

### Maploading and compatibility

- No terrain generation.
- No permanent intermediate leases.
- Cancellation and lease cleanup.
- Concurrent Quarry and Railway loading.
- Negative mapblock coordinates.
- Existing Carts behavior unchanged.
- Existing conveyor, storage, energy, fluid, drilling and Quarry regressions.

## 43. Benchmark matrix

Use representative combinations of:

| Parameter | Values |
|---|---|
| Route rail count | 128, 1,024, 8,192, 16,384 |
| Elevation change | 64, 512, 2,048 |
| Active consists | 1, 5, 10, 25 |
| Vehicles per consist | 1, 2, 5, 9 |
| Reference operating speed | 4, 8 |
| Experimental stress speed | 16, 32, 64 |
| Passengers | 0, 1, 2 and supported larger fixtures |

A complete Cartesian product is unnecessary.

Record a representative and reproducible selection.

Measure:

- Route compilation time.
- Serialized route size.
- Median and p95 scheduler duration.
- Worst observed callback delay.
- Validation query count.
- Map loading calls.
- Forced activation count.
- Effective travel speed.
- Resource conservation.
- Entity count.
- Persistence overhead.
- Passenger overhead.

Compare the relaxed decorative-overlap policy against the previous strict inter-vehicle solver where comparable.

Report whether the simplified policy actually improves performance.

Do not invent a performance improvement.

## 44. Native client verification

Use actual Luanti clients.

At minimum verify:

- Personal test consist.
- Mixed freight and passenger consist.
- Two occupied passenger wagons.
- Horizontal 2×3 tunnel.
- Continuous 45-degree ascent and descent.
- Level-to-grade transitions.
- Reverse movement.
- Boarding and exit.
- Observer departure and entity reconstruction.
- Approved representative bent route.

Use actual clients at 4 and 8 geometric nodes/s and at the experimental 16 geometric nodes/s band.

Record attachment stability, HP, cargo totals, actual speed and visual behavior.

Do not treat prior research results as fresh production-core tests.

Temporary screenshots and other visual evidence may remain outside the repository in disposable test directories. Do not commit unnecessary research captures.

## 45. Documentation

Create:

```text
Task 10.1g.md
docs/architecture/railway.md
tests/tier2p10/railway_core/README.md
```

Update:

- `AGENTS.md`
- `Luantorio Technical Architecture.md`
- `docs/architecture/README.md`
- `docs/architecture/core.md`
- Relevant verification index.
- Project roadmap, if present.

Respect the current modular documentation structure.

Document:

- Actual public API.
- Persistent schemas.
- Track connection rules.
- Route discovery and reservations.
- Movement and braking.
- Geometry layers.
- Visual-overlap policy.
- Passenger lifecycle.
- Resource ownership.
- Maploading integration.
- Recovery limitations.
- Scheduler budgets.
- Reproduction commands.
- Actual test results.

Clearly distinguish implemented production contracts from experimental profiles.

Do not document planned locomotives or stations as already available gameplay features.

## 46. Acceptance criteria

Task 10.1g is complete when:

1. Standard rails are supported without replacement.
2. The authoritative railway core is integrated into the normal Luantorio module.
3. Dedicated routes can be compiled and reserved safely.
4. Logical consists move in both directions.
5. Vehicle identities and cargo survive coupling, splitting and restart.
6. Freight trains can operate without nearby players.
7. Existing intermediate terrain is loaded without permanent route activation.
8. Damaged or unavailable track stops movement safely.
9. Passenger and mixed test consists use the same logical engine.
10. The approved passenger profile passes straight graded 2×3 tunnel verification.
11. Minor decorative overlap does not trigger an unnecessary stop.
12. Passenger safety remains independently enforced.
13. Fuel and cargo accounting conserve resources.
14. Ambiguous operations enter a defined held recovery state.
15. Existing Luantorio subsystems pass relevant regression checks.
16. Experimental rolling stock is not exposed as survival content.
17. Architecture documentation reflects the actual implementation.

Report any unsupported configuration or unexecuted acceptance test explicitly.

Do not mark an unverified native bend, wheel-contact model or remote passenger behavior as successful.

Do not begin Task 10.1h automatically.

## 47. Next task

After acceptance of the railway core, proceed to:

**Task 10.1h: Industrial Rolling Stock**

That task will define production locomotive capabilities, wagon capacities, compact vehicle spacing, final geometry, wheel placement, models, recipes and Ethanol consumption.

The core must allow those decisions without architectural redesign.
