# Task 10.1i.3 verification

The results below describe the original task. The current fixture uses [unified service and timing policies](../railway_integration/README.md).

[Task specification](../../../Task%2010.1i.3.md) · [Freight device architecture](../../../docs/architecture/railway.md#freight-devices)

The fixtures run Luanti 5.18.1 with LuaJIT 2.1.1795877850 and Minetest Game release 38214 in disposable SQLite worlds. The server cases use real PlayerRefs for setup and manual interactions. The native run uses keyboard and mouse events on a Luanti client under Xvfb.

## Reproduce

Run from the repository root with Luanti, Minetest Game and Xvfb available. The native driver also uses Python Xlib and Pillow. Set `XVFB` to the binary path when needed. Use a fresh output directory for each run. Each fixture starts a loopback-only server.

```sh
bash tests/tier2p10/railway_freight/run.sh /tmp/freight-test
FREIGHT_TEST_UNCERTAIN=true bash tests/tier2p10/railway_freight/run.sh /tmp/freight-uncertain
FREIGHT_TEST_NATIVE=true bash tests/tier2p10/railway_freight/run.sh /tmp/freight-native

bash tests/tier2p10/railway_station_t1/run.sh /tmp/freight-station-regression
TIMETABLE_TEST_MATRIX=true bash tests/tier2p10/railway_timetables/run.sh /tmp/freight-timetable-regression
bash tests/tier2p10/minecarts/run.sh /tmp/freight-minecart-regression
bash tests/tier2p9/run.sh machines
bash tests/tier2p9/run.sh timing
lua tests/tier2p10/railway_core/routes_test.lua
lua tests/tier2p10/biofuel_locomotive/fuel_test.lua coal

msgfmt --check -o /tmp/freight.en.mo locale/luantorio.en.po
msgfmt --check -o /tmp/freight.ru.mo locale/luantorio.ru.po
git diff --check
```

## Results

The runners retain server logs for the first boot and restart. The native runner also saves the placement, buffer and locomotive Route screenshots in its output directory.

| Scope | Observed result |
| --- | --- |
| Offline Shuttle | A mixed Coal consist carried Minecart T1, Passenger Minecart and Minecart T2. Both freight carts loaded concurrently and the train refueled during the loading dwell. The fixture disconnected the owner before departure and observed cargo unchanged in motion. The unloader moved cargo into its buffer with the owner offline. The Shuttle reversed and reached the loading station again with the owner disconnected. The passenger-side loader retained its cargo. |
| Matching and service | Removing the T2 cart's unloader produced an actionable missing-device wait. A decoy unloader facing an adjacent track stayed empty. A new placement resumed service without linking. On a separate line a second train retained all cargo while the first held the claim, then unloaded after the claim changed hands and the device's map data became readable. |
| Logistics and waits | Verified direct Strongbox input, partial Cache acceptance, T1 conveyor delivery and T2 conveyor extraction. Both loaders started with 16 available items and the first 12 per cart took at least 0.70 seconds, including the fixture's scheduler tolerance for the 16 items/s cap. Preserved filtered and customized items, exact remainders and contents through Disabled mode. The wait reasons covered missing devices, no loader input, filter mismatch, a full unloader buffer and a sealed stack. The T2 cart departed with 16 items still in its unloader and the downstream Strongbox full after its last sealed stack was removed manually. |
| Confirmed rejection and protection | Compared the exact wagon and buffer slots after a rejected paired write. Changing protection suspended the transfer. Cargo moved after authorization returned. Forced removal retained the old buffer for owner recovery, and the replacement had a new ID and an empty buffer. |
| Uncertain write | An injected third checkpoint value recorded both proposed slot lists. The running railway retained its prior in-memory wagon and set the shared checkpoint fence. The fixture confirmed that the saved outcome stayed fixed across another attempted service interval and an orderly restart. |
| Orderly restart | Reopened the world with no connected player. The unloaders serving the T1 and T2 carts and their downstream storage accounted for 32 and 60 plain ore items respectively, with both freight carts empty and the reverse Shuttle arrival preserved. |
| Native client | Keyboard and mouse input placed both blocks from the rail side and opened both forms. The loader's **Filter by held item** control set Selected Item mode. Clicking deposit and the occupied buffer slot moved eight iron lumps in and back out. A native right-click opened the locomotive and the **Route** page displayed the stalled cart and full-buffer reason. |
| Regression and static | Station T1 service, refueling and fault recovery, timetable condition matrix and restart, freight minecart native inventory, T1/T2 belt and lift timing, machine transfer, offline route and Coal fuel tests passed. Lua syntax, shell syntax, Python parsing, both catalogs with `msgfmt --check` and `git diff --check` passed. |

## Crafting completion (December 18, 2026)

The initial live registry check confirmed that regular `luantorio:loader` and `luantorio:unloader` items were absent and neither freight device had a craft. The approved replacement recipes each produce one block using an existing Tier 1 Conveyor, Chest and the appropriate item port. The Loader's row is Conveyor / Chest / Item Input Port. The Unloader's row is Item Output Port / Chest / Conveyor.

```bash
LUANTI_TEST_PORT=32478 bash tests/tier2p10/run.sh core
LUANTI_TEST_PORT=32479 bash tests/tier2p10/railway_freight/run.sh /tmp/freight-recipe-completion
```

The fresh progression core passed on Luanti 5.18.1 with 20 checkpoints and 768 recipe/infrastructure edges. Both outputs are reachable with Tier 2 production excluded. The freight fixture passed on both the first boot and orderly restart. It verified the registered shape, engine craft output and exact consumption of one of each ingredient with surplus ingredients retained, then exercised the existing station, logistics, unattended Shuttle and cargo conservation cases. The recipe checks use the server crafting API. Native recipe-grid input was outside this follow-up run. The native freight placement and controls recorded above are from the preceding verification.

## Persistence limits

The restart cases use orderly engine shutdown. The injected storage outcomes exercise application rollback and fencing. Engine saves for nodes, containers, conveyor queues and player inventories span separate persistence domains. Abrupt engine interruption across those domains, custom protection providers beyond the fixture authorization hook, and larger fleets beyond the two-train contention case were outside this verification.
