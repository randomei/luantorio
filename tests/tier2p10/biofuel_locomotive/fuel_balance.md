# Biofuel Locomotive fuel balance

One liter of Ethanol represents 400 fuel units. One sealed canister transfers 2,000 units, and the 50 L tank holds a total of 20,000 units. The integer balance and prepaid fractional credit together represent available fuel. The scheduler spends that total only as a vehicle moves over a verified rail interval. Its consumption adds the locomotive's 0.20 units per node and each wagon's 0.05 units per node, applying 1× on level track, 2× uphill and 0.5× downhill independently below each vehicle.

## Theoretical travel

| Wagons | Level units/node | Level L/1,000 geometric nodes | Level L/hour at 8 nodes/s |
| ---: | ---: | ---: | ---: |
| 0 | 0.20 | 0.500 | 14.4 |
| 1 | 0.25 | 0.625 | 18.0 |
| 4 | 0.40 | 1.000 | 28.8 |
| 8 | 0.60 | 1.500 | 43.2 |

The 45° analytical round-trip formula is `rise * sqrt(2) * level_units_per_node * (2 + 0.5) / 400`. A 512-node rise gives 1.131 L, 1.810 L and 2.715 L for one, four and eight wagons. Real routes add level approaches, stop at legal parking coordinates and use the exact positions beneath the train.

## Runtime measurement

The two-native-client graded tunnel trip covered 185.639106 geometric nodes of consist travel with three attached test wagons. It spent **71.408358544 units**, or **0.178521 L**, with 0.591641456 prepaid units remaining. The two legs reached 8 nodes/s on level track and 4 nodes/s on grades. The independent edge calculation matched the final authoritative balance. The graded fixture included a Powered Rail, a Brake Rail and ordinary rails.

The same consist covered 164.10 nodes on the widened level bend round trip and spent **57.435 units** or **0.143588 L**. The fractional credit was 0.565 units. The bend reduced speed while keeping the level fuel multiplier.

The deep freight fixture compiles three independent routes with stone support and open clearance, loads the test wagons, dispatches all three trains and shuts the server down cleanly during outbound movement. Restart uses the saved route, ordered consist, cargo, integer fuel and prepaid credit. A dispatcher client stays at spawn with no role in map activation. The fixture authorizes the return leg at each destination using the ordinary dispatch API. It computes the reference against all route edges before comparing cargo and fuel on each sample. It records wall time with the server running, sampled waiting-for-map time, existing-data loads and callback timing.

On the final code, shorter round trips with 32-, 32- and 64-node rises spent 0.146773 L, 0.223137 L and 0.481011 L for one, four and eight wagons. The measured expenditure matched the route-edge calculation with the saved integer and fractional balances after restart. The callback median was 1.19 ms, the p95 was 6.17 ms, and the maximum was 11.25 ms after restart. The fixture logged 106 existing-data loads after restart and zero active leases.

On the longer run, all three trains completed both legs after the planned restart. The eight-wagon train climbed 1,024 nodes and resumed from a second checkpoint on the return leg.

| Wagons | Uphill / downhill distance | Total geometric distance | Fuel | End credit | Active-world elapsed time | Sampled map wait | Effective speed | Cargo retained |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 1 | 724.077 / 724.077 | 1,569.855 | 1.207433 L | 0.026660 units | 608.592 s | 92.508 s | 2.579 nodes/s | 2 items |
| 4 | 724.077 / 724.077 | 1,558.155 | 1.920193 L | 0.922656 units | 689.560 s | 151.134 s | 2.260 nodes/s | 10 items |
| 8 | 1,448.155 / 1,448.155 | 2,990.709 | 5.572180 L | 0.127968 units | ≈1,493.4 s | ≥293.363 s | ≈2.003 nodes/s | 44 items |

The first server boot recorded 878 existing-data loads, including route compilation. The original process was interrupted on the eight-wagon return leg. The continuation used a copy of the saved world at 746.898 geometric nodes. Only fixture counters were seeded from completed-leg logs and the last checkpoint time. Railway records and balances came from the saved checkpoint. The final verification compared both legs against the independent edge calculation and checked every wagon's cargo. The elapsed estimate includes the reconstructed interval before the interruption and excludes time while the server was down. Map-wait time is a lower bound because the interrupted interval lost live samples. Data-load totals and callback measurements for that interval are unavailable.

The continuation recorded 470 existing-data loads and zero active leases. Railway callback median was 1.21 ms, p95 was 6.40 ms and the maximum was 22.28 ms. A separate instrumented 12-/24-node-rise restart run counted zero forced activation calls.

For comparison, sustaining the observed schedules without additional station dwell would use about 7.14, 10.02 and 13.43 L/h, or 14.28, 20.05 and 26.86 Wheat per running-world hour. Real schedules with additional manual loading or stationary waits use less per hour.
