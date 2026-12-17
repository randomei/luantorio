# Luantorio — Task 10.1i.2
## Timetable System & Automatic Dispatch

**Status.** Implemented. [Architecture and API](docs/architecture/railway.md#timetables-and-automatic-dispatch) · [Verification and coverage limits](tests/tier2p10/railway_timetables/README.md)

### 1. Objective

Implement reusable named railway timetables based on ordered station selections.

Players must be able to configure a train once and let it automatically travel between stations, stop, receive station services, wait for departure conditions, reverse when necessary and continue its timetable.

Reuse the existing railway movement solver, route compiler, station registry and refueling infrastructure.

Do not introduce new production nodes or electrical requirements.

### 2. Source of truth

Follow the current repository and `AGENTS.md`.

Read:

- `ROADMAP.md`
- `Luantorio Technical Architecture.md`
- `docs/architecture/README.md`
- `docs/architecture/railway.md`
- `docs/architecture/core.md`
- `docs/architecture/storage.md`
- `Task 10.1i.1.md`
- `Task 10.1h.3.md`
- `api_railway.lua`
- `railway_routes.lua`
- `railway_stations.lua`
- `railway_station_t1.lua`
- `railway_station_ui.lua`
- `railway_passengers.lua`
- `railway_geometry.lua`
- `railway_fuel.lua`
- `locomotive.lua`
- `minecart.lua`
- `api_maploading.lua`
- Relevant railway verification reports.

The current Station T1 implementation is the production baseline.

Prefer actual implementation over obsolete historical requirements.

### 3. Preserve existing functionality

Preserve:

- Unassigned rolling-stock placement.
- Local powered travel.
- Manual route commissioning with Factory Wrench.
- Shared and overlapping railway paths.
- Existing route assignment.
- Numeric railway destinations.
- Fuel accounting.
- Native passenger attachment.
- Offline passenger reservations and restoration.
- Moving passenger exit.
- Freight ItemStack inventories.
- Station T1 automatic association and refueling.
- Existing train contact behavior.
- Existing protection and recovery mechanisms.

Do not introduce train collision avoidance or signal blocks.

Do not reintroduce passenger geometry validation.

### 4. Architecture

Keep these concepts distinct:

| Entity | Responsibility |
|---|---|
| Physical track | Actual registered railway nodes |
| Track path | Compiled ordered rail positions and distances |
| Station | Named physical service point |
| Timetable | Ordered station references and departure conditions |
| Timetable execution | A particular consist's progress through a timetable |
| Dispatch | Current movement toward a legal stopping coordinate |

A timetable does not own train position, fuel, cargo or passengers.

A timetable is not a second movement solver.

The authoritative railway core continues to own all consist motion and vehicle resources.

### 5. Scope

Implement:

- Persistent timetable registry.
- Named timetable editor.
- Ordered station selection.
- Bounded station-based path compilation.
- Timetable assignment to consists.
- Automatic station-to-station dispatch.
- Intermediate station stops.
- Automatic direction reversal.
- Single Journey mode.
- Repeat Timetable mode.
- Shuttle mode.
- Per-stop departure conditions.
- Integration with existing station service claims.
- Owner controls for starting, pausing and resuming automatic operation.
- Offline execution and restart restoration.
- Documentation and ROADMAP updates.

Do not implement:

- Minecart Loader.
- Minecart Unloader.
- Station T2.
- Railway switches.
- Physical closed-loop tracks.
- Automatic alternate-path routing.
- Signals.
- Train collision avoidance.

### 6. Timetable registry

Store reusable timetables in the authoritative railway checkpoint.

A timetable should have:

```lua
{
    id = "stable_timetable_id",
    owner = "PlayerName",
    name = "Industrial Supply",
    revision = 1,
    mode = "shuttle",
    stops = {
        {
            station = "station_id_A",
            condition = {kind = "full_cargo"},
        },
        {
            station = "station_id_B",
            condition = {
                kind = "refuel",
                target = 100,
            },
        },
        {
            station = "station_id_C",
            condition = {kind = "empty_cargo"},
        },
    },
}
```

This representation is illustrative. Adapt it to current project conventions.

Use the existing railway identity allocator.

Station references must use stable station IDs, never display names alone.

Keep compiled path references and topology revision information sufficient to detect stale plans.

Return detached snapshots from public queries.

Do not expose mutable authoritative tables.

### 7. Timetable limits

Use the following initial limits:

| Parameter | Limit |
|---|---:|
| Minimum timetable entries | 2 |
| Maximum timetable entries | 16 |
| Default timed wait | 10 seconds |
| Maximum timed wait | 3600 seconds |
| Active timetable assignments per consist | 1 |

Require at least two distinct stations.

Allow repeated nonconsecutive station references.

Reject consecutive duplicate entries rather than creating zero-distance repeated dispatches.

Apply bounded registry, compilation and execution limits consistent with existing railway budgets.

Document the actual chosen global and per-owner registry limits.

### 8. Timetable ownership

A timetable belongs to its creator.

Only its authorized owner may:

- Create it.
- Rename it.
- Edit it.
- Compile it.
- Delete it.
- Assign it to an owned consist.

For this initial implementation, select stations belonging to the same owner.

Preserve applicable `interact` privilege and protection checks.

Do not extend this task into cross-owner station sharing.

Several owned trains may use the same timetable simultaneously.

Each train maintains its own execution progress.

### 9. Timetable editor

Provide a native formspec accessible through the locomotive's existing Route interface.

Also provide access to the owner's timetable management interface from Railway Station T1.

The editor must support:

- Creating a timetable.
- Selecting an existing timetable.
- Renaming.
- Adding stations.
- Removing stops.
- Moving stops up or down.
- Selecting operating mode.
- Configuring each departure condition.
- Compiling or refreshing the physical path.
- Saving.
- Deleting.

Use the existing station registry queries.

Show station names, coordinates and connection states.

Distinguish stations with identical names.

Do not require the player to physically visit every station while editing.

Unavailable station map data must be distinguished from confirmed deletion.

Use bounded existing-data loading during validation.

### 10. Formspec integrity

Use native formspec controls.

Escape station names and timetable names with the existing engine conventions.

Bind formspec actions to the correct player, session, timetable ID and revision.

Reject stale submissions and unauthorized mutations.

Do not interpret a submitted display string as a station identity.

Do not let a client submit arbitrary privileged railway dispatch parameters.

Maintain English and Russian translations.

### 11. Operating modes

Implement the following three modes.

#### Single Journey

```text
A → B → C → D → Finished
```

Visit each entry once.

After the final station's departure condition is satisfied, complete execution and remain parked.

Do not dispatch another journey automatically.

#### Repeat Timetable

```text
A → B → C → D → A → B → ...
```

After the final entry, return to the first entry.

Pass intermediate stations unless they are the next scheduled stop.

This mode does not require a physical closed-loop railway.

Reverse on the existing track when necessary.

#### Shuttle

```text
A → B → C → D → C → B → A → ...
```

Traverse the timetable forward and backward.

Do not visit the terminal entries twice consecutively.

With two stations, Shuttle and Repeat produce equivalent visiting sequences.

### 12. Station order

The timetable order does not need to match the physical order of stations along the track.

For example, the physical order may be:

```text
A — B — C — D
```

A valid timetable may be:

```text
A → C → B → D
```

Select the appropriate movement direction before each departure.

Do not turn the locomotive model around.

Use the existing direction reversal semantics.

Preserve fixed vehicle identities, orientation, cargo, fuel and passenger reservations.

### 13. Physical path compilation

Compile the supported railway path containing all selected station markers.

Reuse `railway_routes.lua` and its bounded discovery, validation and reservation mechanisms.

Do not perform an unbounded world scan.

The first and last entries in a timetable are not necessarily the physical extremes of its required track path.

For example:

```text
Physical order: A — B — C — D
Timetable: B → A → D → C
```

Compiling only between B and C is incorrect.

Determine the physical extreme markers of the selected stations through bounded connected-track discovery.

All selected markers must belong to one supported nonbranching track chain.

Reuse or extend the existing route compiler as necessary.

Do not duplicate the track interpretation algorithm.

Reject disconnected tracks, ambiguous junctions, unsupported loops and invalid station positions.

Preserve the current physical route length and scheduler budgets.

### 14. Compilation lifecycle

Timetable compilation may require existing mapblock loading.

Use the existing asynchronous railway job mechanism or a small compatible extension.

Requirements:

- Bounded work per scheduler pass.
- Cancellable compilation.
- Progress and failure information in the UI.
- No terrain generation.
- No complete-route activation.
- Cleanup of temporary data requests.
- Revalidation of station identities and revisions before publication.

A failed compilation must not destroy a previously valid compiled path or any train resources.

Do not publish an executable timetable with only part of its required station path resolved.

Distinguish a saved draft from a compiled executable timetable.

### 15. Compiled path ownership

Several trains assigned to one timetable should share its compiled path.

Do not compile a separate identical full path for every train.

Manual routes and timetable paths may overlap.

Track sharing must not imply exclusive movement reservations.

Maintain references to compiled paths and prevent accidental deletion while required by an executing timetable.

Handle path cleanup when a timetable is deleted or recompiled.

Do not delete an independently commissioned manual route merely because a timetable no longer uses it.

Respect existing route record and position budgets.

### 16. Timetable assignment

Add timetable selection to the existing locomotive Route interface.

Keep three distinct operation modes:

```text
Local Travel
Manual Route
Automatic Timetable
```

Assignment requires a stationary compatible consist.

Reuse the existing route rebasing and alignment mechanisms.

Verify that the entire consist fits on the compiled path.

Do not teleport a train from an unrelated railway section.

If assignment is impossible because the train is outside the compiled path, display a clear reason and allow the owner to reposition it manually.

Preserve passenger restrictions on structural route changes.

Do not silently remove or relocate attached passengers.

### 17. Train-specific execution state

Each assigned consist owns its own timetable execution state.

Persist sufficient information to restore:

- Assigned timetable ID.
- Timetable revision.
- Current stop index.
- Shuttle traversal direction.
- Execution phase.
- Automatic execution enabled or paused.
- Current expected station.
- Remaining timed wait, where applicable.

Illustrative phases:

```text
assigned
traveling
waiting_for_station
servicing
waiting_for_condition
paused
completed
blocked
recovery
```

These are timetable phases, not replacements for the existing railway movement states.

Do not persist native ObjectRefs or runtime station claim objects.

Do not introduce independent duplicate authoritative dispatch state.

### 18. Starting a timetable

Starting an assigned timetable initially targets its first entry.

If the consist is already validly docked at the first station, adopt that arrival and begin servicing without unnecessary movement.

Do not skip the first entry automatically.

Do not accept an arbitrary stationary position as an arrival.

If an initial docking claim must be established, require exact verified station alignment and the same ownership, placement and protection checks as an ordinary arrival.

If the train starts elsewhere on the compatible compiled path, travel to the first station.

The initial dispatch direction may differ from the locomotive's facing direction.

### 19. Station stopping coordinates

Reuse the current station stopping calculation implemented in `railway_stations.lua`.

The station marker identifies the stopping boundary of the leading end of the arriving consist.

Given station marker coordinate `s`:

```text
Positive approach: s - right_extent
Negative approach: s + left_extent
```

Use the actual current consist extents.

Do not assume the locomotive is always the leading vehicle.

Do not use wagon count alone to approximate stopping coordinates.

Do not snap or teleport the consist to a station.

Reuse the existing numeric departure destination and braking solver.

### 20. Direction and short-leg validation

Before departure, calculate the target station coordinate for the intended approach direction.

The destination must:

- Be inside the legal consist interval.
- Be reachable on the compiled path.
- Lie strictly ahead in the chosen movement direction.
- Preserve the complete consist's valid geometry.

Do not silently accept a target behind the train's reference coordinate.

A timetable that is feasible for a lone locomotive may be infeasible for a longer consist.

Validate required timetable transitions for the actual assigned consist, including return transitions and shuttle reversal.

Detect insufficient station spacing and incompatible stopping geometry.

Reject an impossible leg with an understandable reason.

Do not introduce automatic shunting, artificial relocation or additional routing complexity to resolve it.

### 21. Automatic dispatch integration

Refactor the existing dispatch implementation only where necessary to support authorized internal timetable operations.

Reuse the existing:

```lua
luantorio.railway.request_departure(...)
luantorio.railway.request_reverse(...)
luantorio.railway.request_stop(...)
```

The public player-facing functions must retain their authorization requirements.

Provide narrowly scoped trusted internal operations for automatic execution.

Do not fabricate PlayerRefs.

An automatic departure must verify:

- Current timetable execution identity.
- Timetable revision.
- Consist identity and generation.
- Route identity and revision.
- Expected destination station.
- Station placement identity.
- Owner privileges.
- Applicable protection.
- Existing railway resource and recovery guards.

Use the same fuel, speed, braking and terrain rules as manual dispatch.

### 22. Arrival detection

Use the authoritative railway arrival event and existing station arrival records.

Do not treat proximity to a station as arrival.

A timetable stop is reached only when the consist:

- Completes the expected dispatch.
- Is stationary.
- Has the expected stopping coordinate.
- References the expected station.
- Has a valid route and station placement.

Do not advance the timetable when the train stops because of:

- Obstructed track.
- Fuel exhaustion.
- Manual Stop.
- Passenger restoration.
- Resource conflict.
- Unavailable map data.
- Invalid station identity.

A temporary passenger restoration pause is not a station arrival.

### 23. Station service integration

Reuse the existing station service queue and claims.

A station services one consist at a time.

A consist may hold one station service claim at a time.

Several trains may approach the same station.

Waiting trains must not receive fuel or begin their station departure-condition processing before acquiring valid service ownership.

Station exclusivity remains a resource-service rule, not a physical track reservation.

Use a verified service status for readiness checks.

Do not infer ownership solely from a saved station arrival record.

### 24. Departure conditions

Support one selected departure condition per timetable entry.

Initial condition types:

| Condition | Behavior |
|---|---|
| Wait for time | Remain serviced for the configured duration |
| Full cargo | Wait until freight inventories are full |
| Empty cargo | Wait until freight inventories are empty |
| Refuel | Wait until the configured fuel target is met |
| Manual departure | Wait for an authorized explicit departure action |

Do not add arbitrary condition scripting, nested Boolean expressions or complex scheduling rules in this task.

The architecture should permit future additional condition types without rewriting timetable execution.

### 25. Timed wait

Use integer seconds from 0 to 3600.

Default: 10 seconds.

Start the timer only after successful arrival and acquisition of the station service claim.

Count eligible live server time.

Suspend the countdown while station service is unavailable or timetable execution is paused.

Do not count time while the server is stopped.

Do not accumulate unlimited elapsed-time debt after scheduler delays.

A zero-second wait may depart after valid service acquisition, but must not cause an unbounded loop of immediate transitions.

Perform at most a bounded number of execution transitions per scheduler pass.

### 26. Full cargo condition

Inspect the existing authoritative freight inventories.

Ignore locomotives and passenger wagons without cargo capacity.

For production slot-based freight minecarts, define Full Cargo as all freight slots occupied to their legal ItemStack maximum.

Use actual registered stack limits.

Preserve metadata and wear.

Do not estimate full cargo by counting only plain items.

Do not modify or consume cargo while checking the condition.

A consist without freight capacity cannot satisfy a cargo condition.

Reject incompatible assignments or report the condition as invalid.

### 27. Empty cargo condition

Define Empty Cargo as every freight slot being empty.

Customized ItemStacks count as cargo.

Do not treat an inventory containing only metadata-bearing items as empty.

For a consist without freight wagons, report an incompatible condition rather than relying on vacuous truth.

The condition may currently be satisfied through manual unloading.

Future Minecart Unloaders will use the same condition.

### 28. Refuel condition

Support an integer fuel target from 1 to 100 percent.

Inspect the locomotive's actual integer fuel and prepaid fractional credit.

Use the registered fuel adapter and capacity.

For ordinary percentage targets below 100%, compare the actual total fuel balance with the requested threshold.

For 100%, support denomination-aware practical fullness.

A Coal Locomotive is considered fully refueled when no complete additional Coal Lump fits.

Preserve fractional residual credit.

Do not discard residual fuel to satisfy a condition.

Do not require a station to manufacture or obtain missing fuel.

If the fuel target is not met and refueling is disabled, unavailable, incompatible or blocked by an empty station buffer, keep waiting and report the reason.

A target already satisfied does not require a redundant transfer.

### 29. Manual departure condition

Provide a Depart action through the authorized locomotive timetable interface.

The action advances the current serviced stop and starts the next scheduled leg.

Require valid station ownership and existing departure guards.

A passenger without consist owner authorization must not be able to issue the action.

Do not allow manual departure to bypass:

- Invalid track.
- Missing propulsion.
- Fuel exhaustion.
- Resource conflict.
- Invalid station identity.

For the initial implementation, Depart also provides an explicit owner override of an unsatisfied waiting condition.

Document this clearly in the UI.

### 30. Automatic refueling

Retain the production Station T1 refueling mechanism.

Refueling may run during any valid station dwell, including timed waits and cargo conditions.

A timed wait does not automatically require full refueling.

The Refuel condition explicitly requires its configured fuel target.

Do not create a second refueling scheduler.

Preserve:

```text
Station coal capacity: 99
Maximum transfer rate: 4 Coal Lumps/s
Coal denomination: 400 fuel units
Coal Locomotive capacity: 8000 units
Station energy consumption: 0 FE
```

Fuel consumption during travel remains unchanged.

### 31. Departure transaction

When a stop's condition is satisfied:

1. Verify the current execution and service claim.
2. Determine the next timetable entry.
3. Calculate the correct travel direction and stopping coordinate.
4. Validate departure.
5. Commit the new execution cursor and railway dispatch coherently.
6. Release the previous station service.
7. Continue through the existing movement solver.

Do not advance the execution cursor if departure fails.

Do not leave a train with a committed next-stop cursor but an unrelated old dispatch.

Reuse the existing checkpoint and rollback policy.

An ambiguous checkpoint failure must fence further execution according to the current railway recovery rules.

### 32. Stop, pause and resume

The owner's explicit Stop action must also suspend automatic timetable execution.

Do not let the timetable scheduler immediately restart a train that the owner deliberately stopped.

While traveling, Stop uses ordinary service braking.

While waiting at a station, Stop pauses departure processing.

Keep the timetable assignment and execution cursor.

Start or Resume continues the current execution phase.

An interrupted leg resumes toward its original expected station.

Do not restart the timetable from its first entry unless the owner explicitly requests a reset.

Ordinary station refueling may continue while an otherwise valid parked service claim remains held.

### 33. Reset and completion

Provide an explicit Reset Timetable action for a stationary train.

Reset returns the execution cursor to the first entry and clears previous execution progress.

Do not move the train until the owner starts automatic operation.

A completed Single Journey remains parked.

Do not repeatedly execute its final arrival condition.

Completion must not prevent ordinary manual train control after switching operating mode.

### 34. Manual controls

Preserve manual locomotive controls.

When automatic operation is active, avoid conflicting commands.

Require the owner to pause or leave automatic operation before issuing unrelated manual departure, route assignment or Reverse commands.

Allow existing manual fuel exchange and cargo handling when their normal stationary guards permit them.

Do not allow a manually submitted Start action to create a parallel dispatch alongside timetable execution.

### 35. Passenger integration

The existing passenger interface must display relevant timetable information:

- Timetable name.
- Current station.
- Next station.
- Execution state.
- Waiting reason where applicable.

Preserve native attachment and moving exit.

Do not require passengers to remain connected for timetable execution.

A normal passenger disconnect must not stop automatic routed travel.

During automatic passenger restoration:

- Preserve timetable execution progress.
- Preserve the expected dispatch destination.
- Suspend automatic transitions.
- Preserve an explicit owner Stop.
- Resume through the existing railway mechanism.

Do not duplicate the passenger restoration scheduler.

### 36. Structural changes

Timetable assignments must not prevent ordinary safe recovery or maintenance of stationary rolling stock.

Before coupling, uncoupling or changing the consist:

- Require automatic execution to be paused.
- Apply existing passenger and resource restrictions.
- Invalidate stale train-specific timetable validation.

After a structural change, revalidate the timetable against the new consist dimensions and generation.

Do not silently copy one execution cursor into two resulting groups.

Define and document which resulting locomotive-bearing group retains the paused timetable assignment.

A detached wagon-only group must not execute a timetable.

Preserve stable vehicle IDs, resources and offline reservations.

### 37. Editing timetables

Renaming a timetable changes presentation only.

Renaming a station updates the name displayed by all timetables referencing its stable ID.

Structural timetable edits include:

- Changing station order.
- Adding or removing entries.
- Changing execution mode.
- Changing departure conditions.
- Recompiling the physical path.

For this initial implementation, reject structural edits while any assigned consist is actively executing the timetable.

Allow edits when all affected consists are safely paused or otherwise inactive.

Use revision checks.

After editing, require revalidation before resuming execution.

Do not silently reinterpret an old stop index against a changed station list.

### 38. Station changes

Station removal or replacement invalidates references to the original station identity.

A replacement at the same coordinate must not inherit the previous timetable references automatically.

Station rotation changes its association and revision.

Revalidate or invalidate compiled timetable references as appropriate.

Temporary map unavailability is not station removal.

When a station becomes unavailable:

- Preserve train resources.
- Preserve passenger reservations.
- Stop or block execution through the existing safe movement mechanisms.
- Report the reason.
- Allow repair or timetable correction.

Do not silently skip a missing required station.

### 39. Failure handling

Distinguish temporary waiting conditions from confirmed invalid states.

Handle:

- Missing station.
- Disconnected station.
- Stale station revision.
- Missing route.
- Stale route revision.
- Disconnected track.
- Obstructed track.
- Insufficient fuel.
- Insufficient station spacing.
- Resource conflict.
- Unauthorized owner.
- Station service contention.
- Unavailable map data.
- Invalid timetable revision.

Do not retry permanent invalid states every server step.

Use bounded retries for transient availability failures.

Provide explicit reason strings and understandable UI messages.

Do not automatically bypass a blocked stop or choose an alternative path.

### 40. Persistence and restart

Persist timetables and execution state in the existing authoritative railway checkpoint.

Keep runtime service ownership transient and reconstruct it through the current station infrastructure.

After an orderly restart:

- A previously traveling automatic consist resumes its expected leg after validation.
- A waiting consist reconstructs its station service eligibility.
- A timed wait resumes from its saved remaining eligible duration.
- A paused execution stays paused.
- A completed Single Journey stays completed.

No server-offline movement, refueling or waiting-time catch-up is permitted.

Validate all restored references before executing any automatic transition.

Do not execute duplicate departure events after restart.

Preserve existing fuel, cargo and passenger persistence.

### 41. Maploading and scheduling

Reuse the shared railway scheduler.

Process timetable transitions at a bounded cadence.

Do not add a separate globalstep callback for every timetable or train.

Use indexed active execution records.

Do not repeatedly enumerate all stations and all consists.

Prefer data-only loading for logical transport and station verification.

Do not generate terrain.

Do not keep complete routes force-loaded.

Do not create additional projections solely because a timetable exists.

Release temporary loading requests when work completes, pauses, fails or is cancelled.

### 42. Suggested API surface

Provide a small coherent API sufficient for future station automation.

Suggested operations:

```text
create_timetable
get_timetable
list_timetables
update_timetable
compile_timetable
delete_timetable

assign_timetable
get_timetable_status
start_timetable
pause_timetable
reset_timetable
depart_timetable_stop
```

These names are illustrative.

Adapt to the current API naming and validation conventions.

Keep owner-facing commands separate from trusted internal scheduler operations.

Document actual signatures and return values.

### 43. Functional verification

Verify:

- Timetable creation and naming.
- UTF-8 names and formspec escaping.
- Stable station references.
- Duplicate display names.
- Adding, removing and reordering stops.
- Valid and invalid station selections.
- Timetable compilation.
- Cancellation and failed compilation.
- Assignment to compatible and incompatible consists.
- Starting from the first station.
- Starting elsewhere on the compiled path.
- Starting in the opposite movement direction.
- Intermediate station stops.
- Passing unscheduled stations.
- Repeated nonconsecutive station entries.
- Single Journey completion.
- Repeat Timetable operation.
- Shuttle operation with two, three and four stations.
- Non-monotonic station visiting order.
- Insufficient station spacing.
- Both production locomotive types.
- Mixed freight and passenger consists.

### 44. Departure condition verification

Verify:

- Zero-second timed wait.
- Default timed wait.
- Configured timed wait.
- Maximum wait validation.
- Full cargo condition.
- Empty cargo condition.
- Mixed item types and different stack limits.
- Metadata-bearing cargo.
- Consist without freight capacity.
- Refuel percentage threshold.
- Denomination-aware full fuel condition.
- Fractional fuel credit.
- Empty station fuel buffer.
- Disabled refueling.
- Incompatible locomotive fuel.
- Manual departure.
- Explicit departure-condition override.

Cargo conditions may be satisfied through manual inventory interaction in this task.

Do not add loaders merely to complete these tests.

### 45. Multiple trains

Use at least two trains assigned to one timetable.

Verify:

- Independent execution cursors.
- Shared compiled path.
- Shared station references.
- Station service contention.
- Correct waiting behavior.
- Service release after departure.
- Fuel conservation.
- Existing passage of independent trains through each other.
- No new physical track reservations.

Ensure one train's Stop or timetable reset does not affect another train's execution.

### 46. Autonomous operation

Test a repeating Coal Locomotive timetable with an offline owner.

Include:

- At least three stations.
- Intermediate stops.
- Integrated automatic coal refueling.
- Multiple direction reversals.
- At least two complete timetable cycles.
- Exact traveled distance and fuel accounting.
- Cold existing mapblocks.
- Zero permanent railway activation leases.

Test the Biofuel Locomotive using timed and manual conditions.

Do not require ethanol refueling before Station T2 is implemented.

### 47. Persistence and fault verification

Test orderly restart during:

- Travel.
- Station service contention.
- Timed wait.
- Fuel wait.
- Manual departure wait.
- Paused execution.
- Completed execution.

Also test:

- Explicit Stop during travel.
- Stop during station dwell.
- Resume of an interrupted leg.
- Station removal and replacement.
- Station rotation.
- Station renaming.
- Route damage and repair.
- Timetable editing and revision changes.
- Structural consist changes.
- Confirmed checkpoint rejection.
- Ambiguous checkpoint handling where applicable.
- Passenger reconnect during automatic travel.
- Protection and privilege changes.

Verify that failed or interrupted transitions do not skip stops, duplicate dispatches or duplicate fuel.

### 48. Performance verification

Measure representative cases with:

- One automatic train.
- Several automatic trains sharing one timetable.
- Multiple trains waiting at stations.
- Cold mapblocks.
- A maximum-length supported train.

Report scheduler work, callback timing, compilation work, data requests and activation leases.

Do not claim universal performance improvements from a limited sample.

Preserve bounded movement and maploading workloads.

### 49. Regression requirements

Run relevant existing suites for:

- Railway Core.
- Route compilation.
- Shared tracks.
- Coal Locomotive.
- Biofuel Locomotive.
- Minecart T1 and T2.
- Passenger Minecart.
- Station T1.
- Fuel accounting.
- Railway checkpoint faults.
- Maploading.

Verify that Local Travel and Manual Route still function.

Exercise actual native formspec interactions and connected-player workflows in disposable worlds.

Distinguish native client tests from server-driven callback tests.

### 50. Documentation and ROADMAP

Create:

```text
Task 10.1i.2.md
tests/tier2p10/railway_timetables/README.md
```

Update:

- `ROADMAP.md`
- `docs/architecture/railway.md`
- `docs/architecture/core.md`
- `docs/architecture/README.md`
- Relevant verification indexes.
- `AGENTS.md` where new persistent execution invariants need to be recorded.

Update ROADMAP status after verified completion.

Keep the remaining development sequence:

| Task | Description |
|---|---|
| 10.1i.3 | Minecart Loader and Minecart Unloader |
| 10.1i.4 | Railway Station T2 and Ethanol refueling |
| 10.1i.5 | Automated Railway Integration and Balancing |
| 10.1j | Railway Integration and Acceptance |
| 10.2–10.6 | Remaining Tier 2 audit, integration, balance and acceptance |

Distinguish implemented departure conditions from future automatic cargo and ethanol infrastructure.

Document the actual limitations of path topology, station spacing and timetable assignment.

Do not mark unexecuted tests as passed.

### 51. Acceptance criteria

Task 10.1i.2 is complete when:

1. Players can create reusable named timetables by selecting stations.
2. All selected station markers resolve to a valid compiled path.
3. A compatible consist can be assigned a timetable.
4. Several trains can independently execute the same timetable.
5. All three operating modes work.
6. Intermediate station stops work.
7. Unscheduled stations are passed without stopping.
8. Automatic direction reversal works.
9. Station docking uses the existing exact stopping coordinates.
10. All approved departure conditions work.
11. Station T1 refueling integrates without duplicate resource handling.
12. Stop prevents automatic unintended restart.
13. Automatic execution works while the owner is offline.
14. Restart preserves valid execution progress.
15. Passenger restoration does not corrupt timetable progress.
16. Existing local and manual route operation remains available.
17. No new physical collision avoidance or electrical requirements are introduced.
18. Resource accounting remains exact.
19. Relevant regression tests pass.
20. ROADMAP and architecture documentation reflect the implemented functionality.

Report assumptions, remaining limitations, unexecuted tests and unresolved blockers.

Do not fabricate verification evidence.

### 52. Next task

After acceptance:

**Task 10.1i.3 — Minecart Loader & Minecart Unloader**

The next task will introduce scalable cargo transfer infrastructure compatible with named stations and Full Cargo / Empty Cargo departure conditions.

Do not automatically begin its implementation.
