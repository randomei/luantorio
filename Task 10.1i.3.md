## Goal and scope

Implement two blocks in `randomei/luantorio` for automated freight transport: a loader fills freight minecarts at one station, and an unloader empties them at another. The route must run without the owner connected. Preserve existing timetable, manual control, and access rules. Station T2, ethanol refueling, new rails, and general train balancing are out of scope.

## Before implementation

Inspect the current checkout and preserve unrelated changes. Start with [AGENTS.md](https://github.com/randomei/luantorio/blob/main/AGENTS.md), the [railway architecture](https://github.com/randomei/luantorio/blob/main/docs/architecture/railway.md), the [Storage API](https://github.com/randomei/luantorio/blob/main/docs/architecture/storage.md), and the [timetable verification report](https://github.com/randomei/luantorio/blob/main/tests/tier2p10/railway_timetables/README.md). Check the current contracts in `railway_inventory.lua`, `railway_stations.lua`, `railway_timetables.lua`, and `api_storage.lua`. Reuse existing APIs and extend them only where the transfer requires guarantees they do not provide.

## Blocks and operating parameters

- Register `luantorio:minecart_loader` and `luantorio:minecart_unloader`. Use these working parameters: Tier 1, 1×1×1 node, 0 FE, a four-slot buffer, and up to 16 items per second between a device and a minecart. Actual throughput with a conveyor or storage block is limited by that connection. Do not accrue transfer credits during idle time or server downtime.

- Follow the station placement convention for orientation. Automatically bind each device to the rail immediately in front of it. Do not require a Factory Wrench or manual links to stations, minecarts, or timetables. Measure the cart's position along the actual track, with a working tolerance of ±0.55 nodes. Support T1 and T2 freight minecarts; ignore locomotives and passenger minecarts. In each pass, assign at most one device per cart and one cart per device. Prefer the closest eligible match and break ties deterministically. Handle reverse Shuttle legs and never select a cart on an adjacent track.

- The loader accepts plain items from a Cache, Strongbox, or T1/T2 Conveyor into its buffer and transfers them to the cart. The unloader moves plain items from the cart into its buffer and outputs them to a Cache, Strongbox, or T1/T2 Conveyor. The external side may fill or drain the buffer without a train present. Respect existing logistics orientation and input/output rules, and preserve the exact remainder on partial transfers.

- Provide three modes: `Any Item`, `Selected Item` (one item type), and `Disabled` (pause automatic transfers and retain the buffer). Do not move stacks with wear or custom metadata. Preserve buffer contents when the filter changes. Apply existing ownership and protection rules to controls and manual buffer operations.

- Approved recipes (one output each, one horizontal row of the crafting grid): `luantorio:conveyor` / `default:chest` / `luantorio:item_input_port` for the Minecart Loader, and `luantorio:item_output_port` / `default:chest` / `luantorio:conveyor` for the Minecart Unloader. These use existing Tier 1 components. The originally proposed regular Loader and Unloader items were absent from the live registry; the replacement ingredients were approved on December 18, 2026. Verify recipe resolution, exact ingredient consumption and Tier 1 reachability.

## Station service, timetable behavior, and diagnostics

- Transfer cargo between a device and a cart only when the consist is stopped and holds a valid station service claim. Before writing, revalidate live map data, device identity and orientation, consist, track, station, ownership, and protection. Stop transfers when the train departs, loses its service claim, or live data becomes unavailable. A replacement block at the same position must not inherit a pending operation.

- Keep `Full Cargo` and `Empty Cargo` scoped to all freight carts in the consist. `Empty Cargo` is satisfied as soon as the last cargo item reaches the unloader buffer; departure need not wait for the buffer to drain. Keep the existing manual departure command. Timed waits, owner commands, and refueling keep their existing behavior. Refueling and cargo transfer may run in parallel.

- If a cargo condition is holding the train and transfers are not progressing, show the affected cart and an actionable reason in the existing UI: no eligible device, filter mismatch, stack with wear or metadata, no input cargo, or a full output buffer. Do not weaken the wait condition or bypass it with automatic departure.

## Persistence and performance

Give device buffers stable identities and store them in the railway checkpoint alongside wagon cargo. Commit a transfer between two checkpoint-owned inventories as one coordinated update. On a confirmed rejection, leave both states unchanged. If the outcome is uncertain, fence the affected transfer until it can be reconciled; do not retry blindly. Caches, Strongboxes, conveyors, and player inventories may persist separately. Use the existing validation and reconciliation mechanisms and do not assume cross-domain crash atomicity. Removing or replacing a device must not lose or duplicate its buffer contents or transfer them to the new placement. Reuse the shared scheduler, bounded loading of existing map data, and lookups near the serviced consist. Do not add a global block scan, map generation, or permanent route force-loading.

## Acceptance tests

1. In a disposable world, run an unattended Shuttle between a loading and an unloading station. Use a mixed consist with T1 freight, a passenger cart, and T2 freight. Verify parallel transfer, both directions, no service for the passenger cart, and no transfer to a moving train. Remove one device: the train must identify the unserved cart. Restore the device and verify that service resumes without manual linking.

2. Test direct Cache/Strongbox connections and T1/T2 conveyors, the 16 items/s cap, partial acceptance, filtering, and a full buffer. Plain ore transfers; a special stack stays unchanged and blocks `Empty Cargo` until removed manually. If the buffer accepts the last cargo item, the train may depart even when downstream storage is full. If the buffer cannot accept it, the item stays in the cart.

3. Inject a confirmed wagon-to-buffer write rejection and compare both exact snapshots before and after. After a successful transfer, restart the server and reconcile item counts across the cart, buffer, and external storage. Separately test an uncertain write outcome, ownership or protection changes, replacement at the same position, and two trains competing for service. Do not present an orderly restart as a crash test.

4. Use a real Luanti client to verify placement and orientation of both blocks, filter controls, buffer access, and the wait reason shown to the player. Run relevant station, timetable, and logistics regressions. Run `msgfmt --check` on any modified catalogs.

## Deliverables

Provide the code and tests, updated architecture documentation, and a verification report under `tests/tier2p10/` modeled on Task 10.1i.2. Include commands, Luanti and game versions, static/server/native-client coverage, and any untested cases. Update `ROADMAP.md` to reflect the actual result; do not mark the task complete until the required checks pass. Leave later tasks untouched and do not push without separate instructions.
