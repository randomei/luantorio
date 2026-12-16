# Wheat and Ethanol supply

The fixture uses Standard Farming from Minetest Game release 38214. Its Wheat has eight transitions from seed to ripe stage and samples a 166–286 second timer on seed placement and after each successful nonfinal transition. Ripe Wheat independently drops one guaranteed Wheat and seed, plus a 50% chance of one extra of each. The long-term mean is 1.5 Wheat and 1.5 seeds per harvest. Replanting needs one seed per crop, leaving an expected 0.5 surplus. The initial seeds can come from ordinary grass drops. Adequate crop light, hydration and active mapblocks are assumed. These are source-derived values from the installed Farming provider. [Minetest Game Wheat registration](https://github.com/luanti-org/minetest_game/blob/5.8.0/mods/farming/init.lua) · [Farming timers and drops](https://github.com/luanti-org/minetest_game/blob/5.8.0/mods/farming/api.lua)

The Luantorio adapter leaves seed germination at the ordinary rate. The seven later intervals can be shortened if fertility is already present when they are scheduled. Applying fertilizer midway through a timer leaves that interval at its existing deadline. A completed accelerated transition spends one nutrient. The growth estimate uses an average 226 s germination followed by seven intervals of 226 s divided by the current multiplier. It assumes immediate manual harvest and replanting. Time spent doing those jobs and extra idle time between harvests are outside the table. [Agriculture architecture](../../../docs/architecture/agriculture.md)

The fresh dedicated-server natural-timer suite measured 12 transitions per soil. The sample means were 216.78 s on ordinary wet soil, 142.13 s on Mulched Soil, 108.97 s on Fertilized Soil and 76.09 s on Enriched Soil. Each accelerated group spent 12 nutrients and the ordinary group spent zero. The separate controlled factory run grew three successive Wheat crops on its Mulched Soil, depleted it and replenished it. Those real and controlled observations cover the growth mechanism. The estimates below apply installed drop probabilities to whole growth cycles and treat long-term harvest yield as a projection.

## Theoretical supply with replenishment

Each harvested plant produces 0.75 L of Ethanol on average. The table shows sustainable L per active growing hour if adequate fertilizer is supplied.

| Wet soil | Mean ripe time | 16 plants | 32 plants | 64 plants | 128 plants |
| --- | ---: | ---: | ---: | ---: | ---: |
| Ordinary | 30.13 min | 23.89 | 47.79 | 95.58 | 191.15 |
| Mulched | 21.34 min | 33.73 | 67.46 | 134.93 | 269.86 |
| Fertilized | 16.95 min | 42.48 | 84.96 | 169.91 | 339.82 |
| Enriched | 12.56 min | 57.35 | 114.69 | 229.38 | 458.76 |

| Wet soil | Full refill | Mean harvests per refill | Mean cost per harvest and plant |
| --- | --- | ---: | --- |
| Mulched | 4 Mulch for 16 nutrients | 2.29 | 1.75 Mulch |
| Fertilized | 2 Organic Fertilizer for 32 nutrients | 4.57 | 0.4375 Organic Fertilizer, or 1.75 Mulch and 52.5 FE |
| Enriched | 4 Enriched Fertilizer for 64 nutrients | 9.14 | 0.4375 Organic Fertilizer and 0.21875 Saltpeter Dust, or 1.75 Mulch and 52.5 FE plus dust |

Refill averages assume all seven transitions per harvest are accelerated and account for complete replenishment cycles. Topping up early can waste remaining fertility. Milling ordinary leaves or Sawdust in the Electric Crusher yields one Mulch for 60 FE. Bark yields two Mulch for 60 FE and is a further source when using the sawmill. Residue from all of a farm's own Wheat supplies 0.375 Mulch per plant per harvest. Across these soil tiers that replaces 1.5 of the seven nutrients per harvest. Using only this residue and reapplying selectively puts the theoretical farm averages near the figures below. Enriched Soil still needs Saltpeter Dust and both processed fertilizers consume Constructor FE.

| Soil using only farm-produced Mulch | 16 plants | 32 plants | 64 plants | 128 plants |
| --- | ---: | ---: | ---: | ---: |
| Mulched | 25.49 | 50.97 | 101.95 | 203.89 |
| Fertilized | 26.37 | 52.73 | 105.46 | 210.92 |
| Enriched | 27.31 | 54.61 | 109.23 | 218.46 |

## Train demand

These are equivalent active hours at 8 geometric nodes/s on level track. A personal train includes one wagon. The last two rows bound three industrial trains with four or eight wagons each, respectively.

| Train or fleet | 25% duty | 50% duty | 75% duty | 100% duty |
| --- | ---: | ---: | ---: | ---: |
| 1 wagon | 4.50 L/h | 9.00 L/h | 13.50 L/h | 18.00 L/h |
| 4 wagons | 7.20 L/h | 14.40 L/h | 21.60 L/h | 28.80 L/h |
| 8 wagons | 10.80 L/h | 21.60 L/h | 32.40 L/h | 43.20 L/h |
| Three 4-wagon trains | 21.60 L/h | 43.20 L/h | 64.80 L/h | 86.40 L/h |
| Three 8-wagon trains | 32.40 L/h | 64.80 L/h | 97.20 L/h | 129.60 L/h |

Under these assumptions, 16 ordinary plants cover a personal train at all four duties, a four-wagon train at up to 75%, and an eight-wagon train at up to 50%. Thirty-two ordinary plants cover any of the single trains full-time or three four-wagon trains at 50%. Sixty-four ordinary plants cover three four-wagon trains full-time or three eight-wagon trains at 50%. With external fertilizer, 64 Mulched plants cover three eight-wagon trains at all four duties. With ordinary soil, 128 plants cover the same all-duty load.

## Processing and player labor

One Wheat batch uses 4 Wheat, 4 L pumped Water and 400 FE for 2 L and one Mulch. Water costs 10 FE/L to pump and the Fluid Filler uses 10 FE/L to can Ethanol. A direct pipe layout therefore needs **230 FE per useful liter** or **1,150 FE per 5 L** when amortized across full batches and canisters. Five batches produce exactly two canisters using 20 Wheat, 20 L Water and 2,300 FE. If two empty canisters must first be made, add four Iron Plates and 320 FE at the Constructor. Empty canisters are returned when refueling. Add 5 FE for each liter sent through an optional LV Fluid Pump transfer.

The Fermenter processes a batch in 10 live work seconds at 40 FE/s and has a theoretical throughput of 720 L/h. The Water Pump runs for 2 seconds per batch at 2 L/s. The Fluid Filler needs 50 FE per 5 L container and at its 40 FE/s limit needs two live work callbacks per canister. Pipe schedules, availability and batch granularity can extend wall time. The 18 L/h personal case needs 36 Wheat/h and 90 seconds of Fermenter work per hour. The 43.2 L/h eight-wagon case needs 86.4 Wheat/h and 216 seconds of Fermenter work per hour. Two ideal 512-rise round trips with four wagons need 3.62 L, or two full batches with 8 Wheat, 8 L Water and 800 FE of fermentation. Pumping that Water adds 80 FE. Filling requires at least 5 L available to fill a sealed canister.

Each manual harvest cycle requires harvesting and replanting each plant, plus watering infrastructure and some manual replenishment on fertile soil. For an ordinary 16-plant plot this is about 32 harvests and 32 seed placements per active hour when picked promptly. These are action counts. Manual work duration and interruptions depend on plot layout and the player. There is no automated harvesting assumption. The sizing tables use source-derived expectations. See the [verification report](README.md) for controlled agriculture test results and [fuel measurements](fuel_balance.md) for actual route consumption.

At the measured deep-route schedules, one train of each tested size together would require about 30.6 L/h, or 61.2 Wheat per hour of repeated running-world trips. The estimate uses the reconstructed elapsed time for the eight-wagon run. A 32-plant ordinary wet plot has a theoretical supply of 47.8 L per active growing hour under prompt manual replanting.
