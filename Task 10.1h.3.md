# Luantorio — Task 10.1h.3
## Passenger Minecart & Passenger System Simplification

**Status:** Approved for production implementation.

### 1. Objective

Introduce the production Tier 1 Passenger Minecart and simplify the existing railway passenger subsystem.

The implementation must rely on native Luanti functionality wherever possible.

Passengers are attached players, not additional physical components of the train.

Passenger body geometry must no longer determine whether a train can move.

The player constructing and operating the railway is responsible for providing sufficient passenger clearance.

Implement persistent passenger reservations that allow disconnected players to continue traveling virtually and automatically return to their assigned seats when reconnecting.

### 2. Source of truth

Follow the current repository and `AGENTS.md`.

Read:

- `Luantorio Technical Architecture.md`
- `docs/architecture/README.md`
- `docs/architecture/railway.md`
- `docs/architecture/materials.md`
- `docs/architecture/core.md`
- `docs/architecture/modeling.md`
- `Task 10.1g.md`
- `Task 10.1h.1.md`
- `Task 10.1h.1a.md`
- `Task 10.1h.2.md`
- `api_railway.lua`
- `railway_passengers.lua`
- `railway_geometry.lua`
- `railway_contacts.lua`
- `railway_routes.lua`
- `railway_fuel.lua`
- `minecart.lua`
- `locomotive.lua`
- `api_maploading.lua`
- `crafts.lua`
- `wrench.lua`
- `init.lua`
- Current railway and rolling-stock verification reports.

Use the actual installed Luanti version's Lua API and native attachment implementation.

The current verified baseline is Luanti 5.18.1 with Minetest Game release 38214.

This specification supersedes previous requirements for detailed passenger geometry, stopping trains on passenger disconnect and proximity-based reconnect recovery.

Preserve unrelated railway functionality.

### 3. Preserve the current railway architecture

The railway system has changed since the initial Railway Core specification.

Preserve the currently implemented behavior:

- Rolling stock can be placed without a commissioned route.
- Several routes can share the same rails and endpoints.
- Routes are selected through the locomotive interface.
- Stationary consists can change their assigned routes.
- Route removal preserves parked rolling stock and resources.
- Empty-hand punching pushes eligible stationary rolling stock.
- Wielded wagon items can be placed directly at free terminal couplers.
- Factory Wrench provides coupling and uncoupling.
- Independent trains can pass through each other.
- Moving rolling stock pushes and damages eligible unattached objects through the existing contact service.
- Standard rails remain the track infrastructure.

Do not restore the former exclusive route-reservation system.

Do not require route commissioning before placing a passenger wagon.

### 4. Scope

Implement:

- Production Passenger Minecart.
- Original model, texture and inventory icon.
- Tier 1 crafting recipe.
- Native passenger attachment.
- Passenger control interface.
- Explicit exit while stationary or moving.
- Persistent offline passenger reservations.
- Automatic reconnect restoration.
- Simplified passenger lifecycle and validation.
- Integration with current placement and coupling workflows.
- Passenger access management.
- Verification and documentation.

Do not implement:

- Passenger Minecart T2.
- Railway stations.
- Ticket purchases.
- Passenger transportation fees.
- New locomotive types.
- New route or signaling mechanics.
- Passenger-specific physics.
- Custom suffocation or head-impact damage.
- Detailed passenger collision geometry.
- Independent invisible seat entities.

### 5. Vehicle registration

Register:

```text
luantorio:passenger_minecart
```

English description: Passenger Minecart.

Russian description: Пассажирская вагонетка.

Inventory stack maximum: 1.

| Parameter | Value |
|---|---:|
| Technology tier | 1 |
| Passenger seats | 1 |
| Cargo inventory | None |
| Dropped-item collection | Disabled |
| Propulsion | None |
| FE consumption | 0 |
| Preferred coupling pitch | 1.95 nodes |
| Seat orientation | Longitudinal |
| Passenger visual scale | Native player scale |

Compatible with both production locomotives.

The wagon counts as one ordinary wagon for locomotive limits and fuel consumption.

### 6. Crafting recipe

Use the ordinary 3×3 crafting grid.

| | | |
|---|---|---|
| Iron Plate | Wool | Iron Plate |
| Wood | Industrial Casing | Wood |
| Bronze Bushing | Iron Rod | Bronze Bushing |

Exact proposed registration:

```lua
{
    {
        "luantorio:iron_plate",
        "group:wool",
        "luantorio:iron_plate",
    },
    {
        "group:wood",
        "luantorio:industrial_casing",
        "group:wood",
    },
    {
        "luantorio:bronze_bushing",
        "luantorio:iron_rod",
        "luantorio:bronze_bushing",
    },
}
```

Output: one `luantorio:passenger_minecart`.

Verify actual registered groups and dependencies.

The wagon must be obtainable at Tier 1 without Industrial Steel or MV assembly.

### 7. Production model

Create a compact industrial passenger wagon with four walls and an open top.

Visual requirements:

- Four visible railway wheels.
- Compact metal chassis.
- One longitudinal seat.
- Seat cushion.
- Backrest.
- Footrest.
- Compatible front and rear couplers.
- No roof.
- No doors.
- A rim halfway up the seated stock rider's arms, with enough length to keep both legs inside.

Reuse the production minecart chassis conventions.

The passenger wagon must be visually distinguishable from freight wagons.

Provide original assets and reproducible model generation.

### 8. Geometry

Use the existing minecart dimensions as a starting reference:

```text
Body length: 0.90 nodes
Body width: 0.72 nodes
Body height: 0.50 nodes
Axle spacing: 0.80 nodes
Body offset Y: 0.38 nodes
Wheel offset Y: 0.245 nodes
Preferred pitch: 1.95 nodes
Endpoint reserve: 0.55 nodes
```

Existing minecart coupler positions:

```lua
front_coupler = {x = 0, y = -0.127, z = 0.445}
rear_coupler = {x = 0, y = -0.127, z = -0.445}
```

These are reference values, not mandatory final passenger wagon dimensions.

Choose actual dimensions from the exported model.

Preserve rail-surface alignment and credible wheel contact.

Register seat, backrest and footrest as ordinary physical wagon geometry where required.

Do not treat the passenger's body as part of the wagon's physical envelope.

### 9. Native passenger attachment

Use direct native attachment to the visible wagon projection:

```lua
player:set_attach(parent, "", offset, rotation)
```

Reuse the existing longitudinal seat profile as a starting point:

```lua
origin = {
    x = 0,
    y = -0.325,
    z = -0.20,
}

yaw = 0
profile = "mtg_sit_v1"
```

Adjust the origin to the actual production model.

Preserve:

- Native player size.
- Native sitting pose.
- Wagon yaw inheritance.
- Wagon pitch inheritance.
- Independent player look direction.

Do not create a separate seat entity.

Do not continuously teleport the player to the wagon position.

Use native attachment for movement synchronization.

### 10. Passenger geometry removal

This is a mandatory architecture change.

Remove passenger body geometry from production railway movement validation.

Do not validate:

- Head clearance.
- Arm clearance.
- Leg clearance.
- Torso clearance.
- Camera clearance.
- Passenger-to-passenger intersections.
- Passenger-to-wagon intersections.
- Passenger body sweeps against terrain.
- Offline passenger geometry.

Remove passenger-specific swept hazard envelopes.

Do not include occupied seat information in movement geometry cache keys.

The presence of a passenger must not change the permitted movement envelope of an otherwise identical consist.

Review and simplify:

- `vehicle_shapes()`
- `validate_interval()`
- `profile_key()`
- `geometry.verify()`
- `geometry.verify_profile()`
- Existing geometry callers in `api_railway.lua`.

Remove obsolete passenger geometry code where it is no longer needed.

Do not merely bypass the old expensive code for the new production wagon while leaving it active elsewhere in the production passenger subsystem.

Retain the seat transform and other functionality required for attachment.

### 11. Preserve necessary railway geometry

Do not replace authoritative railway motion with native physical Entity simulation.

Current rolling-stock projections use:

```lua
physical = false
collide_with_objects = false
static_save = false
```

These properties are intentional.

Preserve validation of:

- Track existence.
- Track connectivity.
- Track support.
- Route boundaries.
- Wagon and locomotive body clearance.
- Integrated wheels.
- Physical furniture.
- Coupler geometry.
- Existing terrain obstruction handling.

Continue using native node collision boxes where applicable.

Do not add passenger-dependent validation to these checks.

Do not introduce a second train movement solver.

### 12. Environmental damage policy

A train may enter a low tunnel even when a seated player's head intersects surrounding blocks.

This must not stop or reject the train solely because of passenger geometry.

The route builder is responsible for sufficient passenger clearance.

Use ordinary engine and game behavior for environmental consequences.

Do not introduce custom:

- Suffocation calculations.
- Head collision damage.
- Passenger wall damage.
- Camera obstruction handling.
- Automatic passenger ejection.

Luanti skips ordinary player collision movement while attached. Therefore, visual clipping may occur without necessarily producing damage.

This is acceptable.

### 13. Simplify live attachment checks

The current `audited_mesh()` and `seated()` implementations enforce numerous exact player properties.

Reduce the recurring checks to essential lifecycle invariants:

- The player is connected when expected to be online.
- The player is alive.
- The reserved wagon and seat still exist.
- The correct parent projection exists.
- The player is attached to the expected parent.

Do not continuously enforce:

- Exact player model filename.
- Exact visual scale.
- Exact animation frame.
- Exact eye height.
- Zero eye offsets.
- Absence of bone overrides.
- Exact seated collisionbox.
- Exact attachment offsets and rotations.

Set the required sitting properties once during boarding and restoration.

Changes made by another mod to cosmetic or animation properties must not automatically stop a train.

Preserve foreign attachments and do not overwrite unrelated player properties.

Use the native game player animation API wherever possible.

### 14. Stable passenger reservations

Separate the persistent passenger reservation from the runtime attachment.

The authoritative reservation follows the stable vehicle identity.

Suggested minimal persistent representation:

```lua
{
    player = "PlayerName",
    vehicle = "vehicle_unique_id",
    seat = "main",
}
```

An optional fallback world position may be retained for exceptional recovery.

Do not require the reservation to remain bound to:

- The original consist ID.
- The original consist generation.
- The original route ID.
- The original route revision.
- The original route distance.

Resolve the current consist through the vehicle's stable ID.

Temporary generation checks may still be used to protect live operations.

Do not continuously update persistent passenger coordinates during normal movement.

Determine online presence through the actual connected player ObjectRef.

Use transient runtime state for reconnect processing.

### 15. Seat ownership

A seat may belong to at most one passenger.

A passenger may hold at most one active railway seat reservation.

The seat remains reserved while its passenger is disconnected.

Do not permit another player to board a reserved offline seat.

Do not depend on the presence of a runtime attachment to determine whether a seat is available.

Use the persistent reservation as the authority.

Maintain a bounded runtime seat lookup if needed, rather than repeatedly scanning all passenger reservations for every operation.

### 16. Normal boarding

Right-clicking an available passenger wagon boards the player.

Use the existing `luantorio.railway.board()` entry point or its simplified equivalent.

Require:

- Connected living player.
- Existing wagon and seat.
- Stationary consist.
- Interaction proximity.
- Applicable access permission.
- Available seat.
- No conflicting foreign attachment.
- Valid parent projection.

Allow new boarding on both unassigned and routed consists.

Do not perform passenger body or camera clearance checks.

Do not reject boarding solely because the player's visual mesh differs from the original audited MTG mesh.

Native sitting animation compatibility should be handled gracefully.

For an existing offline reservation, reconnect restoration must also work if the wagon has subsequently become unassigned.

### 17. Passenger controls

Use the native `get_player_control()` API.

Approved controls:

| Control | Action |
|---|---|
| Right-click the occupied wagon from its seat | Open passenger menu |
| Aux1 alone | Open passenger menu |
| Aux1 + Jump for 0.5 seconds | Exit wagon |
| Sneak alone | No railway exit |
| Jump alone | No railway exit |
| Exit button | Exit wagon |

Default Aux1 and Jump bindings are commonly E and Space.

Refer to the control names rather than assuming fixed keyboard bindings.

Recognize the exit combination only for currently attached railway passengers.

Open the Aux1 menu on release, provided Aux1 was not used as part of the exit combination.

After an exit attempt, require release before another keyboard-triggered attempt.

Do not repeatedly issue exit operations while the keys remain pressed.

Do not add a separate global input scheduler per passenger.

### 18. Passenger menu

Provide a compact passenger formspec.

Display:

- Passenger Minecart.
- Current locomotive type, if present.
- Current route or unassigned state.
- Destination.
- Train movement state.
- Current speed.
- Fuel information where appropriate.
- Exit action.

For the consist owner, provide:

```text
Start
Stop
Reverse
Exit
```

Start, Stop and Reverse must reuse existing railway operations and conditions.

Do not create a second locomotive control mechanism.

For non-owner passengers, provide read-only travel information and the Exit action.

The interface must be accessible without pointing at the passenger's own wagon.

Do not require continuous live formspec reconstruction.

Use a simple refresh mechanism where necessary.

### 19. Fallback commands

Provide:

```text
/train
/rail_exit
```

`/train` opens the passenger menu for the caller's own valid railway seat.

`/rail_exit` requests exit for the caller's own reservation or applicable local recovery state.

These commands must not accept arbitrary target player names or vehicle IDs.

They must not allow remote train control.

Check for command conflicts in the installed environment.

### 20. Exit while moving

Remove the current stationary-only restriction from voluntary passenger exit.

Allow exit at any approved locomotive speed.

A successful voluntary exit:

- Releases the passenger's seat reservation.
- Restores ordinary player state.
- Detaches the player using the native API.
- Places the player at a suitable nearby position.
- Leaves the train's dispatch unchanged.

The train must not stop solely because a passenger voluntarily exits.

The owner may also exit a moving train and allow it to continue autonomously.

Do not add artificial jump damage or temporary invulnerability.

### 21. Simplified exit position search

Replace the extensive current exit search with a small set of approximately four to eight nearby candidate positions.

Prefer positions beside the wagon and away from its longitudinal track direction.

Use the actual current wagon transform.

Calculate positions from the actual standing collisionbox of the player.

Use native `core.get_node_boxes("collision_box", pos)` for nearby solid node boxes.

Perform a simple standing-box overlap check.

Preserve applicable protection rules.

Reject candidates with unavailable map data.

The mandatory geometric condition is that the player is not deliberately placed inside solid terrain.

Use a short local obstruction check where necessary to prevent an exit position on the opposite side of a solid wall.

Do not require:

- A guaranteed safe landing platform.
- Four-point ground support.
- Detailed limb geometry.
- Collision prediction for every nearby train.
- Full consist sweep validation.
- Guaranteed protection from fall damage.
- Guaranteed protection from subsequent train impacts.
- Rejection solely because an area contains environmental hazards.

After detachment, ordinary Luanti physics applies.

If no valid local exit position exists, keep the player attached and display a concise reason.

Do not automatically stop the train.

### 22. Exit state restoration

Use native:

```lua
player:set_detach()
player:set_pos(exit_position)
```

Restore the properties changed by railway boarding.

Use the existing conditional restoration approach to avoid overwriting properties subsequently changed by another mod.

Clear the appropriate `player_api.player_attached` state only when owned by the railway subsystem.

Restore the ordinary standing animation and collision state.

Preserve unrelated eye offsets, physics overrides and other mod-owned changes.

Revalidate the live reservation and attachment before completing exit.

Do not clear the reservation on a rejected exit.

### 23. Disconnect behavior

A normal player disconnect must no longer stop the train.

On disconnect:

- Release the runtime attachment and runtime ObjectRef references.
- Close passenger formspecs.
- Clear transient input state.
- Preserve the persistent seat reservation.
- Leave the current train movement and dispatch unchanged.

The passenger continues traveling virtually.

Do not create an offline player entity.

Do not keep wagon projections active solely because they contain an offline reservation.

Do not force-load mapblocks for offline passengers.

Do not validate offline passenger geometry.

The train consumes fuel normally for actual committed movement.

### 24. Offline passenger compatibility with structural operations

Offline seat reservations follow the stable passenger wagon.

Allow otherwise valid operations involving offline passengers:

- Coupling.
- Uncoupling.
- Direction reversal.
- Route assignment.
- Route replacement.
- Route removal.
- Parking an unassigned wagon.

Preserve the seat reservation on the same vehicle after these operations.

Do not invalidate a reservation solely because consist membership or route identity changed.

Keep the existing restrictions on structural changes with actively attached or restoring passengers unless the operation is already safely supported.

Do not expand the task into unrestricted restructuring of occupied online trains.

### 25. Vehicle retrieval

Do not allow retrieval of a passenger wagon while its seat is reserved.

This applies to both online and offline reservations.

Otherwise, reuse the existing isolated, stationary vehicle removal workflow.

Require the normal owner authorization and inventory capacity.

Return exactly one ordinary Passenger Minecart item.

Do not serialize passenger reservations into inventory items.

### 26. Automatic reconnect restoration

Register a bounded reconnect workflow through `core.register_on_joinplayer()`.

When the player reconnects:

1. Look up their persistent passenger reservation.
2. Locate the wagon by its stable vehicle ID.
3. Resolve its current consist and path.
4. Calculate its current position and seat transform.
5. Temporarily pause the consist if it is moving.
6. Ensure the required existing map data is available.
7. Move the player to the wagon's current location.
8. Wait for the required mapblock to become active.
9. Reconstruct the ordinary wagon projection.
10. Restore native attachment and sitting animation.
11. Resume the interrupted dispatch when appropriate.

The original logout position must not limit restoration.

The original route, consist and route distance must not limit restoration.

The wagon may have traveled thousands of nodes.

The wagon may now belong to another consist or be parked without an assigned route.

Do not perform passenger geometry validation during this process.

### 27. Temporary restoration pause

Use a lightweight pause integrated with the authoritative railway scheduler.

Preserve the pre-pause dispatch state and destination.

Do not implement a separate movement controller.

While restoration is pending:

- The consist remains stationary.
- No movement fuel is consumed.
- No delayed movement debt accumulates.
- Repeated reconnect requests do not create duplicate dispatches.

After successful restoration, resume only if the consist was previously executing a valid dispatch.

Do not start a train that was already stationary before restoration.

Respect explicit Stop requests, changed route conditions, resource conflicts and other invalidating events.

An owner command that cancels the dispatch must also cancel the pending automatic resume.

Do not fabricate an online owner ObjectRef.

Reuse the existing internal offline-dispatch authorization and movement mechanisms.

### 28. Mapblock loading

Prefer ordinary map activation caused by the reconnecting player's presence.

Reuse the existing Maploading API for bounded existing-data requests.

Distinguish:

```text
Map data available
Mapblock active
Vehicle projection available
```

These are different conditions.

Use native `core.compare_block_status()` for activation checks.

If ordinary activation is insufficient, permit a narrowly scoped temporary activation lease through the existing Maploading API.

Do not create new terrain for passenger restoration.

Do not activate the complete train route.

Release temporary requests and leases after completion, cancellation or failure.

Offline passenger reservations must not themselves keep mapblocks active.

### 29. Reconnect transition state

During the short interval before attachment, prevent the player from moving or falling away from the restoration position.

Use the simplest suitable native mechanism.

If temporary physics overrides are required:

- Modify only necessary fields.
- Save the previous values.
- Restore them after completion or cancellation.
- Do not overwrite unrelated changes made by other mods.

Do not introduce an invisible permanent transport entity.

Do not continuously teleport the player during ordinary travel.

Revalidate the current player session, reservation and vehicle identity when deferred callbacks execute.

### 30. Restoration failures

Reconnect processing must be bounded and cancellable.

Do not leave a train indefinitely paused because a player failed to restore.

Handle:

- Player disconnecting again during restoration.
- Missing vehicle definition.
- Missing vehicle record.
- Unavailable map data.
- Failed projection creation.
- Failed native attachment.
- Foreign attachment.
- Concurrent reconnects into the same consist.
- Server shutdown during restoration.

Use one coherent restoration pause per affected consist.

Retain the reservation when a temporary failure can be retried.

For permanent failure, use a bounded recovery workflow based on available verified wagon or fallback position information.

Never blindly teleport the player to an invalid stored coordinate.

Restore temporary player restrictions on every termination path.

Do not force the entire consist into permanent recovery solely because of an offline passenger.

### 31. Unexpected attachment loss

Distinguish voluntary exit, normal disconnect and unexpected attachment loss.

Normal disconnect and voluntary exit do not stop the train.

Unexpected loss of attachment by a connected living passenger may use the existing recovery stop.

Do not detach a player from a foreign mod's attachment.

Do not treat a changed animation, visual scale or eye offset as attachment loss.

Death releases the seat reservation.

Preserve ordinary game death and respawn behavior.

### 32. Passenger access

Reuse the existing:

```lua
luantorio.railway.set_rider_access(...)
```

Provide a simple Passenger Access section for the consist owner.

Allow the owner to grant or revoke boarding permission for named players.

Do not introduce ticket items or a new permissions framework.

Passenger permission must not grant:

- Locomotive control.
- Fuel access.
- Cargo access.
- Coupling access.
- Route editing.
- Vehicle removal.

Revoking access prevents future boarding.

Do not silently invalidate an already reserved offline seat merely because a permission list changed.

Preserve an explicit owner-managed abandonment or recovery operation for exceptional cases.

### 33. Contact behavior

Preserve the current `railway_contacts.lua` behavior.

Independent trains continue passing through each other.

Attached passengers remain excluded from ordinary rolling-stock contact damage.

After exit, the player becomes an ordinary unattached participant.

Do not introduce special immunity for a recently disembarked passenger.

Do not add collision checks between the bodies of passengers traveling in different trains.

Keep the existing contact-service threshold, damage coefficients and protection behavior unchanged.

### 34. Shared placement and coupling

Reuse the current minecart placement and projection interaction infrastructure.

Generalize shared wagon registration where necessary.

Support:

- Placement on a supported rail without a commissioned route.
- Empty-hand pushing of an unoccupied wagon.
- Direct placement at a free terminal coupler.
- Factory Wrench coupling and uncoupling.
- Route assignment through the locomotive.
- Isolated empty wagon retrieval.

Preserve existing centers during coupled placement.

Do not duplicate the freight minecart placement transaction implementation.

Use the existing guarded player inventory exchange service.

### 35. Locomotive compatibility

Preserve:

```text
Coal Locomotive: maximum 4 wagons
Biofuel Locomotive: maximum 8 wagons
```

Mixed freight and passenger consists are supported.

A passenger wagon consumes the same approved per-wagon propulsion cost as a freight wagon.

Fuel cost must not depend on whether a passenger is:

- Present.
- Absent.
- Connected.
- Disconnected.
- Restoring.

Do not change locomotive speeds, acceleration, braking or fuel coefficients.

### 36. Persistence

Keep passenger reservations in the authoritative railway store.

Do not introduce a second independent persistent passenger database.

Preserve stable vehicle identities.

Validate reservation ownership and seat uniqueness after loading.

Adapt existing ticket records to the simplified vehicle-and-seat identity model where safely possible.

Do not silently discard existing passenger reservations.

After server restart, a saved passenger reservation without a live attachment is treated as an offline reservation awaiting reconnect.

Do not require physical wagon projections during store reconstruction.

The railway may resume otherwise valid saved dispatches without waiting for offline passengers.

No movement occurs while the server is stopped.

### 37. Code simplification requirements

This task must remove unnecessary production passenger complexity rather than add another layer on top of it.

Remove obsolete code associated with:

- Detailed passenger mesh auditing.
- Per-limb swept collision volumes.
- Passenger-dependent movement clearance.
- Passenger-specific geometry caching.
- Repeated exact cosmetic-property validation.
- Mandatory stopping on normal disconnect.
- Mandatory proximity to the original logout position.
- Extensive exit platform certification.

Preserve shared geometry operations used by actual rolling-stock bodies.

Preserve necessary ownership, persistence and recovery invariants.

Report which subsystems and functions were simplified or removed.

A reduction in passenger-specific code and computational work is desirable, but do not optimize by weakening resource ownership or corrupting persistence.

### 38. Functional verification

Test:

- Exact recipe and Tier 1 reachability.
- Production wagon placement.
- Coupling to both locomotive types.
- Mixed freight and passenger consists.
- Normal boarding.
- Reserved seat rejection.
- Passenger access grants.
- Unauthorized train control rejection.
- Native sitting pose.
- Independent camera control.
- Forward and reverse travel.
- Owner controls from the passenger menu.
- Aux1 menu interaction.
- Exit combination timing.
- No exit from individual Sneak or Jump presses.
- Fallback commands.
- Empty wagon retrieval.
- Rejection of retrieval with a reserved seat.

Use actual survival interactions where practical.

### 39. Simplified geometry verification

Verify the actual passenger wagon body on:

- Horizontal rails.
- Continuous 45-degree ascent.
- Continuous 45-degree descent.
- Grade transitions.
- Straight 2×3 tunnels.
- Supported widened bends.
- All relevant orientations.

Verify that the passenger inherits wagon pitch and yaw.

Construct a controlled low-clearance tunnel where:

- The train's physical body fits.
- The seated player's body intersects surrounding terrain.

Confirm that the train does not stop or reject movement because of passenger geometry.

Record actual native engine consequences without requiring either damage or damage immunity.

Do not restore the old passenger clearance validator to make this fixture pass.

### 40. Moving exit verification

Test native passenger exit:

- While stationary.
- At approximately 2 nodes/s.
- At approximately 4 nodes/s.
- At approximately 8 nodes/s.
- In both travel directions.
- On ascent and descent.
- Beside an open platform.
- In a narrow tunnel.
- Near another moving wagon.
- With no available valid exit position.

Verify ordinary player physics after detachment.

Verify that a successful voluntary exit does not stop the train.

Verify that an unsuccessful exit preserves the reservation and attachment.

Do not require a harmless landing in deliberately hazardous exit scenarios.

### 41. Offline transport verification

Use actual connected clients.

Test:

1. Board the production passenger wagon.
2. Start the train.
3. Disconnect the passenger.
4. Allow the train to continue.
5. Verify the reservation remains occupied.
6. Reconnect after substantial travel.
7. Automatically restore the same seat.
8. Resume the interrupted dispatch.

Include:

- Remote underground destinations.
- Cold intermediate mapblocks.
- A train that arrives before reconnect.
- A train still moving at reconnect.
- Offline owner.
- Multiple offline passengers.
- Concurrent reconnects.
- Another player attempting to occupy an offline seat.
- Offline wagon coupling and uncoupling.
- Route reassignment.
- Route removal.
- Restoration into an unassigned wagon.

Verify that no stale logout-distance restriction remains.

### 42. Restart and fault verification

Test:

- Orderly server restart with saved passenger reservations.
- Continued dispatch before passenger reconnect.
- Reconnect into the same stable vehicle.
- Disconnect during restoration.
- Failed map activation.
- Failed projection creation.
- Temporary restoration timeout.
- Explicit Stop during restoration.
- Unexpected native attachment loss.
- Foreign attachment.
- Death and respawn.

Verify restoration of temporary player properties.

Verify cleanup of activation leases and pending requests.

Verify that a previously stationary train is not started accidentally.

Report abrupt-process-termination limitations separately.

### 43. Shared-track verification

Use two production passenger consists on a shared track.

Verify:

- Opposing movement.
- Overlapping train projections.
- No new collision-based train blocking.
- No ordinary railway contact damage to attached passengers.
- Existing contact behavior for unattached players.

Do not introduce signaling or collision avoidance in this task.

### 44. Performance verification

Compare representative passenger-train movement with the previous implementation.

Record:

- Geometry work.
- Railway scheduler callback time.
- Runtime attachment checks.
- Projection counts.
- Map data loading.
- Temporary restoration activation leases.

Use equivalent layouts and movement profiles where possible.

Demonstrate that passenger geometry no longer contributes to movement validation.

Do not claim a particular performance improvement unless measured.

Do not perform a broad speculative optimization of unrelated railway components.

### 45. Regression requirements

Run relevant existing verification suites for:

- Railway core.
- Shared tracks.
- Unassigned rolling stock.
- Route commissioning.
- Route selection and removal.
- Coal Locomotive.
- Biofuel Locomotive.
- Minecart T1 and T2.
- Native cargo inventory.
- Dropped-item collection.
- Coupling and consist limits.
- Fuel accounting.
- Maploading.
- Railway contact handling.

Update obsolete passenger tests to match the newly approved behavior.

Do not preserve old assertions that require passenger geometry rejection or train stopping on normal disconnect.

Retain tests for unrelated railway invariants.

### 46. Documentation

Create:

```text
Task 10.1h.3.md
tests/tier2p10/passenger_minecart/README.md
```

Add original model sources and reproducible asset generation commands.

Update:

- `AGENTS.md`
- `docs/architecture/railway.md`
- `docs/architecture/materials.md`
- `docs/architecture/core.md`
- Architecture and verification indexes.
- Relevant roadmap entries.

Explicitly document:

- Removal of passenger movement geometry.
- Responsibility of the route builder for passenger clearance.
- Native attachment behavior.
- Persistent offline reservations.
- Reconnect pause and automatic restoration.
- Exit while moving.
- Passenger access rules.
- Remaining limitations.

Mark earlier passenger geometry requirements as superseded.

Keep historical verification reports distinguishable from current production requirements.

### 47. Acceptance criteria

Task 10.1h.3 is complete when:

1. A production Tier 1 Passenger Minecart is available.
2. It supports one directly attached native passenger.
3. It integrates with current rolling-stock placement and coupling.
4. Passenger geometry does not restrict train movement.
5. Detailed passenger property auditing is removed from recurring production checks.
6. The player can operate their own train from the passenger menu.
7. Deliberate exit is possible while moving.
8. Exit checks remain local and simple.
9. Normal disconnect does not stop the train.
10. Offline reservations remain occupied.
11. Reservations follow stable wagon identities.
12. Reconnect automatically restores the reserved seat regardless of distance traveled.
13. Temporary restoration pauses preserve and correctly resume dispatch.
14. Restoration does not invoke passenger geometry validation.
15. Temporary loading and player restrictions are cleaned up.
16. Current shared-route and contact behavior is preserved.
17. Existing freight and fuel behavior remains unchanged.
18. Relevant regression tests pass.
19. Documentation describes the simplified implementation accurately.

Report unresolved blockers, unexecuted tests and remaining limitations.

Do not fabricate verification results.

Do not automatically begin the next task.

### 48. Next task

After acceptance:

**Task 10.1h.4 — Rolling Stock Integration**

Review the completed production rolling stock, shared interaction workflows and remaining integration issues before implementing railway stations.

If no substantial implementation work remains, reduce this stage to focused integration and acceptance testing.
