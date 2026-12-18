# Task 10.1i.2 verification

The results below describe the original task. The current fixture uses [unified service and timing policies](../railway_integration/README.md).

The fixtures use disposable SQLite worlds on Luanti 5.18.1 with Minetest Game release 38214. The connected workflows use real Luanti clients and PlayerRefs. Only the native input run drives mouse and keyboard events through X11. The other timetable formspec checks submit fields through the registered server callbacks.

[Task specification](../../../Task%2010.1i.2.md) · [Timetable architecture and Lua APIs](../../../docs/architecture/railway.md#timetables-and-automatic-dispatch)

## Observed results

| Scope | Evidence |
| --- | --- |
| Native controls | A mouse click opened the timetable editor from a displayed Station T1 form. Native keyboard input created a named timetable. A right-click on the visible Coal Locomotive opened its controls. Native clicks opened **Route**, assigned the compiled timetable and started automatic operation. The fixture opened the original Station T1 form through its node callback. |
| Editor and compiler | Created a UTF-8 timetable with formspec punctuation and two separate stations sharing the same display name. Exercised stale form tokens, detached snapshots, adding, removing and reordering stops, default 10-second and configured waits, the 3,600-second limit, and duplicate rejection. Cancelled a live job, rejected disconnected stations and a closed loop, and preserved a previously compiled path after a failed refresh. Used an unsorted station order with both physical extremes in intermediate entries. Rejected assignment from an unrelated line. |
| Shared paths and dispatch | Two Coal Locomotives used one compiled timetable and retained separate progress. One adopted exact docking and the other approached from the opposite direction. Contention preserved the waiting train's full timer and prevented refueling before service. Owner Stop paused a dwell and service-braked a moving train. Resume retained the expected leg. An explicit override bypassed the wait after service, and an injected confirmed write rejection preserved the previous cursor and claim. |
| Unattended Repeat Timetable | Resumed an active Coal leg on an orderly restart without a connected client. Completed two cycles over four scheduled stations in the order B, A, D, C and passed an unscheduled station. Verified each exact stopping coordinate, four reversals, paused second-train progress, and distance-based fuel expenditure. The combined balance of both trains and the station accounted for every transferred Coal Lump and fractional unit spent in motion. |
| Single Journey and conditions | A mixed Biofuel consist revisited an intermediate station. Full Cargo honored per-item stack limits and wear and metadata. Empty Cargo waited for the customized tool to be removed. Assignment rejected cargo conditions on a locomotive without freight capacity. A 50 percent refuel target used the actual fractional balance and waited at an incompatible Station T1. The final manual stop completed once and released service. |
| Coal condition | An empty bunker and disabled refueling held the train. Reenabling service delivered one complete Coal Lump. The locomotive departed at practical fullness with fractional credit, remaining tank space smaller than one lump, and one Coal Lump still in the bunker. |
| Shuttle and maintenance | Ran two-, three- and four-station sequences without repeated terminal stops. The eight-wagon Biofuel consist rejected a short shuttle and traversed an eligible one. Splitting a paused train kept the timetable with the locomotive and left the detached wagons without an execution. Reset parked one shuttle at entry one without affecting the other. The owner then switched the reset train to a manual route. Station rotation and replacement invalidated old references. Recompilation fenced the old cursor. An unused timetable path was reclaimed while paths still used by parked consists and manual routes remained available. |
| Restart of station waits | One boot restored an active timer, a contended train, an incompatible-fuel wait, a manual departure wait and a completed journey. Only the train that reacquired service continued its timer. The repeat fixture also restored a paused timer without counting downtime. |
| Passengers and failures | A real client reconnected to its native seat while an automatic leg was in progress. Stop during restoration preserved the destination and cursor and kept the train parked after attachment. Missing rail blocked the original leg, and repair allowed resumption. A protected destination and revoked owner privilege stopped execution from advancing. An injected indeterminate automatic departure fenced the checkpoint immediately and on restart. |

## Measurements

These samples include the whole railway scheduler. The median and p95 use its last 512 samples. The worst timetable visit time includes a full eligible consist check before yielding to the next pass. The offline repeat included about 114.27 geometric nodes after the restart checkpoint and about 68.56 fuel units of exact post-checkpoint travel cost.

| Sample | Median and p95 scheduler callback | Worst scheduler callback | Timetable visits and worst timetable callback | Compiler time | Data requests and loads | Activation leases |
| --- | --- | --- | --- | --- | --- | --- |
| Two Coal trains sharing a timetable before restart | 409 µs and 1,342 µs | 2,311 µs | 33 and 1,700 µs | 11,505 µs | 8 and 2 | 0 |
| Cold, unattended repeat after restart | 573 µs and 2,167 µs | 9,239 µs | 418 and 4,339 µs | No compilation | 242 and 115 | 0 |
| Condition matrix with an eight-wagon shuttle and concurrent trains | 838 µs and 4,297 µs | 21,335 µs | 407 and 6,175 µs | 61,268 µs | 106 and 28 | 0 |
| Restoration of multiple station waits | 349 µs and 1,536 µs | 1,702 µs | 60 and 638 µs | No compilation | 198 and 33 | 0 |

The fixture used four rail positions per compiler slice to expose progress and cancellation. The cold repeat used a four-second map unload setting and no connected client after the restart. Frequent unloads caused visible preparing pauses in the logical trip, with zero activation leases. These measurements cover the tested worlds and mix of rolling stock.

## Reproduction

Run from the repository root with Luanti, Minetest Game and Xvfb. Set `XVFB` to an installed executable if it is outside `PATH`. Native mouse and keyboard checks also require Python Xlib and Pillow. Use new output directories.

```sh
TIMETABLE_TEST_NATIVE=true bash tests/tier2p10/railway_timetables/run.sh /tmp/timetable-native
TIMETABLE_TEST_MATRIX=true bash tests/tier2p10/railway_timetables/run.sh /tmp/timetable-conditions
TIMETABLE_TEST_FAULTS=true bash tests/tier2p10/railway_timetables/run.sh /tmp/timetable-faults
```

Fresh regressions passed the offline route and fuel modules, Coal production geometry and core faults, shared track and Local Travel, the Station T1 three-boot fixture, graded Biofuel freight and restart, native Minecart slot interactions, passenger reconnect and pass-through, and the shared maploading capacity limit. Both gettext catalogs passed `msgfmt --check`.

```sh
lua tests/tier2p10/railway_core/routes_test.lua
lua tests/tier2p10/biofuel_locomotive/fuel_test.lua
RAIL_TEST_COAL_ENGINE=true bash tests/tier2p10/railway_core/run.sh geometry
RAIL_TEST_COAL_ENGINE=true bash tests/tier2p10/railway_core/run.sh faults
bash tests/tier2p10/railway_core/run.sh shared
bash tests/tier2p10/railway_station_t1/run.sh
BIOFUEL_TEST_DEPTH=12 bash tests/tier2p10/biofuel_locomotive/run.sh
bash tests/tier2p10/minecarts/run.sh
bash tests/tier2p10/passenger_minecart/run.sh
bash tests/tier2p9_7/run.sh limits
```

## Verification boundaries

The fixtures used level timetable paths and one controlled protection adapter. The Biofuel regression covered graded rail with the shared manual movement solver. Timetable registry saturation, long-running scheduler load at the maximum number of active consists, the full unavailable-map timeout, and third-party protection providers were outside this run. Most timetable editing and the cargo and fuel setup used server-driven PlayerRef calls. The native run exercised editor entry, creation, assignment and Start. Cargo loaders and Station T2 Ethanol delivery remain separate planned tasks.
