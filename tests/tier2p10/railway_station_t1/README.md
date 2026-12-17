# Railway Station T1 verification

[Task 10.1i.1 specification](../../../Task%2010.1i.1.md) · [Station architecture and API](../../../docs/architecture/railway.md#stations) · [Storage contract](../../../docs/architecture/storage.md#station-coal)

Verified using Luanti 5.18.1 and Minetest Game release 38214 in disposable worlds. The station fixture runs three boots with real local clients. Most checks invoke the registered callbacks from the fixture with live PlayerRefs. A separate native client session used mouse input to open the station and deposit coal.

## Results

| Coverage | Executed result |
| --- | --- |
| Survival progression | The live recipe registry contains exactly one normal 3×3 recipe with the approved nine inputs and one station as output. The progression closure reaches it through the Forge, ordinary crafting and LV Constructor with Industrial Steel and MV facilities excluded. Removing the Constructor prevents access to the station. |
| Placement and association | The station faced the player in all four horizontal orientations. Registered Carts, Powered and Brake Rail were accepted, including a terminal with a continuation. A placement before track construction associated automatically. Removing and replacing the marker disconnected and reconnected it. The fixture rejected a slope, right-angle curve, junction, opposing duplicate station and rotation into an occupied marker. |
| Configuration and lifecycle | The Factory Wrench completed four horizontal rotations and preserved the ID. Renaming preserved the ID and escaped a Cyrillic name containing brackets and a semicolon. Overlong names, stale forms and protected mutations were denied. Digging and rotation were rejected during a manual coal transaction. Stored coal prevented digging. An empty station returned one item and a replacement received a new ID. An external removal of a fueled station left the old coal in the checkpoint and a replacement started empty. |
| Coal and logistics | Manual deposit and recovery conserved the exact inventory slots. Customized coal remained in place. Rear insertion accepted 99 of 105 items and returned six, ordinary coal was rejected on the front and with no source, and non-coal was rejected. A live belt delivered plain coal from a Strongbox and left the customized stack in the box. The station had no electrical grid. |
| Arrivals | A passing train and a train stopped at an unrelated numeric destination received no coal. A four-wagon mixed freight/passenger Coal consist arrived with the locomotive at the opposite end from the leading wagon. A parked reversal retained its coordinate and claim. A competing positively approaching train stayed unserviced while the claim was held. A later waiting train took ownership on departure and received its first lump exactly once. Freight ItemStacks with metadata were preserved. |
| Refueling | The empty Coal Locomotive received 8,000 units for 20 lumps in 5.422 seconds including one injected write rejection. A full locomotive accepted no additional coal. A partially fueled locomotive accepted only complete denominations and retained fractional credit. The disabled station and an arriving Biofuel Locomotive received no transfer. A protected consist received no transfer. After the owner disconnected, the station transferred the final three lumps for precisely 1,200 units and left an empty bunker. |
| Map availability and restart | A controlled `ignore` read at a docked station suspended transfers and insertion without losing coal. The temporary data-request owner count returned to zero after service. A distant station's mapblock was actually unavailable after restart and its seven stored lumps remained queryable. Loading its existing mapblock restored the live placement. The main station recovered the same ID, UTF-8 name, connection, coal, locomotive balance and current arrival. |
| Checkpoint faults | Manual deposit and automatic service both rolled back on a confirmed pre-write rejection. Readback accepted a write that threw after persisting. An injected third value fenced the railway, suspended input and preserved the fence across restart without a second fuel credit. |
| Native client | A client rendered the one-node iron housing, panel and front chute next to Carts rail. A right-click opened the connected station's formspec. Clicking **Deposit coal** moved nine Coal Lumps and displayed `Coal 9 / 99` and all 32 inventory slots. |
| Regression | The offline route and Coal/Biofuel fuel suites, Tier 2 industry/progression, Coal production geometry, Coal manual checkpoint faults, railway motion and transfer recovery, shared tracks and local Coal travel, Biofuel freight and restart, freight minecarts, Passenger Minecart, and Quarry/Filter Splitter logistics and bounded loading suites passed. The passenger fixture again exercised occupied travel under a low roof, reconnect, moving exit and trains passing on shared track. |

## Model

The single-node model uses Luantorio's Modeling Toolkit geometry, OBJ conversion, atlas and preview renderer. Its 796 triangles fit the installed collision bounds inside the node. The same source produces the 32×32 inventory icon. The installed OBJ, atlas and icon compared byte for byte with a clean build.

The exported isometric, front, rear, side and top images and all four rotated bounds overlays were reviewed. The front shows a control panel and discharge chute. The rear has a striped coal inlet feeding the open bunker, with an exposed metering-shaft end and lever visible from the side. The solid base and matching iron frame group these parts as one machine. Silhouette 4/5, functional expression 5/5, proportions 4/5, visual unity 4/5, style consistency 4/5 and readability 4/5. The native client confirmed the exported front matches the associated rail face and selection bounds.

## Reproduce

Run from the repository root with Luanti, Minetest Game, Python and Pillow. The client fixtures need Xvfb. Set `XVFB` to its path when it is outside `PATH`. The output directory for each fixture should be new.

```sh
python -m tools.generate_railway_station --check --preview-dir /tmp/station-previews
bash tests/tier2p10/railway_station_t1/run.sh /tmp/station-test
bash tests/tier2p10/run.sh industry
lua tests/tier2p10/railway_core/routes_test.lua
lua tests/tier2p10/biofuel_locomotive/fuel_test.lua
lua tests/tier2p10/biofuel_locomotive/fuel_test.lua coal
bash tests/tier2p10/railway_core/run.sh shared
RAIL_TEST_COAL_ENGINE=true bash tests/tier2p10/railway_core/run.sh geometry
RAIL_TEST_COAL_ENGINE=true bash tests/tier2p10/railway_core/run.sh faults
RAIL_TEST_COAL_ENGINE=true bash tests/tier2p10/biofuel_locomotive/run_checkpoint_faults.sh
BIOFUEL_TEST_DEPTH=12 bash tests/tier2p10/biofuel_locomotive/run.sh
bash tests/tier2p10/minecarts/run.sh
bash tests/tier2p10/passenger_minecart/run.sh
bash tests/tier2p9_7/run.sh
```

For the native check, place the station on solid ground from the track side. Lay a supported perpendicular line across its front. Put nine plain Coal Lumps in the player's main inventory. Right-click the panel, confirm the connected marker and click **Deposit coal**. The bunker should show nine and the inventory slot should be empty.

## Review and remaining limits

The station owns its coal in the same checkpoint as locomotive fuel. The node only identifies the placement. Service matches the live station, orientation, route and consist generation, and checks current protection and resource conflicts before writing. The bounded queue has no track-reservation authority. The refueling tests used a resident route for repeatable timing. Existing-data loading was exercised with unavailable station reads and a genuinely unloaded outpost, while the Biofuel regression exercised virtual freight loading. Full-rate refueling in a completely unresident station environment, two-owner competition, third-party protection providers and an injected reentrant dismantle inside the automatic checkpoint write were outside this run.

Coal exchange with players and conveyor delivery span independent engine persistence domains. The fault tests cover logical write outcomes and application fencing. An abrupt engine stop between inventory, map and ModStorage saves can still leave evidence that requires administrative reconciliation. External replacement cannot reclaim coal from a superseded checkpoint record through the new node. Timetable dispatch, cargo loaders and Station T2 remain planned.
