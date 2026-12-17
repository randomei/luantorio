# Railway core verification

> Task 10.1h.3 supersedes this document’s passenger movement geometry and disconnect and reconnect requirements. The earlier results below remain historical. [Task 10.1h.3](../../../Task%2010.1h.3.md)

[Railway architecture](../../../docs/architecture/railway.md) · [Task 10.1g](../../../Task%2010.1g.md)

All recorded runtime checks used Luanti 5.18.1 with Minetest Game release 38214 on disposable singlenode worlds. The repository runner creates the railway fixture, links the current Luantorio mod, and writes its world under the supplied output directory. Set `XVFB=/path/to/Xvfb` for the native-client runs when no display is available. The commands below were run from the repository root. No screenshots were produced for this task.

## Shared tracks and unassigned rolling stock

Verified on Luanti 5.18.1 with Minetest Game release 38214 in disposable SQLite worlds. The shared-track fixture placed both vehicle types without a route, parked a minecart on a single rail and pushed it after connecting a perpendicular track. An empty-hand locomotive punch moved a physical entity with no damage and no fuel use. A powered locomotive passed through a parked minecart. The fixture rejected both local and named-route placements at the parked minecart's center. The slower and faster contacts delivered 4 and 11 damage. In-memory checks against the production railway code also verified that local Start followed a sneak-placed Coal Locomotive's facing and that a parked Coal Locomotive started on a perpendicular track extension.

Two commissioned routes used the same starting rail. The fixture selected a route through the locomotive formspec handler, started and stopped the locomotive, and used the Factory Wrench to remove one route after replacing the clicked rail with Brake Rail. Every assigned group kept its position and resources when unassigned. The other route record remained available, the deleted route could be commissioned again, and an orderly restart preserved the parked locomotive's position and fuel. The native client click fixture also passed route selection, starting and stopping. Fresh regressions covered both locomotive fuel interfaces, the native minecart workflow, saved cargo quarantine, and the graded passenger route.

The Factory Wrench **Take** fixture used a connected player and the live rolling-stock interactions. Each of the five production vehicles returned exactly one item. A repeated submission returned no extra item. A worn cargo stack, an occupied passenger seat and fuel in either locomotive each prevented retrieval until cleared.

The local-loop regression checked that a 12-rail loop is read in both directions without duplicate rails. In Luanti 5.18.1, the native projection's right-click callback coupled a cart behind a locomotive whose saved local path ended before the rail needed for the cart. The same operation passed on a disposable copy of the reported world, with the original locomotive position preserved.

```bash
lua tests/tier2p10/railway_core/routes_test.lua
bash tests/tier2p10/railway_core/run.sh shared
BIOFUEL_CLICK_TEST=level bash tests/tier2p10/biofuel_locomotive/run_interactions.sh
```

The shared fixture measures physical Lua entity impacts. Direct player impacts and third-party rolling-stock integrations were outside the executed coverage. [Railway controls and contracts](../../../docs/architecture/railway.md)


## Results

| Scope | Result |
| --- | --- |
| Route module Lua suite | Passed. Standard Carts rails and aliases, missing tracks, grades, turns, reverse discovery, brake limits, live topology and support, shared positions, parallel routes, overlapping route restoration, maximum route length, and cancellation. |
| Server geometry suite | Passed 120 longitudinal sweeps, with 2, 5 and 9 vehicles in both travel directions over straight, continuous 45-degree ascent, continuous descent, mixed level/grade transitions, and one widened level bend. The layouts were tested in all four cardinal orientations. Sixteen additional transverse-seat sweeps passed on the experimental profile. These are geometry solver checks against generated node fixtures, not client observations. |
| Native client at 4 nodes/s | Passed mixed four-vehicle consist, including two attached riders, uphill and downhill movement, reverse travel, seat exclusivity, safe exit, unchanged rider HP, and retained cargo. Peak logged speed was 4.0 nodes/s. |
| Native client at 8 nodes/s | Passed the same graded route and passenger checks. Peak logged speed was 8.0 nodes/s. |
| Native client at 16 nodes/s | Passed the same graded route and passenger checks at the experimental speed band. Peak logged speed was 16.0 nodes/s. |
| Native client through a widened bend | Passed in both directions at up to 8.0 nodes/s. The reported pitch was zero for this level bend. |
| Cold autonomous freight restart | Passed with nine vehicles, no connected client after restart, 189 existing-data loading calls, zero maploading activation leases, exact endpoint arrival, and cargo conservation. |
| Existing subsystem regressions | Industry progression, tunnel mining, Biofuel, conveyor throughput, LV energy, and Quarry/Filter Splitter suites passed. The Quarry rerun followed registration of the railway dig observer through the mining API. |
| Railway failure and transaction recovery | Passed missing support beneath the second vehicle, service braking, fuel exhaustion, and a two-boot external transfer. A failure after the external write kept both endpoints held. Explicit reconciliation preserved the 4,893-item total. |
| Native passenger interruptions | Passed a protection-blocked exit, lost parent, foreign attachment, explicit reconnect and reboarding, stale-seat rejection, death and respawn. The ordinary exit restored standing geometry and preserved an unrelated eye-height edit. |
| Native 16-node/s grade stress | Passed a separate experimental profile with both grade and level caps set to 16. Peak measured speed reached 16 nodes/s with a wagon pitched to 45 degrees. Both passengers remained attached at 20 HP and freight retained 93 items through forward and reverse journeys. |

Native speed runs report attached riders at 20 HP each and the freight wagon retaining 93 test items through forward and reverse journeys. The fixture verifies the native sitting collision box and eye height during travel. It also checks that the player remains attached to the same wagon projection throughout each journey.

The direct longitudinal passenger profile uses a wagon-local origin of `(0, -0.325, -0.20)`, with local yaw zero and a compact cushion and footrest. The actual attached player mesh and furniture inherit the wagon transform. The clearance solver sweeps that pitched geometry and separately checks the eye and environmental hazards. Luanti 5.18.1 skips ordinary player collision while attached. Its client camera uses the attached parent's position plus the eye-height offset. The seated collision box is still checked as a live player property and the full standing box is validated for exit. Treating the inactive seated collision box as a solid terrain obstacle at the wagon origin rejects otherwise clear 2×3 ascent and descent samples. In the counterfactual +X layouts the inactive box first reaches the uphill roof at arclength 1.146 and the downhill tread at arclength 1.641. The actual pitched mesh and eye envelope cleared both. The seated box still probes hazards at the engine's parent position, while the standing box governs exit clearance. [Luanti 5.18.1 attached player movement](https://github.com/luanti-org/luanti/blob/5.18.1/src/client/localplayer.cpp#L210-L218) · [Attached player camera origin](https://github.com/luanti-org/luanti/blob/5.18.1/src/client/camera.cpp#L298-L350)

The transverse profile is an experimental secondary fixture. Its 16 passing geometry sweeps do not qualify it for production registration. The 1.40-node compact-spacing experiment cleared one straight 0.40-node geometry window only. It has not been admitted as a passenger profile.

## Reproduction

Run the route module fixture and the dedicated server geometry fixture:

```sh
lua tests/tier2p10/railway_core/routes_test.lua
bash tests/tier2p10/railway_core/run.sh geometry /tmp/luantorio-railway-geometry
```

Run native clients at the three requested speed bands and through the widened bend:

```sh
RAIL_TEST_SPEED=4 bash tests/tier2p10/railway_core/run.sh native /tmp/luantorio-railway-4
RAIL_TEST_SPEED=8 bash tests/tier2p10/railway_core/run.sh native /tmp/luantorio-railway-8
RAIL_TEST_SPEED=16 bash tests/tier2p10/railway_core/run.sh native /tmp/luantorio-railway-16
RAIL_TEST_LAYOUT=bend RAIL_TEST_SPEED=8 bash tests/tier2p10/railway_core/run.sh native /tmp/luantorio-railway-bend
RAIL_TEST_SPEED=16 RAIL_TEST_GRADE_SPEED=16 bash tests/tier2p10/railway_core/run.sh native /tmp/luantorio-railway-grade-stress
RAIL_TEST_LAYOUT=bend RAIL_TEST_PASSENGER_FAULTS=true bash tests/tier2p10/railway_core/run.sh native /tmp/luantorio-railway-passenger-faults
```

Run the autonomous restart and transfer recovery fixtures.

```sh
bash tests/tier2p10/railway_core/run.sh freight /tmp/luantorio-railway-freight
bash tests/tier2p10/railway_core/run.sh faults /tmp/luantorio-railway-faults
```

The runner prints the server test summary. When using Xvfb, preserve the output directory to inspect `server.log`, `rail_dispatch.log`, and `rail_rider.log`.

The captured geometry run measured median/p95 sweep callback costs of 0.888/4.497 ms for two vehicles, 2.503/8.037 ms for five vehicles, and 4.185/13.755 ms for nine vehicles. The largest observed geometry budget use was 24,571 units. In a separate 50-window static comparison, the research strict solver measured 0.845 ms median and 2.712 ms p95. The current relaxed solver measured 0.315 ms median and 2.473 ms p95. This comparison changes the profile and solver together, so it does not isolate the effect of allowing decorative overlap.

Route compilation on a 90-rail graded native fixture took approximately 52 ms and serialized to 6,648 bytes. A 117-rail run took 53.6 ms and 8,706 bytes. The 176-rail fault fixture compiled in 102.5 ms and serialized to 10,946 bytes. The cold run resumed near arclength 8.70 and reached 158.85 about 97 seconds after boot. Its average progress was about 1.55 nodes/s with a peak of 8.0 nodes/s. This fixture crosses two mapblock boundaries along most of its length and repeatedly reads cold blocks without retaining activation leases.

`lua tests/tier2p10/railway_core/routes_test.lua benchmark` measured compile CPU time in an in-memory node fixture. The 128/1,024/8,192/16,384-rail cases took approximately 5/47/281/587 ms with elevation changes of 64/512/2,048/0 nodes. These runs exclude disk loading and native clients. The server and fixture timings cover a subset of the full task matrix.

## Coverage limits

The recorded runs do not complete every Task 10.1g acceptance test. In particular, native client verification has gaps for a bent graded route, reconnect after dispatch continues, and reconnect after a server restart with passengers aboard. The server suites leave every delayed-update duration, every node collision-box type, the 5/10/25-train benchmark, the 32/64 nodes/s stress bands, concurrent Quarry load contention, an abrupt SIGKILL of the production railway store, and the full existing-subsystem matrix unverified.

The transfer fixture induced an adapter error after a real external write in a separate file. Its fresh-boot delivery verified the durable source debit before making that write and kept the external credit locked until explicit reconciliation. The test established recovery from an interrupted callback. Cross-store power loss and abrupt process termination remain unverified.

No production rolling stock, survival recipes, stations, automatic switches, electrification, or new rail nodes are provided by this core task.
