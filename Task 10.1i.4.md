## Objective

Implement `luantorio:railway_station_t2` in `randomei/luantorio`. A Tier 2 station accepts Ethanol from the existing fluid network and refuels a docked Biofuel Locomotive directly, without portable canisters or FE. It retains all Tier 1 station and coal-refueling behavior. Support the same named-station, manual-route and timetable workflows. Leave freight-device recipes, fleet balancing (10.1i.5), and general railway acceptance (10.1j) out of scope.

## Baseline and approved design

Read [AGENTS.md](https://github.com/randomei/luantorio/blob/main/AGENTS.md), the [approved Station T2 design in Task 10.1i.1](https://github.com/randomei/luantorio/blob/main/Task%2010.1i.1.md), the [railway architecture](https://github.com/randomei/luantorio/blob/main/docs/architecture/railway.md#stations), and the [fluid architecture](https://github.com/randomei/luantorio/blob/main/docs/architecture/fluids.md). Inspect the current checkout and preserve unrelated changes. Task 10.1i.3 freight behavior is already runtime-verified; its recipes are a separate open issue and must not be changed here.

- **Block:** Tier 2, 1×1×1; zero FE. Front: automatic association with adjacent rail; rear: existing coal input; right: Ethanol-only fluid input relative to the station’s facing. No fluid output face. Keep the existing naming, ownership, protection, service, and placement/rotation rules.

- **Coal:** 99 lumps, up to 4 lumps/s to the Coal Locomotive using existing behavior. **Ethanol:** 200 L, up to 4 L/s to the Biofuel Locomotive. Its existing tank remains 50 L; do not change capacity, fuel economy, or canister exchange.

- **Crafting:** one station from the approved shaped recipe. Top row: Reinforced Plate / Brass Tube / Reinforced Plate. Middle: Bearing / Railway Station T1 / Steel Impeller. Bottom: Reinforced Plate / Fluid Tank / Reinforced Plate. Resolve the real registered IDs and confirm all ingredients and the output are obtainable in Tier 2. Crafting the T2 item from a T1 item does not convert an installed station or inherit its ID, stop references, or saved resources.

- **Model:** use the approved single-block industrial frame with an open coal bunker, rear conveyor opening, vertical Ethanol tank, central right-facing brass socket and front control panel. Reuse the standalone Station T1 generator and review the exported model, texture, inventory icon, selection and collision bounds in all four orientations.

## Fluid intake and docked refueling

1. Register the right-side input with the shared fluid endpoint scheduler. Accept only integer liters of `ethanol`, using shared budgets and topology checks. Budget this input at up to 4 L/s as a working design value; upstream limits still apply (for example, a normal Fluid Tank outputs at 2 L/s). Intake may fill the station while no train is present. Reject wrong fluid, wrong side, full capacity, invalid topology, stale references, or denied access without debiting the source. Refresh connections on placement, rotation, load and removal; old endpoint references must not target a replacement.

2. Reuse the existing station service claim. Transfer only to the compatible locomotive in the stopped, currently serviced consist. Revalidate live station identity, orientation and route marker, consist generation, service claim, ownership and protection before committing. A second train waiting for service must not refuel. Keep existing pause/stop, departure, restart, and manual override semantics; cargo service and refueling may proceed together when both are eligible. Use bounded existing-data loading, the shared schedulers, and no elapsed-time catch-up or banked throughput after a blocked transfer.

3. Keep the pipe interface integer-liter, but support partial-liter **station-to-locomotive** transfers to avoid a `Fuel target: 100%` stall when the train has less than one liter of free space. Use the existing fuel representation (400 units/L plus the existing fractional credit). Debit exactly the amount credited, carry any station remainder, and never round the locomotive balance up or discard the difference. Incoming pipe transfers still require space for a whole liter. Preserve the existing timetable percentage comparison and coal denomination rule. Report actionable waits, including empty Ethanol buffer, incompatible station, unavailable map data and service contention; an already-met fuel target still permits departure.

## Persistence and player interaction

Keep both station balances under the authoritative railway station placement identity. Commit station-to-locomotive debits and credits in the same railway checkpoint. On a confirmed rejection, preserve both prior balances; on an uncertain outcome, fence and reconcile rather than replay blindly. The pipe network is a separate persistence domain: inspect `api_fluids.lua` and `api_fluid_transfer.lua`. Do not assume that the generic sequential source/target writes are transactional across the pipe network and railway checkpoint. Use or add a guarded handoff that can detect stale references, handle confirmed failures without resource loss, and fence uncertain outcomes without duplicate transfer. Document remaining abrupt-crash limits rather than claiming atomicity across engine save domains.

Show station tier, both balances and current service status in the station UI. Ethanol enters only through the right-side pipe. There is no fluid-network export or filling from portable canisters. Keep the existing coal controls.

The owner may transfer the exact available Ethanol balance into a selected nearby stationary, authorized Biofuel Locomotive up to its free capacity, even without the station's rail approach. The owner may fill one standard empty fuel canister with 5 L using the guarded inventory exchange. When the exact positive remainder is strictly below 5 L, allow explicit disposal after confirming the shown balance and rechecking it at commit.

Refuse normal digging until both buffers are empty at their saved precision and unresolved transfers are settled. If live map data confirms the old placement has been externally replaced or removed, retire its complete coal and Ethanol buffers, including any fractional remainder, after reconciling pending transfers. An unavailable map retains the record until verification. A new placement has its own ID and starts empty.

## Acceptance tests

1. In a disposable world, craft T2 from registered items, inspect its faces, and test all four horizontal orientations. Verify an idle station fills from a valid pipe, caps at 200 L, and rejects Water, Creosote, wrong-side connections and stale references without fluid loss. Verify both the 4 L/s station-port budget and an upstream-limited case. Cover normal removal, exact manual transfer, canister exchange, the disposal threshold, and complete retirement of both buffers on confirmed external replacement or removal, including a sub-liter remainder.

2. Verify a T2 station services a Coal Locomotive at the existing rate and a Biofuel Locomotive at up to 4 L/s without FE or canisters. Cover an empty station, two competing consists, an approaching or departing train, revoked protection, and concurrent freight exchange. Re-run T1 coal and timetable regressions, including the T1 incompatibility message for a Biofuel Locomotive that still needs fuel.

3. Run an unattended Biofuel Shuttle with a T2 fuel stop and a `100%` Fuel target. Start with a fractional locomotive balance and less than 1 L of free tank space. Verify exact top-off, departure, conservation at the unit/credit precision, and an intermediate percentage target. Restart while docked and while traveling; verify no offline transfer and no duplicated debit. Use a known baseline with all monitored fuel balances and the train’s fuel burn accounted for.

4. Exercise confirmed write rejection and uncertain writes at both boundaries (pipe→station and station→locomotive). Check exact pre-/post-state, revalidation after recovery, and no blind retry. Distinguish injected failures and orderly restart from an abrupt process exit. Use a real Luanti client to inspect the crafted block, orientation, connection, balances and wait message.

## Deliverables

Return implementation, focused automated fixtures and a verification report in `tests/tier2p10/railway_station_t2/`. Document public contracts and limitations in the relevant architecture docs, add `Task 10.1i.4.md`, and update `ROADMAP.md` to reflect what was actually verified. Record commands, engine/game versions, static vs. server vs. native-client coverage, and any unverified cases. Do not mark the task complete before the required checks pass. Do not push without separate instructions.
