# Luantorio — Task 10.1i.5
## Unified Station Service, Logical Queues & Railway Integration

**Status:** Approved for production implementation.

### 1. Objective

Unify automatic station operations into a single service lifecycle covering unloading, loading and locomotive refueling.

Replace separate cargo and fuel departure conditions with automatic service completion and optional, mutually exclusive timing policies.

Improve the existing logical station service queue without implementing physical train queues, collision avoidance or directional route restrictions.

Preserve the current virtual railway architecture and all implemented rolling-stock capabilities.

### 2. Source of truth

Follow `AGENTS.md` and inspect the current repository before implementation.

Read the relevant architecture, specifications, production modules and verification reports:

- `ROADMAP.md`
- `Luantorio Technical Architecture.md`
- `docs/architecture/README.md`
- `docs/architecture/railway.md`
- `docs/architecture/core.md`
- `docs/architecture/storage.md`
- `docs/architecture/transport.md`
- `docs/architecture/fluids.md`
- `Task 10.1i.1.md`
- `Task 10.1i.2.md`
- `Task 10.1i.3.md`
- `Task 10.1i.4.md`
- `api_railway.lua`
- `railway_routes.lua`
- `railway_stations.lua`
- `railway_timetables.lua`
- `railway_timetable_ui.lua`
- `railway_station_ui.lua`
- `railway_freight.lua`
- `railway_inventory.lua`
- `railway_passengers.lua`
- `railway_fuel.lua`
- `locomotive.lua`
- `api_storage.lua`
- `api_conveyor.lua`
- `api_fluids.lua`
- `api_fluid_transfer.lua`
- `api_maploading.lua`

Review the existing verification reports under:

- `tests/tier2p10/railway_timetables/`
- `tests/tier2p10/railway_freight/`
- `tests/tier2p10/railway_station_t1/`
- `tests/tier2p10/railway_station_t2/`

Prefer current production behavior over superseded historical specifications.

### 3. Scope

Implement:

- Unified Automatic Service.
- Consist-wide unloading priority.
- Sequential unloading and loading phases.
- Concurrent locomotive refueling.
- Completion based on actual transfer availability.
- Mutually exclusive service timing policies.
- Configurable minimum passenger stop duration.
- Strict logical FIFO station queues.
- Persistent service progress and queue order.
- Updated timetable and station interfaces.
- Integrated railway verification and balance measurements.
- Architecture and ROADMAP updates.

Do not implement:

- Physical train queues.
- Queue advancement movement.
- Opposing-route restrictions.
- Single-train restrictions on Shuttle routes.
- Railway signals.
- Track occupancy blocks.
- Train collision avoidance.
- Switches or alternative-path selection.
- Additional station or freight-device tiers.

### 4. Preserve current railway movement

Preserve:

- Shared and overlapping routes.
- Multiple trains using one timetable.
- Opposing traffic on shared rails.
- Existing rolling-stock pass-through behavior.
- Exact numeric stopping coordinates.
- Automatic reversal.
- Single Journey.
- Repeat Timetable.
- Shuttle.
- Manual Route.
- Local Travel.
- Native passenger attachment and offline reservations.
- Existing terrain and rolling-stock clearance validation.
- Existing fuel expenditure and movement parameters.

Do not introduce a new movement solver.

Waiting trains may overlap geometrically at the same station. This is an intentional design decision for the current technological tiers.

### 5. Preserve equipment balance

Do not change existing recipes, capacities, speeds or energy requirements without separate approval.

| Equipment | Existing parameter |
|---|---|
| Railway Station T1 | 99 Coal Lumps |
| Railway Station T2 | 99 Coal Lumps and 200 L Ethanol |
| Coal refueling | Up to 4 Coal Lumps/s |
| Ethanol refueling | Up to 4 L/s |
| Minecart Loader | Four buffer slots |
| Minecart Unloader | Four buffer slots |
| Freight-device transfer | Up to 16 items/s per device |
| Minecart T1 | Eight cargo slots |
| Minecart T2 | Sixteen cargo slots |
| Coal Locomotive | Twenty Coal Lumps of fuel capacity |
| Biofuel Locomotive | 50 L fuel capacity |
| Stations and freight devices | 0 FE |

Preserve partial-liter precision in the existing Station T2 locomotive refueling implementation.

Preserve integer-liter pipe intake.

### 6. Unified station service

Every automatic timetable stop uses the same service logic.

A valid service session may perform:

1. Freight unloading.
2. Freight loading.
3. Compatible locomotive refueling.

The actual installed infrastructure, device configuration and available resources determine which operations are possible.

Do not require the player to choose Full Cargo, Empty Cargo or Fuel Target as a departure condition.

Do not require explicit links between freight devices and the station.

Reuse existing freight-device discovery, matching, orientation and ownership rules.

### 7. Service acquisition

A timetable stop begins only after:

- The expected dispatch has completed.
- The consist is stationary.
- Its exact station stopping coordinate is verified.
- Its arrival matches the expected station.
- The station and consist identities remain valid.
- Applicable protection checks pass.
- The consist acquires the exclusive station service claim.

A saved arrival record alone does not authorize resource transfers.

A passing train does not acquire station service.

### 8. Service lifecycle

Use an explicit per-visit service lifecycle.

Conceptual states:

- Waiting for station.
- Unloading.
- Loading.
- Waiting for remaining refueling.
- Service complete.
- Waiting for minimum stop time.
- Ready to depart.
- Departing.
- Paused.
- Blocked or recovery.

Refueling is an independent operation that can run during either cargo phase.

These states are service states, not replacements for the railway movement solver's existing states.

Keep one authoritative service lifecycle for each visit.

### 9. Consist-wide unloading priority

Always begin a new service visit with the unloading phase.

During unloading:

- Eligible unloaders may transfer cargo concurrently.
- Loaders must not transfer items into any wagon belonging to the serviced consist.
- Refueling may continue independently.

Apply this priority to the entire consist, not just individual carts.

For example, if one wagon is being unloaded, do not load a different wagon in that same consist.

Continue the unloading phase while at least one valid unloading operation remains possible.

### 10. Transition to loading

When no further unloading operation is possible, permanently finish the unloading phase for that visit.

Then begin the loading phase.

During loading:

- Eligible loaders may transfer concurrently.
- Unloaders must not extract cargo from the serviced consist.
- Refueling may continue.

Do not return to unloading during the same visit.

This prevents a loader and unloader from repeatedly circulating the same cargo.

The next station visit starts a new unloading phase.

Persist the current phase so a restart cannot unload cargo that was already loaded during the same visit.

### 11. Device matching

Preserve existing freight matching:

- Match actual wagon positions against the adjacent rail.
- Preserve the existing ±0.55-node longitudinal tolerance.
- Match only freight-capable wagons.
- Ignore locomotives and passenger carts.
- Preserve one device per wagon and one wagon per device per pass.
- Prefer the closest valid match.
- Use stable identities for deterministic tie-breaking.
- Reject adjacent-track mismatches.

Filter candidates by the current service phase before selecting matching pairs.

Do not rely only on sorting unloaders before loaders. The loading phase must not run while unloading remains possible anywhere in the consist.

### 12. Transfer availability

Determine service progress from actual valid transfer opportunities, not merely the number of items transferred during the latest scheduler callback.

Distinguish:

- An operation that can transfer resources now.
- An operation waiting for its normal rate interval.
- A verified operation that cannot transfer.
- An operation whose availability has not yet been verified.
- A failed or unresolved transaction.

A fractional transfer budget below one item is not evidence that loading or unloading is finished.

Reuse the existing pure cargo planning functions and exact inventory checks.

Avoid mutating inventories merely to test availability.

### 13. Unloading completion

Finish unloading when no eligible unloader can accept further cargo from any freight wagon in the consist.

Ordinary completion reasons include:

- Empty wagons.
- Missing eligible unloaders.
- Disabled unloaders.
- Incompatible item filters.
- Customized ItemStacks that cannot enter name-and-count logistics.
- Full unloader buffers.
- No available destination capacity.

A partially unloaded train is allowed to continue its service lifecycle.

Do not require all freight inventories to become empty.

### 14. Loading completion

Finish loading when no eligible loader can place further cargo into any freight wagon.

Ordinary completion reasons include:

- Full wagon inventories.
- Missing eligible loaders.
- Disabled loaders.
- Empty loader buffers.
- No available compatible input items.
- Item-filter mismatch.
- Insufficient legal ItemStack capacity.

A partially loaded train is allowed to depart.

Do not require all freight inventories to become full.

### 15. External logistics availability

Account for immediately available resources and capacity in directly connected storage.

For example:

- A loader with an empty buffer and a directly connected Cache containing compatible items still has a possible loading operation.
- A full unloader with a directly connected Strongbox that can accept its cargo may continue unloading after its next normal external transfer.

Reuse `storage.prepare_container_transfer()` and the existing freight exchange mechanisms.

Do not repeatedly scan entire storage networks on every railway movement substep.

Use bounded planning and existing scheduler cadence.

Do not wait indefinitely for hypothetical future resources, factory production or future conveyor deliveries.

If no currently available transfer can enable another wagon operation, complete the corresponding phase.

Distinguish a verified empty source from unavailable map data.

### 16. Refueling

Run locomotive refueling independently of the current cargo phase.

Reuse the existing Station T1 and Station T2 refueling functions.

Refueling is complete for the current service opportunity when further compatible fuel transfer is impossible.

Ordinary reasons include:

- Full locomotive tank.
- Remaining Coal Locomotive capacity smaller than one Coal Lump.
- Empty station fuel buffer.
- Disabled automatic refueling.
- Incompatible locomotive fuel.
- No supported fuel transfer.

Do not require a fixed fuel percentage.

Preserve exact integer and fractional fuel accounting.

Do not discard residual fuel to manufacture a completed condition.

Do not make an otherwise valid service wait for future ethanol production or future coal delivery.

### 17. Service completion

Automatic resource service is complete when:

- The unloading phase has finished.
- The loading phase has finished.
- No further eligible locomotive refueling operation is possible.

Ordinary resource limitations count as completion, regardless of whether the train is fully loaded, fully unloaded or fully refueled.

A station with no applicable service equipment can complete immediately after valid service acquisition.

Once a visit is marked complete, do not restart its automatic transfers because new resources later arrive.

This applies while waiting for minimum stop time or while departure is temporarily blocked.

### 18. Technical failures

Do not interpret technical uncertainty as successful service completion.

Examples:

- Unavailable map data.
- Incomplete device discovery.
- Stale placement identity.
- Invalid station service claim.
- Unresolved inventory conflict.
- Failed checkpoint.
- Ambiguous resource mutation.
- Denied authorization.
- Damaged or invalid track.

Use the existing waiting, validation, rollback, fencing and recovery policies.

A confirmed write rejection must not be interpreted as evidence that no transfer is possible.

A service timeout may close the automatic transfer window, but must never override railway safety or reconciliation guards.

### 19. Timing policies

Replace the existing timetable departure-condition selector with exactly three mutually exclusive policies.

| Policy | Departure rule |
|---|---|
| Automatic Service | Depart when automatic service completes |
| Service Timeout | Depart when service completes or the maximum duration expires |
| Minimum Stop Time | Depart when service completes and the minimum duration has elapsed |

Do not permit simultaneous timeout and minimum-stop settings.

Use one tagged policy with at most one duration field.

Suggested representation:

```lua
{
    station = station_id,
    service = {
        mode = "automatic"
    }
}
```

```lua
{
    station = station_id,
    service = {
        mode = "timeout",
        seconds = 60
    }
}
```

```lua
{
    station = station_id,
    service = {
        mode = "minimum",
        seconds = 20
    }
}
```

Adapt names to existing project conventions.

### 20. Automatic Service policy

This is the default policy for newly created timetable stops.

No artificial waiting duration is imposed.

Depart as soon as the unified service lifecycle completes and normal departure guards permit movement.

No timer is required.

### 21. Service Timeout policy

The configured duration is a maximum service window.

Example:

```text
Maximum time: 30 seconds
Service completes after: 12 seconds
Departure eligibility: 12 seconds
```

If service would require longer than 30 seconds, stop all automatic operations involving the train at the timeout boundary.

Do not require the train to remain for the full timeout when service completes earlier.

A zero-second timeout allows departure without automatic resource transfer after valid service acquisition.

### 22. Hard timeout boundary

When the timeout expires:

- Stop wagon loading.
- Stop wagon unloading.
- Stop locomotive refueling.
- Clear or invalidate transfer credit.
- Invalidate previously prepared automatic transfer plans.
- Mark the visit's automatic service window closed.

Check the timeout before authorizing any train-side resource mutation.

Do not evaluate timeout only after the station and freight schedulers have already performed another transfer.

The existing scheduler currently processes station service and freight transfers before timetable transitions. Adjust coordination so this ordering cannot permit transfers after expiration.

If departure fails, keep the service window closed.

Do not reopen it merely because the train remains stationary.

Preserve all previously committed resource transfers.

### 23. Minimum Stop Time policy

Provide a configurable minimum dwell duration for passenger transport.

Example:

```text
Minimum stop: 20 seconds
Service completes after: 5 seconds
Departure eligibility: 20 seconds
```

If service takes longer than the configured duration, continue servicing the train until the unified service lifecycle completes.

Example:

```text
Minimum stop: 20 seconds
Service completes after: 45 seconds
Departure eligibility: 45 seconds
```

Minimum Stop Time is not a service timeout.

It applies to the complete consist and works with passenger-only, freight-only and mixed consists.

Do not require a passenger to be present.

Do not derive the timing policy from the currently connected passenger count.

### 24. Timing parameters

Use integer seconds from 0 to 3600.

Suggested initial duration when selecting a timed policy: 10 seconds.

New timetable stops default to Automatic Service with no additional wait.

Start counting only after the train acquires verified exclusive station service.

Do not count:

- Travel time.
- Waiting for another train's service claim.
- Server downtime.
- Explicit timetable pause.
- Passenger restoration pauses.
- Time during which the station service claim cannot be verified.

Use bounded eligible live-server time.

Do not accumulate unlimited scheduler debt.

### 25. Timing persistence

Persist sufficient information to restore:

- Selected timing policy.
- Elapsed eligible service time or remaining duration.
- Current cargo phase.
- Completed cargo phases.
- Service completion state.
- Timeout closure state.

After orderly restart, restore the same service visit.

Do not restart its timer or unloading phase.

Do not count offline server time.

Do not persist native ObjectRefs or runtime claim objects.

Reconstruct and verify the service claim before continuing.

### 26. External buffer operation

A closed train service window does not disable ordinary station infrastructure.

Allow existing independent logistics operations:

- Conveyor delivery into loader buffers.
- Direct storage delivery into loader buffers.
- Unloader buffer extraction.
- Unloader output into adjacent storage.
- Coal delivery into station bunkers.
- Ethanol intake into Station T2.

These operations may continue without a serviced train.

Only automatic resource transfers to or from the current train are prohibited after its service window closes.

Preserve all existing buffer ownership and fluid handoff contracts.

### 27. Logical station queue

Improve the current logical station queue.

Do not implement physical waiting positions.

Every station maintains an ordered list of eligible waiting consists.

Only one consist may hold the station's exclusive service claim.

A waiting consist must not:

- Receive automatic fuel.
- Load cargo.
- Unload cargo.
- Begin its service timer.
- Begin its minimum-stop timer.

Several waiting trains may occupy overlapping world positions.

Do not move them merely to represent queue order.

### 28. Strict FIFO ordering

Service trains in verified arrival order.

Use one queue for both directions of arrival.

Assign a persistent arrival sequence or equivalent stable ordering when a valid scheduled arrival is recorded.

Resolve simultaneous arrivals deterministically.

Do not use mutable table iteration order as FIFO authority.

Do not allow later valid arrivals to bypass an earlier eligible waiting train simply because a scheduler slice or restart changes processing order.

Keep queue order independent of the global bounded station work queue.

### 29. Queue lifecycle

Remove stale or cancelled entries safely.

A train must leave or invalidate its queue entry when:

- Its arrival becomes invalid.
- Its timetable assignment changes.
- Its required station changes.
- Its consist generation changes incompatibly.
- It is dismantled or removed.
- The station is removed or replaced.
- Its owner explicitly cancels the visit.

Preserve the existing station pause/resume behavior where compatible with the new lifecycle.

A paused waiting train should not reserve service ahead of active eligible arrivals.

On resumption, revalidate its arrival before joining the queue again.

Temporary map unavailability must not silently reorder valid arrivals.

Use bounded retries and existing terminal failure handling.

Do not let invalid or permanently failed waiting records obstruct the queue indefinitely.

### 30. Service handoff

When the current train successfully departs:

1. Commit the next timetable cursor and numeric dispatch coherently.
2. Release the old station service claim.
3. Clear its completed visit state as appropriate.
4. Allow the next eligible queued train to acquire service.
5. Start that train's own service lifecycle and timer.

Do not transfer the former train's remaining time, credit or service phase to the next train.

Do not require an additional approach maneuver.

For a completed Single Journey, release the claim without requiring further movement.

### 31. Blocked departure

Service completion does not guarantee that departure is physically possible.

For example, an empty fuel bunker may finish refueling while leaving the locomotive without sufficient propulsion.

In that case:

- Finish or close automatic service as required.
- Report the actual departure failure.
- Preserve the timetable cursor and train resources.
- Do not create free fuel or movement.
- Do not restart the unloading phase.

Preserve the existing coherent claim-release policy.

A blocked incumbent must be visible to the owner, with existing recovery or explicit service-release controls available.

Do not silently advance the train to its next station.

### 32. Manual controls

Preserve owner Start, Stop, Resume, Reset and Depart actions.

Depart remains an explicit authorized early-departure command, not a separate automatic service condition.

It may close service and bypass the selected timing policy.

All normal movement, authorization and recovery guards still apply.

For an explicitly paused automatic visit, suspend automatic train-side transfers and eligible service time together. Resume the same service phase and timing progress after verification.

A paused visit must not automatically restart itself.

Keep manual inventory and fuel interactions available under their existing guards.

Preserve ordinary manual-route station behavior outside automatic timetable execution.

### 33. Passenger transport

Preserve:

- Native player attachments.
- Boarding stationary passenger carts.
- Moving passenger exit.
- Owner controls from an authorized seat.
- Guest passenger access rules.
- Offline reservations.
- Automatic passenger restoration.

Expose minimum-stop duration and remaining waiting time in appropriate timetable status views.

A passenger restoration pause must not finish service, advance the timetable or reset the timer.

Do not reintroduce passenger geometry checks.

### 34. Timetable editor

Simplify each stop's configuration.

Display:

- Station name and coordinates.
- Timing policy.
- Duration when a timed policy is selected.

Offer exactly:

- Automatic Service.
- Service Timeout.
- Minimum Stop Time.

Hide the duration input for Automatic Service.

Use one selector, not independent timeout and minimum-time toggles.

Reject malformed data attempting to specify both timing policies.

Retain station ordering, compilation, ownership, revision fencing and operating-mode selection.

### 35. Station status interface

Extend the existing station formspec with useful service diagnostics.

Display:

- Current serviced consist.
- Current cargo phase.
- Refueling status.
- Service completion or timeout status.
- Number of waiting trains.
- Relevant blocking reason.

Do not require the player to configure separate unload, load or fuel departure conditions on the station.

Keep existing fuel storage controls and automatic-refueling toggle.

### 36. Locomotive and passenger status

Show relevant execution information:

- Current station.
- Next station.
- Waiting for station.
- Queue position, where applicable.
- Unloading.
- Loading.
- Refueling.
- Waiting for minimum stop time.
- Remaining timeout.
- Service complete.
- Departure blocked and its reason.

Make clear that a train can finish service with partial cargo or fuel.

Use existing localization and formspec escaping.

Maintain English and Russian translation catalogs.

### 37. Existing timetable data

Handle existing saved timetables explicitly.

Suggested deterministic conversion:

| Previous condition | New policy |
|---|---|
| Full Cargo | Automatic Service |
| Empty Cargo | Automatic Service |
| Fuel Target | Automatic Service |
| Wait for Time | Minimum Stop Time, preserving seconds |
| Manual Departure | Automatic Service, with execution paused for owner review |

Previous Wait for Time becomes a minimum dwell rather than a fixed maximum service window. Document this semantic change.

Do not silently resume an old manual-departure stop as an automatic departure.

Preserve existing timetable identities, station references, compiled paths, consists, resources and passenger reservations.

Keep valid traveling destinations and execution cursors.

Prevent automatic execution from advancing against unreviewed incompatible legacy state.

Use a minimal deterministic data conversion rather than introducing a permanent parallel legacy service system.

### 38. Transaction integrity

Preserve the authoritative railway checkpoint.

Keep wagon cargo, freight-device buffers, station fuel and locomotive fuel under their current authoritative owners.

Reuse existing coordinated resource mutations.

Do not duplicate balances.

Persist service phase transitions before permitting operations belonging to the next phase.

A confirmed rejected phase-transition write must not permit loading to begin while the persisted visit remains in unloading.

Fence ambiguous writes according to existing railway recovery rules.

Commit departure state and cursor coherently before releasing service.

Do not claim crash atomicity across independent engine persistence domains.

### 39. Scheduling and performance

Reuse existing bounded railway, station, freight and maploading schedulers.

Avoid:

- One globalstep per train or station.
- Global scans of all stations against all trains.
- Unbounded container-network scans.
- Additional movement callbacks for waiting trains.
- Permanent railway activation leases.
- Terrain generation.
- Historical service catch-up.
- Unlimited stored transfer credit.

Keep service availability checks bounded and associated with the currently serviced consist.

Use reusable snapshots where appropriate, with live mutation-boundary validation.

### 40. Shared APIs

Extend the existing internal station and freight interfaces to expose structured service availability.

The result should distinguish:

- Transfer possible.
- Waiting for normal transfer interval.
- Verified no transfer possible.
- Validation pending.
- Transaction or authorization failure.

Provide sufficient service state for timetable execution and UI diagnostics.

Do not infer completion solely from a display string such as `no_input`, `output_full` or `refueling`.

Preserve public authorization boundaries.

Do not fabricate PlayerRefs for automatic operations.

### 41. Unified service verification

Verify the following scenarios:

1. Station without freight devices or fuel.
2. Loading-only station.
3. Unloading-only station.
4. Refueling-only station.
5. Station containing loaders and unloaders.
6. Mixed freight and passenger consist.
7. Passenger-only consist.
8. Concurrent refueling and unloading.
9. Concurrent refueling and loading.
10. Partial unloading because output buffers become full.
11. Partial loading because input resources become unavailable.
12. Departure with remaining cargo.
13. Departure with partially filled fuel tank.
14. Disabled devices and refueling.
15. Incompatible locomotive fuel.
16. Customized ItemStacks and item-filter mismatches.
17. Unavailable device map data.
18. Confirmed and ambiguous checkpoint failures.

Verify that ordinary resource limitations no longer cause an indefinite Full Cargo, Empty Cargo or Fuel Target wait.

### 42. Unloading priority verification

Use a station with both loaders and unloaders.

Verify:

- All eligible unloading operations precede any loading into the same consist.
- An unloading operation on one wagon prevents loading into another wagon.
- A blocked unloader does not prevent the loading phase after all unloading possibilities are exhausted.
- Newly loaded cargo is not unloaded during that visit.
- The unloading phase is not restarted after checkpoint recovery or orderly restart.
- A subsequent station visit begins a new unloading phase.
- No endless cargo circulation occurs.

Test multiple devices and both wagon tiers.

### 43. Timing verification

Test all three timing policies.

Required cases:

| Service requirement | Timing policy | Expected departure eligibility |
|---|---|---|
| 5 s | Automatic | 5 s |
| 5 s | Timeout 20 s | 5 s |
| 40 s | Timeout 20 s | 20 s |
| 5 s | Minimum 20 s | 20 s |
| 40 s | Minimum 20 s | 40 s |
| No operations | Automatic | Immediately after valid service acquisition |
| No operations | Minimum 20 s | 20 s |
| Any operations | Timeout 0 s | No automatic train-side transfer |

Allow only documented scheduler resolution in timing assertions.

Verify that no resource transfer commits after the timeout window has expired.

Test expiration during unloading, loading and refueling.

Test a train that cannot depart after timeout and confirm that automatic transfers remain closed.

Verify that independent external buffer logistics continue.

Reject attempts to configure minimum time and timeout together.

### 44. Queue verification

Use at least three trains targeting the same station.

Include trains arriving from opposite directions and trains sharing one timetable.

Verify:

- Exclusive station ownership.
- Strict logical FIFO order.
- Independent timetable cursors.
- No automatic transfers to waiting trains.
- No timer consumption while waiting.
- No extra queue movement.
- No propulsion fuel consumption while stationary.
- Correct service handoff.
- Queue removal after cancellation.
- Recovery after stale station or consist identity.
- Queue-order preservation after orderly restart.
- No change to existing pass-through behavior.

Verify that a train not scheduled to stop at the occupied station continues its journey.

### 45. Passenger verification

Run a passenger Shuttle with Minimum Stop Time.

Use a real Luanti client.

Verify:

- Automatic arrival and stationary dwell.
- Opportunity to board and disembark.
- Automatic departure after the minimum duration.
- Automatic reversal at terminal stations.
- Independent passenger camera and native attachment behavior.
- Offline reservation preservation.
- Passenger restoration during automatic operation.
- Explicit Stop during restoration.
- Mixed freight/passenger service taking longer than the minimum duration.

Verify that Minimum Stop Time does not require passengers to remain connected.

### 46. Autonomous freight verification

Run unattended Coal and Biofuel freight services.

Include:

- At least three stations.
- A loading station.
- An unloading station.
- Integrated compatible refueling.
- Multiple complete cycles.
- Intermediate station stops.
- Shared tracks.
- Opposing train travel.
- Mixed wagon types.
- Cold existing mapblocks.
- Station contention.

Use the new Automatic Service and timed policies rather than relying on obsolete departure-condition implementations.

Verify actual delivered cargo and exact fuel conservation.

### 47. Persistence and failure verification

Restart during:

- Logical queue waiting.
- Unloading.
- Loading.
- Refueling.
- Minimum-stop waiting.
- An active timeout window.
- A closed service window.
- A blocked departure.
- Automatic travel.

Verify:

- Preserved FIFO arrival order.
- Preserved service phase.
- No repeated unloading after loading began.
- Preserved remaining time.
- No offline catch-up.
- No duplicated cargo or fuel.
- No reopening of expired service windows.
- No stale service claim authorizing transfers.

Exercise confirmed write rejection and ambiguous checkpoint fencing at relevant transitions.

### 48. Integration and balancing measurements

Measure representative railway logistics scenarios.

Record:

- Freight transferred per second.
- Actual station dwell duration.
- Time waiting for station service.
- Complete journey duration.
- Cargo delivered per round trip.
- Fuel expenditure per journey.
- Effect of multiple trains sharing stations.
- Railway scheduler median, p95 and worst callback duration.
- Existing-data requests.
- Activation leases.
- Checkpoint overhead.

Compare with relevant previous verification baselines when the workload is equivalent.

Do not fabricate universal performance improvements.

Do not change equipment parameters solely to improve a benchmark.

Report balance observations separately for future approval.

### 49. Regression verification

Run affected existing suites for:

- Railway Core.
- Shared tracks.
- Local Travel.
- Manual Route.
- Coal Locomotive.
- Biofuel Locomotive.
- Freight minecarts.
- Passenger Minecart.
- Station T1.
- Station T2.
- Fluid transfer recovery.
- Railway timetables.
- Railway freight.
- Storage and conveyor integration.
- Maploading limits.
- Tier 1 and Tier 2 progression.

Update tests intentionally superseded by the new service semantics.

Do not report obsolete condition assertions as newly passed without adapting them to the approved behavior.

Preserve unrelated test coverage.

### 50. Documentation and ROADMAP

Create:

```text
Task 10.1i.5.md
tests/tier2p10/railway_integration/README.md
```

Update:

- `ROADMAP.md`
- `docs/architecture/railway.md`
- `docs/architecture/core.md`
- `docs/architecture/storage.md`
- Relevant fluid architecture sections.
- `docs/architecture/README.md`
- Relevant verification indexes.
- `AGENTS.md` where new persistent service invariants require documentation.

Correct the ROADMAP description that currently lists Full Cargo, Empty Cargo, Fuel Target and Wait for Time as separate automatic departure conditions.

Document:

- Unified Automatic Service.
- Consist-wide unloading priority.
- Sequential cargo phases.
- Concurrent refueling.
- Automatic completion on ordinary resource limitations.
- The three mutually exclusive timing policies.
- Minimum passenger dwell.
- Logical FIFO service queues.
- Intentional rolling-stock overlap.
- Preserved opposing traffic.

Keep the remaining development sequence:

| Task | Description |
|---|---|
| 10.1i.5 | Unified Station Service, Logical Queues and Railway Integration |
| 10.1j | Railway Integration and Acceptance |
| 10.2 | Technology Progression Audit |
| 10.3 | Tier 2 System Integration |
| 10.4 | Tier 2 Balance |
| 10.5 | Performance and Persistence Verification |
| 10.6 | Final Tier 2 Acceptance and Freeze |

Mark Task 10.1i.5 complete only after implementation and verification.

### 51. Acceptance criteria

Task 10.1i.5 is complete when:

1. Automatic stops use one unified service lifecycle.
2. Unloading has consist-wide priority.
3. Loading begins only after unloading is finished.
4. The unloading phase cannot restart during the same visit.
5. Refueling operates concurrently.
6. Ordinary resource limitations finish service.
7. Technical failures remain subject to existing recovery guards.
8. Automatic, Timeout and Minimum Stop Time policies work.
9. Timeout and minimum duration cannot coexist.
10. No automatic train-side transfers occur after timeout.
11. Minimum passenger stops work without artificial cargo or fuel requirements.
12. Waiting trains acquire service in logical FIFO order.
13. Queue order and service progress survive orderly restart.
14. Existing shared and opposing train movement remains intact.
15. No physical queue or collision system is introduced.
16. Cargo and fuel accounting remain exact.
17. Autonomous freight and passenger workflows pass verification.
18. Architecture and ROADMAP accurately describe the new behavior.

Report actual test commands, engine and game versions, static checks, server tests, native-client verification, performance measurements and remaining limitations.

Do not fabricate test evidence.

### 52. Next task

After acceptance, proceed to planning:

**Task 10.1j — Railway Integration and Acceptance**

Do not automatically begin implementation of the next task.

Do not push without separate instructions.