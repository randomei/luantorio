# Biofuel Locomotive verification

Luanti **5.18.1** with Minetest Game **release 38214** was the main test environment. Server and client fixtures used disposable worlds. [Survival workflow and transaction contract](../../../docs/architecture/railway.md#biofuel-locomotive) · [Fuel balance](fuel_balance.md) · [Farm balance](farm_balance.md)

## Production setup

The Ethanol Engine stacks to 99. The locomotive item stacks to one and is empty when first placed. Both use the approved ordinary 3×3 crafts. The Standard Farming progression fixture traced 20 checkpoints and 760 registered recipe and infrastructure edges. Both new items were reachable through the existing industrial chain. The interaction fixture checked the exact craft outputs and the English and Russian descriptions.

The production OBJ includes its wheelsets, steel chassis, engine panels, exhaust, fuel cap and both coupler points. The registered lower chassis envelope is 0.90 × 0.72 × 0.42 nodes. Separate boxes cover the 0.94 × 0.906-node running board, the larger engine cover and the exhaust. Axle sample separation is 0.80 nodes, the endpoint reserve is 0.55 nodes and the coupling pitch is 1.95 nodes. The exhaust reaches the same rail-relative height as the passenger backrest. The unit-scale entity uses Luanti's 10 OBJ units per node. The same rail-relative pose feeds drawing, terrain clearance and coupling. A rigid wheelbase can briefly separate from one rail at a grade break. The placement profile and swept geometry retain the existing terrain margin. [Production profile](../../../biofuel_rolling_stock.lua) · [Asset generator](../../../tools/generate_biofuel_locomotive.py) · [Luanti 5.18.1 rail surface rendering](https://github.com/luanti-org/luanti/blob/5.18.1/src/client/content_mapblock.cpp#L1609-L1649)

The resized model rebuilt byte-for-byte, with 1,080 triangles and 624 exported vertices inside the registered body and wheel volumes. The Luanti 5.18.1 production geometry fixture passed 160 mixed-consist sweeps and 24 wheel-contact poses. A native client displayed the vehicle alongside the passenger cart and the other production stock.

Placement checks for both engine types ran with connected Luanti 5.18.1 clients. A player standing in the spawn space received the rail clearance message and kept the exact item. A physical entity with object collisions enabled blocked placement and preserved the item. Switching the entity's object collisions off let the same placement succeed. The reported track also passed these checks in a disposable copy using its installed companion mod.

## Offline, dedicated server and native client

| Scope | Executed coverage |
| --- | --- |
| Offline Lua 5.5 and LuaJIT | Structured schema, invalid coefficients, uniform level/uphill/downhill consumption for 0/1/4/8 wagons, engine on either end, both travel directions, mixed grades, edge crossings, 1–4,000 movement subdivisions, exact exhaustion, affordable partial distance, zero movement and the legacy constant model. Costs were checked by independent edge intersections. |
| Native client survival | Actual client input crafted both items from supplied ingredients, selected two rails with the Factory Wrench, compiled the route, placed the item, opened the body formspec, refueled, dispatched, service-braked, reversed, recovered a canister, confirmed residual disposal and retrieved one item. Completed on level track and a 45° incline. |
| Server callbacks with a connected client | Rejected too-short, protected, obstructed, unreserved and out-of-reach placement. Rejected stale item, projection, viewer and generation. Covered full inventories, worn and customized canisters, active dispatch, coupled or fueled retrieval, exact canister return, capacity at 18,000 units plus fractional credit, failed railway checkpoint with inventory restored, and injected failed rollback with a persisted hold. |
| Two native clients with production engine and fixture cargo and passengers | Completed a graded Drill T2 tunnel route at 8 nodes/s on level track and 4 nodes/s on grades, in both directions. The attached players retained the wagon pitch and yaw, reached a 45° pitch and retained 20/20 health. A widened level bend also passed in both directions. Cargo remained at 93 items on both routes. The trips matched the independent fuel calculations. |
| Native model views | Inspected level, ascent, descent, a grade break and a bend. The treads meet the standard flat and sloped rail surface to within the modeled normal clearance. The leading axle can briefly show a wider gap at the upper grade break. |
| Production geometry matrix | 160 route sweeps across four cardinal orientations, both travel directions, level track, 45° climbs and descents, grade transitions and widened bends. Configurations included one vehicle and occupied consists of two, five and nine vehicles with the longitudinal test seat. Peak budget use was 14,815 of 24,000. The fixture also checked 608 exported vertices against the registered bounds and 24 uniform wheel-contact poses. |
| Production stop and fault recovery at a 0.13 s server step | Missing support blocked before moving, with no fuel debit. Repair, service braking, affordable partial travel, a stationary out-of-fuel hold and explicit cargo-transfer fencing and restart passed on level track and a 45° incline. The incline held its exact coordinate after exhaustion. |
| Railway checkpoint write faults with a native client | A throw before writing preserved the previous balance. A throw after writing accepted the exact candidate by readback. An unexpected but valid checkpoint during Refuel left the returned empty canister in its written slot, recorded the exact inventory and fuel values, and fenced railway operations in-process and after orderly restart. |
| Final production freight restart | One-, four- and eight-wagon trains completed the 32-, 32- and 64-node-rise round trips after a mid-dispatch restart. Exact fuel and cargo matched the independent calculation throughout. After restart the shared railway used 106 existing-data loads and zero leases, with callback median 1.19 ms and p95 6.17 ms. |
| Deep freight round trips | One and four wagons completed 512-node-rise round trips after an orderly restart, using 1.207433 L and 1.920193 L. Eight wagons completed a 1,024-node-rise round trip after resuming from the last checkpoint, using 5.572180 L. All cargo and effective fuel balances matched the independent reference. The interruption left a gap in map-wait and callback timing for the return leg. |
| Direct forced-activation counter | A separate 12-/24-node-rise restart run measured zero calls to `core.forceload_block` and zero active leases. The deep fixture also reported zero active leases. |
| Existing railway core | Route module, 120 longitudinal and 16 transverse geometry sweeps, two-client graded passenger, cold eight-wagon freight restart and transfer-fault suites passed with constant-rate stock. The freight run finished with 180 existing-data loads and zero leases. |
| Other server regressions | Biofuel core, restart and Farming Redo tests, tunnel mining and restart, agriculture core, restart and natural timing, industry progression, conveyor timing and scale, and Quarry plus Filter Splitter core passed. |
| Optional dependencies | A disposable Minetest Game variant with Carts and player_api omitted booted successfully. The locomotive item remained registered, the compatible track registry was empty, and boarding reported `passenger_model_unavailable`. |

Client captures and server logs stayed in disposable output directories. The native click runner omits screenshots by default. Both fixture wagon types remain test-only.

Delegated work covered survival interactions, production modeling, independent review and checkpoint fault verification. The review findings on ambiguous writes and fractional credit are covered by the final fault and fuel tests.

## Reproduce

Use the repository root as the working directory. Supply the available Xvfb binary through `XVFB` where necessary and use a unique `LUANTI_TEST_PORT` when running fixtures concurrently.

```sh
lua tests/tier2p10/biofuel_locomotive/fuel_test.lua
luajit tests/tier2p10/biofuel_locomotive/fuel_test.lua
python3 -m tools.generate_biofuel_locomotive --check
RAIL_TEST_PRODUCTION_ENGINE=true bash tests/tier2p10/railway_core/run.sh geometry
bash tests/tier2p10/biofuel_locomotive/run_interactions.sh
bash tests/tier2p10/biofuel_locomotive/run_checkpoint_faults.sh
BIOFUEL_CLICK_TEST=level bash tests/tier2p10/biofuel_locomotive/run_interactions.sh
BIOFUEL_CLICK_TEST=incline bash tests/tier2p10/biofuel_locomotive/run_interactions.sh
RAIL_TEST_PRODUCTION_ENGINE=true bash tests/tier2p10/railway_core/run.sh native
RAIL_TEST_PRODUCTION_ENGINE=true RAIL_TEST_LAYOUT=bend bash tests/tier2p10/railway_core/run.sh native
RAIL_TEST_PRODUCTION_ENGINE=true RAIL_TEST_SERVER_STEP=.13 bash tests/tier2p10/railway_core/run.sh faults
RAIL_TEST_PRODUCTION_ENGINE=true RAIL_TEST_LAYOUT=uphill RAIL_TEST_SERVER_STEP=.13 bash tests/tier2p10/railway_core/run.sh faults
bash tests/tier2p10/biofuel_locomotive/run.sh
BIOFUEL_TEST_DEPTH=32 bash tests/tier2p10/biofuel_locomotive/run.sh
```

The verification fixtures supply their rails, player staging and test wagons. The production commissioning workflow uses standard Carts-compatible tracks.

## Coverage limits

The existing Railway Core report still records gaps for native travel on a single route combining a bend with grades, reconnect after continuing dispatch, and restarting with passengers aboard. Its exhaustive delayed-step and collision-box cases, 5/10/25-train benchmark, 32/64 nodes/s stress cases, contention with Quarry data loading and abrupt process termination remain separate from this locomotive verification. The locomotive inventory and railway crash window is covered by targeted write-fault injection and the documented manual reconciliation procedure. [Railway Core coverage limits](../railway_core/README.md#coverage-limits)
