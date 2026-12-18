# Task 10.1i.5 verification

The unified station service, timing policies and FIFO queues were tested on disposable SQLite worlds on December 18, 2026 using Luanti 5.18.1, LuaJIT 2.1.1795877850 and Minetest Game release 38214. Connected fixtures used actual Luanti clients and PlayerRefs. Native input checks used X11 and Xvfb. [Specification](../../../Task%2010.1i.5.md) · [Railway architecture](../../../docs/architecture/railway.md)

## Service, timing and persistence

| Scope | Observed result |
| --- | --- |
| Service without freight or fuel | Single Journey, Repeat Timetable and Shuttle completed empty or incompatible-fuel stops. The timetable matrix also exercised partial cargo and a mixed Biofuel consist. |
| Consist-wide priority | Both locomotive types hauled T1 freight, passenger and T2 freight wagons. The T1 cargo was removed before the T2 loader started. A second unloader opposite the loader received zero of the newly loaded freight. A rejected phase checkpoint retained unloading and the still-empty T2 wagon. Restart in loading continued only that phase. |
| Partial service | Two loaders operated concurrently. At the unloading station a full buffer and a mismatched filter ended service with 16 and 64 items still aboard. Clearing storage and changing the filter during the remaining minimum dwell did not reopen transfers. The following visit drained the eligible plain cargo and preserved the marked ItemStack for exact manual recovery. |
| Availability and absence | The availability fixture withheld rear map data from a full unloader. The train remained in unloading with its cargo intact and no loading into the other wagon. After the data became readable, a full unloader, disabled unloader, disabled refueling and confirmed removed device permitted completion. The finite Cache supplied seven items and the train carried its original four items to the destination. The removed device's four orphaned items remained in its checkpoint across restart. |
| Timing policies | The offline production-cursor fixture passed all eight timing cases from section 43 at 0.25-second resolution and checked bounded clock advancement, phase and timeout write rejection, and closure. Live services used zero-, one- and three-second timeouts and minimum dwells from one to sixty seconds. The editor rejected a policy with an extra timeout field. |
| Hard timeout and blocked departure | Restart in an active one-second timeout retained both the cargo stage and remaining duration. In two runs the Coal train unloaded 14–15 of 32 items and the Biofuel train loaded 15 items before departure. Three Coal Lumps and 3.8347–3.8425 L were supplied respectively. A zero-second timeout on an empty locomotive preserved the full available coal buffer on blocked departure, Resume and restart. |
| Concurrent refueling | Integrated Coal and Ethanol supplies operated during freight service. A station refueling-only fixture with a three-second timeout measured 3.743 L/s with a partial tank. Station T1 verified the whole-lump capacity limit. The T2 fixture preserved fractional balance and verified that ethanol arriving during a closed minimum dwell stayed in the station. |
| FIFO | Three trains sharing one timetable arrived from both directions. The original incumbent retained exclusive fuel service, and two waiters held their full 14-second minimum timers. Pausing and resuming the earlier waiter placed it behind the third train. After restart the three acquired service in the saved order. No waiting train gained fuel or used its timer before handoff. |
| Passenger Shuttle | A real client disembarked and reboarded during a three-second minimum dwell, remained attached when the train reversed and departed automatically, and retained its reservation across an offline leg and reconnect. Stop during restoration preserved the numeric leg and cursor. The Passenger Minecart native-key regression separately verified independent camera movement, boarding/exit protections, menu control and moving exit. Mixed freight/passenger trains also operated unattended with a one-second minimum and longer freight service. |
| Recovery | Confirmed and ambiguous paired cargo writes, a rejected unloading-to-loading checkpoint, a rejected explicit departure, an ambiguous service/departure checkpoint, protected track, revoked interact privilege and track repair were exercised. An ambiguous checkpoint stayed fenced on restart. Station T2 receipt reconciliation, failed pipe debit and ambiguous pipe write also passed. |
| Legacy migration | The offline fixture covered all five legacy conditions. It verified that Wait for Time retains its original duration and remaining time as a minimum, and Manual Departure converts to Automatic Service with execution paused. Other conditions became Automatic Service. |

The prior condition-based assertions have been replaced in the timetable, freight and Station T2 fixtures. Their individual reports retain historical results with a link to this verification.

## Autonomous freight and measurements

The mixed-fleet fixture used the same three-station Shuttle for a Coal Locomotive and a Biofuel Locomotive, each pulling a T1 freight wagon, a passenger wagon and a T2 freight wagon. The loading station supplied both fuels, a middle station had a zero-second timeout, and the third station unloaded the T2 wagons. The fixture restarted during loading. Both trains completed two trips including the return to the loading station, without connected players after restart. Each delivery contained 64 items. At the end 256 items were accounted for at the receiving Cache and unloader. Both initial fuel balances plus the entire 12 Coal Lump/12 L Ethanol station supplies reconciled with propulsion cost to within 0.000001 fuel units. The competing trains shared track, traveled in opposite directions and contended for the loading station.

| Measurement | Coal | Biofuel |
| --- | ---: | ---: |
| First observed loading dwell after restart, including any queue time | 5.564 s | 13.655 s |
| First observed loading rate | 10.065 items/s | 12.164 items/s |
| Second loading dwell, including queue time | 6.066 s | 9.763 s |
| Second loading rate | 10.639 items/s | 11.707 items/s |
| Second loading departure minus first loading departure (one round trip) | 32.562 s | 29.988 s |
| Cargo delivered per round trip | 64 | 64 |
| Cumulative fuel use through first delivery | 14.3325 units | 7.9275 units |
| Fuel use between the first and second deliveries | 25.305 units | 8.435 units |
| Total fuel spent through second return, including initial approach | 52.290 units | 20.580 units |
| Time from restart to second return | 64.152 s | 66.840 s |

The first Coal loading sample started partway through the loading phase because of restart. The loading rate includes scheduler timing and other activities during that phase. The measured throughput is affected by the normal four-item external container exchange per 0.25-second interval, available map data and contention.

The separate FIFO run logged the incumbent's first already-progressed dwell at restart and the next two acquisitions at 15.167 s and 34.584 s. Both waiters had a 14-second policy with full remaining time until acquisition. These values include time spent waiting for service after restart and the normal scheduler and map validation delays.

| Workload | Median/p95/worst railway callback | Existing-data requests/loads | Active leases |
| --- | ---: | ---: | ---: |
| Mixed fleet, two full cycles after restart | 5,750/15,380/25,501 µs | 464/183 | 0 |
| Three-train FIFO after restart | 365/2,733/10,533 µs | 327/133 | 0 |
| Native timetable fixture, two trains before restart | 335/2,991/5,457 µs | 6/2 | 0 |
| Unattended repeat after restart | 974/3,042/9,078 µs | 262/125 | 0 |
| Updated timetable matrix | 1,118/5,807/17,583 µs | 117/30 | 0 |

The mixed fleet recorded 801 successful railway checkpoints after restart, approximately 7,013 bytes for the final serialized record and a mean of 513.87 µs per successful checkpoint. Timing includes serialization and the engine StorageRef call, with engine disk flushing occurring independently.

After the final availability and diagnostic changes a second mixed-fleet run reached both server PASS markers with the same 256 items and exact fuel costs. It recorded round trips of 32.205 and 29.427 seconds, median/p95/worst callbacks of 6,436/14,616/33,393 µs, 447 requests, 182 loads, no leases, and 802 checkpoints averaging 680.13 µs. The wrapper was terminated at the end of the run with status 143 after the server logged its final assertions and shutdown. The complete earlier runner exited zero.

The earlier Task 10.1i.2 cold-repeat fixture measured 573/2,167/9,239 µs, 242 requests, 115 loads and zero leases. Its total route distance was approximately 114.27 nodes, comparable to this run (114.27 nodes and 68.561905079 fuel units, four reversals). Scheduler median and p95 were higher in the current sample and the worst callback was slightly lower. The mixed fleet has a different workload and no directly comparable historical baseline. The measurements support the existing equipment rates for these scenarios. Contention and frequent checkpoints can increase station dwell and scheduler cost, which should be considered during later integration and balance testing.

## Reproduction

Run from the repository root with Lua, Luanti, Minetest Game, Python Xlib and Pillow installed. Supply a path to Xvfb if necessary. Use fresh output directories for each command.

```bash
lua tests/tier2p10/railway_integration/policies.lua
lua tests/tier2p10/railway_core/routes_test.lua

FREIGHT_TEST_FLEET=true bash tests/tier2p10/railway_freight/run.sh /tmp/i5-cycles
FREIGHT_TEST_FLEET=true FREIGHT_TEST_TIMEOUT=true bash tests/tier2p10/railway_freight/run.sh /tmp/i5-mix-timeout
FREIGHT_TEST_AVAILABILITY=true bash tests/tier2p10/railway_freight/run.sh /tmp/i5-availability
TIMETABLE_TEST_QUEUE=true bash tests/tier2p10/railway_timetables/run.sh /tmp/i5-fifo
TIMETABLE_TEST_MATRIX=true bash tests/tier2p10/railway_timetables/run.sh /tmp/i5-matrix
TIMETABLE_TEST_NATIVE=true bash tests/tier2p10/railway_timetables/run.sh /tmp/i5-native
TIMETABLE_TEST_FAULTS=true bash tests/tier2p10/railway_timetables/run.sh /tmp/i5-pass
FREIGHT_TEST_NATIVE=true bash tests/tier2p10/railway_freight/run.sh /tmp/i5-freight-native
FREIGHT_TEST_UNCERTAIN=true bash tests/tier2p10/railway_freight/run.sh /tmp/i5-freight-uncertain
bash tests/tier2p10/railway_station_t1/run.sh /tmp/i5-station-t1
bash tests/tier2p10/railway_station_t2/run.sh /tmp/i5-station-t2
STATION_T2_INTERMEDIATE=true bash tests/tier2p10/railway_station_t2/run.sh /tmp/i5-t2-timeout
STATION_T2_DOCKED=true bash tests/tier2p10/railway_station_t2/run.sh /tmp/i5-t2-dwell
STATION_T2_DOCKED=true STATION_T2_OFFLINE=true bash tests/tier2p10/railway_station_t2/run.sh /tmp/i5-t2-offline
STATION_T2_DOCKED=true STATION_T2_NATIVE=true bash tests/tier2p10/railway_station_t2/run.sh /tmp/i5-t2-native
STATION_T2_RECEIPT=true bash tests/tier2p10/railway_station_t2/run.sh /tmp/i5-t2-receipt
STATION_T2_UNCERTAIN=true bash tests/tier2p10/railway_station_t2/run.sh /tmp/i5-t2-uncertain
```

Other fresh regression runs passed the Railway Core `geometry`, `shared`, `freight`, `faults` and `native` suites, both locomotive motion matrices at depth 12, Minecarts, Passenger Minecart including native camera and controls, the integrated Tier 1/2 industry fixture and maploading lease limits.

```bash
for suite in geometry shared freight faults native; do
    bash tests/tier2p10/railway_core/run.sh "$suite" "/tmp/i5-core-$suite"
done
BIOFUEL_TEST_DEPTH=12 bash tests/tier2p10/biofuel_locomotive/run.sh /tmp/i5-biofuel
BIOFUEL_TEST_DEPTH=12 RAIL_TEST_COAL_ENGINE=true bash tests/tier2p10/biofuel_locomotive/run.sh /tmp/i5-coal
bash tests/tier2p10/minecarts/run.sh /tmp/i5-minecarts
PASSENGER_NATIVE_KEYS=true bash tests/tier2p10/passenger_minecart/run.sh /tmp/i5-camera
bash tests/tier2p10/run.sh industry
bash tests/tier2p10/run.sh core
bash tests/tier2p9_7/run.sh limits
```

The progression graph reached all 20 checkpoints through 768 recipe and infrastructure edges. The Lua syntax check, English and Russian catalog compilation and Git whitespace checks were also executed.

The original disposable evidence includes these directories and log files. The runners accept an output path so subsequent runs can preserve their own evidence.

| Fixture | Recorded path |
| --- | --- |
| Two full mixed-fleet cycles | `/tmp/i5-cycles`, `/tmp/i5-accept-fleet` |
| Active timeout, restart and partial operations | `/tmp/i5-mix-true`, `/tmp/i5-verified-timeout` |
| Availability and orphan-buffer recovery | `/tmp/i5-availability2` |
| FIFO and zero timeout | `/tmp/i5-fifo` |
| Timetable matrix, native editor and passenger recovery | `/tmp/i5matrix`, `/tmp/i5native`, `/tmp/i5-pass` |
| Native freight and uncertain paired write | `/tmp/i5-verified-native`, `/tmp/i5-verified-uncertain` |
| Station T1 and T2, timed and receipt checks | `/tmp/i5-railway_station_t1`, `/tmp/i5-railway_station_t2`, `/tmp/i5t2-INTERMEDIATE`, `/tmp/i5t2-DOCKED`, `/tmp/i5-offline`, `/tmp/i5t2-RECEIPT`, `/tmp/i5t2-UNCERTAIN`, `/tmp/i5-accept-station` |
| Passenger controls | `/tmp/i5-camera` |
| Progression, industry and lease limits | `/tmp/i5-final-progression.log`, `/tmp/i5industry.log`, `/tmp/i5limits.log` |

Visual review of the native client captures included `/tmp/i5-capture/wait_reason.png` showing service completion and remaining minimum dwell on the locomotive Route page and `/tmp/i5-accept-station/station-controls.png` showing the Station T2 fuel controls and waiting-train count. The native editor and passenger fixtures also recorded their interaction evidence.

## Verification boundaries

The fixtures cover orderly restart, deterministic in-memory fault injection and ModStorage readback. Independent engine save domains still require the existing recovery and reconciliation rules after an abrupt interruption. The controlled clock matrix simulates service durations at a fixed scheduler interval. Actual railway callback intervals and bounded map validation account for the differences in the live timings.

The larger locomotive depth matrix, complete agriculture suite and a prolonged railway stress run with many stations and trains remain outside these fresh runs. Legacy condition conversion was exercised with the real cursor module and an in-memory checkpoint fixture. A pre-change production world migration was not separately replayed. Native camera controls were checked with the passenger regression rather than during the exact timetable minimum-dwell fixture.

## Planning inputs for Task 10.1j

The next integration and acceptance task can use this mixed-fleet scenario as its baseline. Its proposed acceptance checks include end-to-end freight and passenger operation in a larger representative factory, a migrated earlier world, long-running contention on cold and active tracks, and native player workflows with both locomotive and wagon tiers. The scheduler and station dwell measurements above provide a reference for later balance work.
