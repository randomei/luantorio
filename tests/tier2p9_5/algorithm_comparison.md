# Tree detection and harvesting measurements

The fixtures ran against Minetest Game on Luanti 5.18.1 with LuaJIT, on an Intel Core i7-11700K. The server used a 50 ms target step. Scope includes one fixed synthetic suite and one fixed-seed native v7 sample. The [reference project research](research.md) records the source revisions. The comparison methods are independent implementations of algorithm families.

## Shared ground truth

The ten timed layouts each place known wood and foliage in the world and keep an independent index of the members that belong to the target. They include an isolated tree, touching and overlapping crowns, a second species, rooted touching trunks, a diagonally branched tree, a 2×2 explicit species, a marked log structure, a crownless old pillar and a conventional addon tree. Additional assertions cover diagonal contact with a second grounded trunk, player-placed historical Minetest Game foliage, unsupported addon families, unloaded wood and crown data, and protected foliage. Ground-truth labels are for verification only. The detector sees the same loaded nodes as it would in normal play.

| Detector | Foreign wood / foliage | Target wood recall, accepted / all | Target foliage recall, accepted / all | Refusals | Shared leaves preserved |
| --- | ---: | ---: | ---: | ---: | ---: |
| Face-connected same wood only | 5 / 0 | 75/77 (97.4%) / 75/77 (97.4%) | 0/248 / 0/248 | 0 | Not tracked |
| Bounded species-aware traversal | 26 / 65 | 65/67 (97.0%) / 65/77 (84.4%) | 232/232 (100%) / 232/248 (93.5%) | 2 | Not tracked |
| Mixed timber graph inspired by Technic | 54 / 118 | 77/77 (100%) / 77/77 (100%) | 247/248 (99.6%) / 247/248 (99.6%) | 0 | Not tracked |
| Luantorio ownership | 0 / 0 | 67/67 (100%) / 67/77 (87.0%) | 155/232 (66.8%) / 155/248 (62.5%) | 2 | 141 |

| Detector | Node reads across 10 layouts | Graph positions visited across 10 layouts | Mean / max per call | Largest measured Lua allocation delta |
| --- | ---: | ---: | ---: | ---: |
| Face-connected same wood only | 369 | 80 | 60.6 / 226 µs | 27.6 KiB |
| Bounded species-aware traversal | 2,214 | 418 | 141.3 / 545 µs | 129.9 KiB |
| Mixed timber graph inspired by Technic | 2,447 | 496 | 159.0 / 407 µs | 158.2 KiB |
| Luantorio ownership | 2,162 | 846 | 440.3 / 2,121 µs | 693.5 KiB |

Each detector ran five times per layout. Timings use `core.get_us_time()`. Lua memory is the maximum allocation delta after a full collection with collection briefly paused for the measured call. It includes temporary allocations that could normally be reclaimed during the call, excludes engine-side memory and depends on LuaJIT warm-up. Graph visits count each wave separately, while node reads count loads from the already loaded map. The alternative implementations are in [comparison.lua](comparison.lua) and the fixture definitions are in [init.lua](init.lua).

The face baseline loses diagonal branches and can follow connected logs into another tree. The species-aware variant limits its search, separates wood traversal from foliage and requires crown evidence, but can include foreign leaves or placed wood around the target. The mixed graph uses foliage to reach other trees. Luantorio adds root-shape validation, placement provenance and a reverse foliage wave from competing wood. It preserves any leaf reachable from both sides within the same compatibility reach. That policy retained every foreign wood and foliage member in these fixtures and deliberately left some overlap on the target tree. The timings and fixture sizes support this choice for the measured cases. Denser forests and unknown layouts can leave more foliage or be refused altogether.

## Live harvesting workload

These runs used the original engine digging and drop callbacks. They read the first-cut duration from the equipped tool and advanced the fixture's clock to exercise the harvest callback. The three-player test completed three prepared cuts in one server step with real detached inventories and a real overflow spawner. A separate native T3 test measured a 1.735-second first cut followed by 22 ms of work through the final log. Releasing early left the tree intact and restored the tool's normal timing.

| Workload | Wood / foliage | Detection and reads | First-cut hold | Harvest callback | Observed server step |
| --- | ---: | ---: | ---: | ---: | ---: |
| Small, T3 | 3 / 7 | 3.60 ms, 105 | 0.438 s | 5.40 ms | 50.4 ms |
| Typical, T2 | 10 / 50 | 2.77 ms, 286 | 2.233 s | 13.50 ms | 50.2 ms |
| Maximum, T1 | 128 / 1,024 | 8.92 ms, 2,160 | 51.300 s | 77.76 ms | 51.0 ms |
| Three simultaneous, T3 with full inventory | 128 / 1,024 | 5.82 ms, 2,160 | 25.650 s | 69.93 ms | 113.2 ms across all three cuts |
| Three simultaneous, medium T2 | 16 / 75 | 2.58 ms, 389 | 3.450 s | 11.98 ms | Same run |
| Three simultaneous, typical T3 | 10 / 50 | 1.44 ms, 286 | 1.675 s | 2.82 ms | Same run |

The fixture checks the final wood cut and inventory balances as soon as the first-cut callback returns. The maximum electric harvest dropped all 128 logs and 1,024 foliage items outside a full inventory, in addition to normal sapling results. The T1 maximum used six Coal Lumps and left 106 units. The electric maximum used exactly 4,608 FE. Inventory inserts use normal stack rules, and only the remainder is grouped and dropped. Foliage goes first after the primary cut to limit interference from ordinary leaf decay.

Each harvest completes in one callback with at most 128 logs and 1,024 foliage nodes. Large harvests or several finishing in the same step can exceed the server's target step length.

Reproduce with `bash tests/tier2p9_5/run.sh detect`, `bash tests/tier2p9_5/run.sh perf` and `bash tests/tier2p9_5/run.sh mapgen`.
