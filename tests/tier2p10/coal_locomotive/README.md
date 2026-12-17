# Coal Locomotive verification

[Task 10.1h.1a](../../../Task%2010.1h.1a.md) · [Railway architecture](../../../docs/architecture/railway.md#coal-locomotive) · [Fuel balance](fuel_balance.md)

The Coal Locomotive registers as `luantorio:coal_locomotive`, stacks to one and starts empty. It is the Tier 1 standard-rail engine. Four compatible wagons can share its consist. The locomotives share commissioning, placement, controls, inventory exchange and recovery. The Coal Bunker accepts ordinary `default:coal_lump` stacks. Each exchange changes the integer balance by exactly 400 of 8,000 units. The vehicle's railway record owns both integer fuel and fractional credit. [Production profile](../../../coal_rolling_stock.lua) · [Shared controls](../../../locomotive.lua)

| Crafting grid | | |
| --- | --- | --- |
| Iron Plate | Iron Rod | Iron Plate |
| Industrial Casing | Furnace | Industrial Casing |
| Bronze Bushing | Iron Gear | Bronze Bushing |

The progression test follows live crafting, Furnace and Forge recipes, the LV power chain and Constructor processing. It checks the only normal Coal Locomotive recipe, proves accessibility with selected Tier 2 resources and facilities excluded, and checks that removing Constructor recipes removes the Bronze Bushing and locomotive from reach.

## Luanti 5.18.1 results

The resized locomotive has a 0.94 × 0.906-node running board and a chimney at passenger-backrest height. It rebuilt byte-for-byte with 2,072 triangles and 1,122 exported vertices inside the registered body and wheel volumes. The production geometry fixture passed 120 mixed-consist sweeps and 24 wheel-contact poses. A native client displayed the vehicle alongside the passenger cart and the other production stock.

| Coverage | Result |
| --- | --- |
| Original model and terrain | The original OBJ had 2,044 triangles and 1,106 position entries. The fixture checked the OBJ vertices against registered body and wheel volumes. It measured a 0.035-node nominal tread gap on uniform track in 24 poses. The 120 swept cases covered flat track, climbs, descents, transitions and widened bends in all four cardinal directions with one, two or five vehicles. Peak check budget was 14,688 of 24,000. |
| Native rendering | An actual Luanti client rendered the integrated wheels, rods, boiler, chimney, bunker and end couplers on level rail, on both grade signs, at a crest and in a widened bend. At a grade break, the two axles follow a rigid chassis and the existing lift briefly raises the tread away from the rail. One workshop screenshot was saved locally at `screenshots/coal-locomotive.png`. |
| Native survival controls | The live Forge produced plates, rods and gears. A coal-fired LV grid powered the Constructor to produce both bushings. The fixture crafted the casings and Furnace through their ordinary recipes and staged the resulting items in the player's grid. Native clicks crafted the locomotive, commissioned the route, placed the item, loaded two lumps, dispatched, braked, reversed, recovered one lump, confirmed exact residual disposal and retrieved the empty vehicle. This ran on level track and a covered 45° incline. |
| Native mixed consists | Two clients rode the existing longitudinal seat profile on a round trip through level, 45° and transition sections of a 2×3 Drill tunnel. Both retained native attachment and 20 HP. Cargo remained at 93 items. Peak speeds were 4 nodes/s on level track and 2 nodes/s on grade. A separate widened-bend round trip also passed. |
| Native passenger-only consist | Two clients completed the graded tunnel round trip with passenger wagons only. Their health and attachments were preserved and a rider grant conferred no fuel or retrieval access. |
| Unattended freight and restart | The one- and four-wagon 512-node-rise round trips used 3.622300 and 5.760580 coal-equivalent lumps. The four-wagon 1,024-node-rise round trip used 11.191160 lumps. Each run conserved cargo and matched the independent distance-based calculation. The deep route resumed from two orderly saves. [Measurements and timing limits](fuel_balance.md#measured-deep-freight) |
| Live wagon limits and restoration | The fifth wagon was rejected before membership changed. Its parked group held the reservation and prevented dispatch until removal. A disposable copy of a saved checkpoint containing an over-limit consist restored into `consist_limit` recovery with its route and cargo retained. A fresh Biofuel run completed an eight-wagon round trip after restart. |
| Slope exhaustion and delayed update | At a 0.13-second server step, missing support rejected movement before any fuel debit. After repair, service braking and affordable partial movement exhausted the coal balance. The vehicle then held its coordinate on the slope, including during the stationary check. |
| Inventory and checkpoint faults | Coal refuel and recovery rolled back the exact inventory slots after a pre-write checkpoint failure. A write that threw after persisting the candidate succeeded by readback. A third checkpoint value fenced the player's workflow and the railway store, with the exact coal item debit and fuel snapshots recorded across restart. |
| Fuel and inventory guards | The shared server-callback fixture used a live PlayerRef and real inventory. It covered the exact full load, fractional capacity rejection, insufficient inventory space, incompatible and customized fuel, unauthorized refuel and pickup, stale projection and viewer tokens, stale generations, and exact residual confirmation. Forced failure of matching-slot restoration held the consist. |
| Shared regressions | The route module and legacy fuel arithmetic passed offline. The Biofuel model rebuilt byte for byte and passed 160 geometry sweeps. Biofuel native level clicks, checkpoint recovery and freight restart passed. A copy of a pre-change Biofuel save restored its original vehicle IDs, generations and exact integer and fractional balances. The constant-rate core passed native passenger attachment, reconnect, death and recovery, cold eight-wagon freight restart, and transfer recovery. Industry progression passed. |
| Optional dependencies | A disposable Minetest Game variant with Carts and player_api omitted registered both locomotive items. The track registry was empty and boarding reported `passenger_model_unavailable`. |

## Reproduce

Run from the repository root with Luanti, Minetest Game, Python with Pillow and python-xlib, and Xvfb. Set `XVFB` to the installed binary if needed. Pick distinct `LUANTI_TEST_PORT` values for concurrent runs. The shared fixture scripts use their historical Biofuel names for log markers and test players.

```sh
python -m tools.generate_coal_locomotive --check --preview-dir /tmp/coal-previews
lua tests/tier2p10/biofuel_locomotive/fuel_test.lua coal
lua tests/tier2p10/railway_core/routes_test.lua
bash tests/tier2p10/run.sh industry
RAIL_TEST_COAL_ENGINE=true bash tests/tier2p10/railway_core/run.sh geometry
RAIL_TEST_COAL_ENGINE=true RAIL_TEST_SPEED=4 bash tests/tier2p10/railway_core/run.sh native
RAIL_TEST_COAL_ENGINE=true RAIL_TEST_SPEED=4 RAIL_TEST_LAYOUT=bend bash tests/tier2p10/railway_core/run.sh native
RAIL_TEST_COAL_ENGINE=true RAIL_TEST_SPEED=4 RAIL_TEST_PASSENGER_ONLY=true bash tests/tier2p10/railway_core/run.sh native
RAIL_TEST_COAL_ENGINE=true RAIL_TEST_LAYOUT=uphill RAIL_TEST_SERVER_STEP=.13 bash tests/tier2p10/railway_core/run.sh faults
RAIL_TEST_COAL_ENGINE=true bash tests/tier2p10/biofuel_locomotive/run_interactions.sh
RAIL_TEST_COAL_ENGINE=true bash tests/tier2p10/biofuel_locomotive/run_checkpoint_faults.sh
RAIL_TEST_COAL_ENGINE=true BIOFUEL_CLICK_TEST=level BIOFUEL_CAPTURE=1 bash tests/tier2p10/biofuel_locomotive/run_interactions.sh
RAIL_TEST_COAL_ENGINE=true BIOFUEL_CLICK_TEST=incline BIOFUEL_CAPTURE=1 bash tests/tier2p10/biofuel_locomotive/run_interactions.sh
RAIL_TEST_COAL_ENGINE=true python tests/tier2p10/biofuel_locomotive/capture_model.py /tmp/coal-model-captures
RAIL_TEST_COAL_ENGINE=true BIOFUEL_TEST_DEPTH=12 bash tests/tier2p10/biofuel_locomotive/run.sh /tmp/coal-freight-smoke
bash tests/tier2p10/coal_locomotive/run_persisted_limit.sh /tmp/coal-freight-smoke/world
RAIL_TEST_COAL_ENGINE=true bash tests/tier2p10/biofuel_locomotive/run.sh /tmp/coal-freight-deep
```

Wagons and seats come from the disposable fixtures. The 2×3 tunnel traversals use the production Drill patterns. The native survival fixture starts with a placed Forge and LV grid, metal ingots and cobble. The separate progression check covers their upstream recipes. Production-wide performance benchmarks and the existing unexecuted railway core cases are tracked in the core report. The fault tests exercise application-level checkpoint outcomes. Abrupt termination of the inventory and ModStorage pair remains subject to their independent engine saves. [Railway core coverage limits](../railway_core/README.md#coverage-limits) · [Recovery contract](../../../docs/architecture/railway.md#persistence-and-external-endpoints)
