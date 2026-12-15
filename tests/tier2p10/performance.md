# Tier 2 timing and scale

Measurements were taken on a Linux x86-64 loopback Luanti 5.18.1 server with LuaJIT and an Intel i7-11700K. The natural crop sample used a 50 ms server step. The dedicated server and native OpenGL client were evaluated separately.

## Representative natural growth

Forty-eight crops ran on four active mapblocks in a singlenode world. Each soil group had six Wheat and six Cotton plants, all starting at stage 1 with the provider's sampled timer. Meselamps supplied equivalent suitable light and each plot had an adjacent water source. The fixture observed the first natural stage transition for each plant over 285 s. It used the real engine timers during the sample. This sample measures one stage of natural growth. Complete seven-stage maturation below was measured from the real scheduled intervals under controlled callback dispatch.

| Wet soil | Crops | Mean stage time | Median | 95th percentile | Rate vs ordinary | Nutrients debited | Late samples |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Ordinary | 12 | 231.22 s | 237.05 s | 285.00 s | 1.000× | 0 | 0 |
| Mulched | 12 | 144.36 s | 127.45 s | 186.81 s | 1.602× | 12 | 0 |
| Fertilized | 12 | 113.14 s | 115.01 s | 139.09 s | 2.044× | 12 | 0 |
| Enriched | 12 | 74.16 s | 70.79 s | 93.05 s | 3.118× | 12 | 0 |

After 10 s warm-up, 5484 real server step intervals had a median of 50.12 ms and 95th percentile of 50.22 ms. Those are `dtime` observations, which include the configured sleep interval. Growth randomness gives different draws per group. With repeated seeded provider draws, all measured full-maturation schedules below yield the expected exact ratios before server scheduling.

## Isolated callback workload

Each fixture dispatched seven saved growth intervals per Wheat plant at suitable light with the same random seed. The stock reference calls the original Farming function directly. The ordinary adapter uses the installed Task 10 callback with ordinary wet soil. The 10000-crop rows measure 70000 synchronous calls. Fertile cohorts had exactly seven successful debits per plant. The totals include the timer lookup, synchronous calls and fixture loop bookkeeping.

| 10000-crop cohort | Mean scheduled stage 1–8 time | Median scheduled time | Callback median | Callback p95 | Aggregate fixture |
| --- | ---: | ---: | ---: | ---: | ---: |
| Stock reference | 1582.50 s | 1583.00 s | 2 µs | 7 µs | 224.80 ms |
| Ordinary adapter | 1582.50 s | 1583.00 s | 3 µs | 16 µs | 443.80 ms |
| Mulched | 1055.00 s | 1055.33 s | 14 µs | 58 µs | 1536.49 ms |
| Fertilized | 791.25 s | 791.50 s | 15 µs | 57 µs | 1514.53 ms |
| Enriched | 527.50 s | 527.67 s | 14 µs | 57 µs | 1506.60 ms |

At 100 plants, the fertile cohorts took 8.89–15.98 ms total. At 1000 plants they took 137.00–144.37 ms. The Lua heap sampled at the end of the 10000-plant cohorts ranged from about 15 to 21 MiB. Garbage collection and fixture tables contribute to that figure. Fertile success includes metadata writes, a checked stage transition and debit, and timer rescheduling. The identical timer distributions on ordinary soil verify preservation of the stock schedule. The full synchronous workload gives a reference for a burst. Sustained 10000-plot server and client frame rates were outside the measured workload.

## Industrial scale

- The Assembler isolation fixture spent 0.911, 5.876 and 46.173 ms running synchronous callbacks for 1, 10 and 100 formed controllers. Setup and test elapsed time reached 278.357 ms at 100.
- The independently loaded Quarry scale fixture used 2, 9 and 15 mapblock leases at 1, 5 and 10 machines. Formation totals were 4.838, 15.625 and 30.526 ms. Aggregate live timer callbacks were 2.814, 5.953 and 19.873 ms. The 81-position geology inspection sample was 1.447–2.386 ms. Those samples exclude sustained client rendering and overall map persistence.
- Conveyor timing reproduced approximately 4 and 8 items per second. The T2 two-block and eight-block lift fixtures each delivered 480 items in 60.014 s with no missing items. Fluid and electrical regression fixtures used actual tick budgets and several shared loads. Phase and runtime limits follow the architecture.
- The Quarry factory and heavy metallurgy timings are end-to-end live observations. The advanced and organic grid workloads use controlled advancement of the real callbacks and report simulated seconds separately. There is no client FPS claim.

The ordinary soil path avoids nutrient metadata reads, and accelerated work only runs when a verified provider timer is serviced. The absence of a second growth scheduler prevents duplicate crop work. Existing machine callback and lease costs remain unchanged. The balances in the connected fixtures match the approved rates without a numerical balance change. [Integrated results](README.md#integrated-factory-fixtures) · [Production balance](production_balance.md)
