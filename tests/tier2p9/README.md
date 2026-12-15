# Tier 2 Task 09 verification

Conveyor T2 and Conveyor Lift T2 use the same virtual transport scheduler as T1. Both move at 8 blocks/s, hold one item per physical block and use no FE. Belts and lifts connect directly within a tier. Caches, strongboxes, machines, Splitters and Mergers can serve either tier through their existing faces and limits. [Architecture and crafting recipes](../../Luantorio%20Technical%20Architecture.md#4-tiered-virtual-conveyor-pipelines)

## Run the checks

These fixtures use disposable Minetest Game worlds with Luanti 5.18.1. The server suites use one loopback port per invocation. The scale cases can retain separate worlds for inspecting the SQLite records. The screenshot fixture needs Xvfb, software OpenGL, Pillow, Python Xlib and the English and Russian locales.

```bash
for suite in timing isolation machines restart; do
    bash tests/tier2p9/run.sh "$suite" || exit
done
LUANTI_TEST_TIER=1 bash tests/tier2p9/run.sh scale
LUANTI_TEST_TIER=2 bash tests/tier2p9/run.sh scale
python tools/generate_transport_t2.py
python tests/tier2p9/capture.py /tmp/luantorio-t2-client
```

Set `LUANTI_TEST_PORT` to an available loopback port and `LUANTI_TEST_LOG` to retain the server log. `LUANTI_TEST_WORLD` accepts a disposable world directory. To reproduce the legacy check, run `legacy-save` against a world loading the pre-Task-09 mod. Copy that world, switch its Luantorio dependency to the current mod, and run `legacy-restore` against the copy. The verification also edited one saved straight line into the older `flow_dir` format. `LUANTI_TEST_XVFB` selects the Xvfb executable for captures.

## Timing and throughput

The controlled test stepped the shared queue simulator in 50000 μs increments. For lengths of 1, 2, 8, 40 and 100 blocks it checked the 125000 μs logical phase, exact ready timestamps, queue capacity and delivery at the first eligible pass. A full ready queue released one item after a simulated 300-second stall and refilled in the same pass. No output was granted on the next 50 ms pass.

The live fixture let all lines fill before sampling for 60 seconds with independently stocked caches and free output space. The world used a 50 ms dedicated server step.

| Fixture | Sample duration | Belts at 1, 8, 40 and 100 blocks | Lifts at heights 2 and 8 |
| --- | ---: | --- | --- |
| Pre-change T1 snapshot | 60.052 s | 238 items per line | 237 items per lift |
| Shared scheduler T1 | 60.008 s | 237 items per line | 237 items per lift |
| Shared scheduler T2 | 60.008 s | 480 items per line | 480 items per lift |

Live source debits matched the reported deliveries per sample. The full runs also checked conservation against final queue occupancy. T2 reached approximately **8 items/s on a one-block belt and two-block lift**, as well as longer paths.

## Connections and recovery

- The isolation fixture checked the exact crafts, hidden variants and drops, registered tier data, forbidden cross-tier insertion through both public and low-level paths, straight feeder priority and side-load timing. Tail, side and context-free T2 offers shared one admission slot. Both tiers rejected lift placement above and below the other tier without using the held stack.
- Both tier directions reject direct offers. The server fixture kept an item on a T1 belt aimed into T2, then delivered it once after the exit was replaced with T1. The client fixture showed a loaded T2 line blocked by T1. Wrench reversal respected protection on the entire belt path. Retiering a belt salvaged its old item instead of admitting it into the new queue.
- An external change made a T2 lift column mixed. Its original queue stopped and both ports closed. Repair restored its queue once. The fixture then reversed it, rotated one endpoint and split the column while conserving stored items.
- T1 and T2 exchanged items indirectly through an ordinary Cache, Splitter and Merger. The Merger retains its existing latches and 250 ms output interval. The test did not add transition nodes or change junction production rates.
- A real pre-change world preserved T1 curve members, two belt items, a descending lift with an item, its endpoint orientations and a Merger latch. An older `flow_dir` line expanded without losing its item. A two-start T2 test rebased in-flight arrivals, preserved lift direction and retained a blocked lift's item. Timestamp recovery granted no offline transfers.
- T2 belts delivered to the Electric Constructor, Crusher, Smelter, Solid-Fuel Generator and the formed ports on the Coke Oven, Advanced Alloy Furnace, Coal Power Plant and MV Assembler. The fixture seeded finished stacks to check output routing independently of production. It tested invalid port faces, a customized Strongbox stack and the Forge's manual-only input. A separate live Assembler fixture using T2 belts and two Coal Power Plants delivered **five Gearboxes in 60.3 seconds**, including startup.

## Comparative server samples

The x86-64 test host reported an Intel Core i7-11700K. Each scale used 1, 10 or 100 independent 100-block lines with a cache at each end. The index matched the physical member count. Each supplied sample began with 50 ready queue items per line and stocked sources. Blocked samples started with full destinations and full queues. Measurements below sum individual queue-simulation calls within each pass. They exclude the rest of the server step.

| Members | Tier | Idle mean / p95 | Supplied mean / p95 / max | Blocked mean / p95 | One-line rebuild | Whole-set save |
| ---: | --- | ---: | ---: | ---: | ---: | ---: |
| 100 | T1 | 0.252 / 0.558 ms | 0.399 / 0.915 / 1.053 ms | 0.320 / 0.527 ms | 1.576 ms | 0.228 ms |
| 100 | T2 | 0.318 / 0.642 ms | 0.385 / 1.176 / 1.525 ms | 0.229 / 0.383 ms | 1.052 ms | 0.280 ms |
| 1,000 | T1 | 1.042 / 2.591 ms | 1.570 / 3.786 / 4.206 ms | 1.583 / 4.029 ms | 0.550 ms | 1.226 ms |
| 1,000 | T2 | 0.904 / 1.486 ms | 2.113 / 7.578 / 8.206 ms | 1.487 / 3.353 ms | 0.597 ms | 1.683 ms |
| 10,000 | T1 | 7.622 / 11.392 ms | 11.779 / 21.393 / 28.605 ms | 9.479 / 20.954 ms | 0.391 ms | 11.403 ms |
| 10,000 | T2 | 6.216 / 9.548 ms | 6.818 / 21.011 / 23.192 ms | 6.752 / 11.633 ms | 0.333 ms | 11.552 ms |

There were 25 passes in each supplied and blocked sample and in the two smaller idle samples. The 10,000-member idle window captured seven T1 passes over 0.312 seconds and six T2 passes over 0.258 seconds after setup. In the 10,000-member supplied windows, T1 admitted 500 and delivered 2500 in 1.239 seconds while draining its preseeded ready queue. T2 admitted and delivered 1000 in 1.251 seconds. Final occupancy was 3000 for T1 and 5000 for T2. Both retained all 10,000 entries when blocked. The corresponding SQLite conveyor records held 1,369,636 bytes for T1 and 1,372,036 bytes for T2. No cosmetic items remained immediately after the final blocked sample.

These are single short samples. The supplied values include artificially ready backlog and measure CPU cost under that workload. The 60-second run above measures sustained transport. No scale conclusions are drawn about client FPS or about layouts with 10,000 lift members.

## Client and regression evidence

The actual Luanti client showed animated T2 guards and treads, both corner variants, upward and downward lift sections, incompatible adjacent belts, a working storage bridge and the bilingual recovery form. The fixture confirmed cosmetic item speeds of 4 and 8 blocks/s. In both language sessions a real client shift-click recovered all four displayed items from the jammed queue. The renderer reuses the established turn meshes. The lift guide nodeboxes retain the original outer collision and selection footprint. [Straight belts](../../screenshots/conveyor-t2-straight.jpg) · [Both curves](../../screenshots/conveyor-t2-curves.jpg) · [Tier isolation](../../screenshots/conveyor-t2-tier-isolation.jpg) · [Lift up](../../screenshots/conveyor-t2-lift-up.jpg) · [Lift down](../../screenshots/conveyor-t2-lift-down.jpg) · [Storage bridge](../../screenshots/conveyor-t2-storage-bridge.jpg) · [English recovery](../../screenshots/conveyor-t2-info-en.jpg) · [Russian recovery](../../screenshots/conveyor-t2-info-ru.jpg)

Lua syntax, both localization catalogs, T1 logistics, all five Coal Power Plant suites and the archived Alloy Furnace, Coke Oven, Constructor and Warfare fixtures passed. The T1 transport models and textures matched their pre-change bytes. Existing map and ModStorage writes remain separate, with the established crash consistency limitation. A server unable to run passes frequently enough can reduce actual throughput. No permanent forceloading is used by the game implementation. [Luanti 5.18.1 Lua API](https://github.com/luanti-org/luanti/blob/5.18.1/doc/lua_api.md)
