# Coal Locomotive fuel balance

[Verification and commands](README.md) · [Biofuel fuel balance](../biofuel_locomotive/fuel_balance.md)

The production scheduler adds 0.60 units per geometric node for the locomotive and 0.15 for each wagon. Each vehicle's own center interval uses the multiplier for its direction on each rail segment. The multipliers are 1 on level track, 2 uphill and 0.5 downhill. One Coal Lump adds 400 units and the capacity is 20 lumps. A liter of Ethanol uses the same numerical denomination of 400 units within its own vehicle. At equal wagon counts and grades, Coal uses three times as many fuel units per node as Biofuel. At their respective cruise speeds, Coal uses 1.5 times as many fuel units per hour.

## Analytical reference

| Wagons | Level units/node | Nodes per Lump | Lumps per hour at 4 nodes/s |
| ---: | ---: | ---: | ---: |
| 0 | 0.60 | 666.67 | 21.6 |
| 1 | 0.75 | 533.33 | 27.0 |
| 2 | 0.90 | 444.44 | 32.4 |
| 4 | 1.20 | 333.33 | 43.2 |

An ideal 45° round trip with rise `H` consumes `H * sqrt(2) * (0.60 + 0.15 * wagons) * 2.5 / 400` lumps. At 2,048 elevation nodes the four-wagon reference is 21.722 lumps, above the 20-lump capacity. The offline fixture evaluates both legs with the full slope interval and its vehicle offsets. Fractional coal-equivalent values refer to energy consumption. Inventory exchanges use whole items.

| Rise (nodes) | One wagon (lumps) | Four wagons (lumps) |
| ---: | ---: | ---: |
| 128 | 0.849 | 1.358 |
| 256 | 1.697 | 2.715 |
| 512 | 3.394 | 5.431 |
| 1,024 | 6.788 | 10.861 |
| 2,048 | 13.576 | 21.722 |

## Measured freight smoke run

Luanti 5.18.1. Five unoccupied freight trains started with 8,000 units each. The 12-node-rise configuration used 64-node flat rail lines, two 12-node climbs and a 24-node climb. Both grade routes included level approaches. The fixture computed separate independent edge-overlap distances for each vehicle on every sampled move. It checked the observed balance against the analytical debit and asserted that every wagon conserved its exact starting cargo. It checked a two-second stationary wait before departure and restarted while the trains were moving. The first boot loaded 111 existing block requests, and the second loaded 323. Both had zero leases and zero calls to `core.forceload_block`. The post-restart scheduler sample reported a 3.006 ms median, 8.115 ms p95 and 31.934 ms maximum.

| Rise | Wagons | Round-trip distance | Coal equivalent spent | Final units + credit | Observed travel time (s) | Observed map wait (s) |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 0 | 1 | 121.700000 | 0.228188 | 7908 + 0.725000 | 40.678 | 3.037 |
| 0 | 4 | 110.000000 | 0.330000 | 7868 + ≈0 | 55.660 | 8.095 |
| 12 | 1 | 155.641126 | 0.307737 | 7876 + 0.905195 | 90.726 | 13.374 |
| 12 | 4 | 143.941126 | 0.457279 | 7817 + 0.088312 | 105.014 | 21.363 |
| 24 | 4 | 177.882250 | 0.584558 | 7766 + 0.176624 | 145.343 | 33.713 |

Travel time includes sampled waits and service acceleration. It omits the server-off interval and the first partial sampling interval around restart. Effective speeds for the five rows were approximately 2.99, 1.98, 1.72, 1.37 and 1.22 geometric nodes/s respectively. These are isolated-world observations with concurrent trains and the shared existing-data budget. The registered cruise caps were independently observed in the native mixed-consist runs.

The fresh Biofuel run on the 12-node-rise fixture used 0.102579 L with one wagon and 0.152426 L with four. Coal spent 0.307737 and 0.457279 lumps on the same distances, exactly three times the respective Biofuel unit costs. The two-client mixed-consist Coal run used 214.225076 units on the graded tunnel. The earlier Biofuel measurement for the same geometry was 71.408359 units. The concurrent freight fixture settings and resulting map waits differed between the measured runs. [Biofuel fuel balance](../biofuel_locomotive/fuel_balance.md#runtime-measurement)

## Measured deep freight

The cold-map fixture built two 512-node inclines and a 1,024-node incline with level approaches at both ends. The same run included the two horizontal round trips as controls. All groups waited with their full fuel load before dispatch, and the original planned mid-dispatch restart restored each saved integer and fractional balance. The first boot recorded 873 existing-data loads, including route compilation, and zero forced activations.

| Rise | Wagons | Round-trip distance | Coal equivalent spent | Final units + credit | Observed travel time (s) | Observed map wait (s) | Effective speed (nodes/s) |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 512 | 1 | 1,569.854688 | 3.622300 | 6551 + 0.079980 | 1,151.952 | 187.699 | 1.363 |
| 512 | 4 | 1,558.154688 | 5.760580 | 5695 + 0.767968 | 1,342.530 | 292.281 | 1.161 |
| 1,024 | 4 | 3,006.309376 | 11.191160 | 3523 + 0.535936 | ≈2,704.091 | ≥625.608 | ≈1.112 |

All three round trips matched the independent per-vehicle reference. The one-wagon train retained 2 cargo items and each four-wagon train retained 10. The extra level approaches account for the difference from the ideal grade-only values. The previous Biofuel trips on the same 512-node routes used 1.207433 L and 1.920193 L. The Coal trips consumed three times the respective Biofuel units and had lower effective travel speeds. The historical 1,024-node Biofuel run carried eight wagons and consumed 5.572180 L over 2,990.709 nodes. [Prior Biofuel deep-run data](../biofuel_locomotive/fuel_balance.md#runtime-measurement)

The final continuation recorded 543 loads of existing map data, zero leases and zero forced activation calls. Its railway scheduler reported a 3.192 ms median, 7.836 ms p95 and 39.489 ms maximum.

## Measurement limits

The 1,024-node train continued its descent with the dispatcher disconnected. The original fixture timeout then shut down the server cleanly at route coordinate 522.833. The continuation boot used a copy of that saved world and verified the exact checkpoint balance of 3,852 units plus 0.5579868830298648 credit. The final timing uses the last available fixture counters from before shutdown and excludes the down interval. That leaves a brief sampling gap, and cumulative map-load and scheduler totals from the original return process are unavailable. The runner now allows a longer timeout for the Coal profile.
