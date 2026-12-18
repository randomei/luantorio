# Railway Station T2 verification (Task 10.1i.4)

The results below describe the original task. The current fixture uses [unified service and timing policies](../railway_integration/README.md).

The December 18, 2026 verification used Luanti 5.18.1, LuaJIT 2.1.1795877850 and Minetest Game release 38214. The fixtures use disposable SQLite worlds, loopback servers and real PlayerRefs. The native run also sends X11 mouse events to a Luanti client. See the [implementation contract](../../../docs/architecture/railway.md#station-t2-and-ethanol) and [fluid handoff](../../../docs/architecture/fluids.md#railway-station-t2-intake).

## Results

| Area | Observed behavior |
| --- | --- |
| Registration and recipe | The engine registered one shaped output with the nine approved ingredients. The industry progression closure reaches Station T2 and excludes it from Tier 1. Four horizontal orientations connect the rear coal input and right Ethanol input correctly. There is no FE endpoint. |
| Idle fluid intake | The right pipe filled the station to exactly 200 L, and 6 L remained at the source. Water, Creosote, wrong sides, revoked source permission and an obsolete station revision left their liters at the source. Exactly 0.0025 L of free station capacity after a 1-unit manual transfer admitted no integer liter from the pipe. |
| Railway service | A 100% fuel target completed with less than 1 L of free locomotive capacity. On the 75% shuttle run, the consist departed above 75% and below a full tank. An empty T2 station kept the fuel stop waiting. In the shared station fixture with T2 nodes, automatic coal refueling, both approach directions, competing trains, protection, disabled service and unavailable map data passed. |
| Cargo | The freight fixture passed with T1 and with T2 stations. At T2 it exercised exclusive service claims, protected and unavailable devices, a running automatic shuttle with simultaneous coal fuel and cargo exchange, and restart recovery. |
| Owner controls | A nearby stationary locomotive without an arrival claim received exactly 11 fuel units. A rejected paired write restored the station and locomotive. The native menu exchanged an empty canister for 5 L. Server tests covered the exact 5 L boundary, a customized canister, insufficient inventory space, rejected canister checkpoint with inventory rollback, cancelling disposal, rejecting a changed confirmation, returning Coal, and the empty-buffer dig guard. |
| Orderly restart and unattended service | The saved fractional locomotive balance and station balance survived restart while docked and while departing. The 100% shuttle resumed from the empty-fuel stop and conserved fuel to less than `1e-8` fuel units in the fixture. After the owner disconnected, an active ordinary tank supplied 2 L and the same exact fuel condition advanced the timetable with all supplied fuel accounted for. The full station buffer and remaining pipe liters survived restart. |
| External replacement | With coal and Ethanol still present, overwriting T2 with stone and separately with air retired the old station record. Replacing the station at its old coordinates created a different ID and an empty buffer. T1 retained its historical behavior. |
| Pipe checkpoint failures | A confirmed source rejection left all 8 L in the pipe. A confirmed destination-credit rejection left a recorded source debit and a pending handoff, which settled without a second debit. A finished source receipt with a rejected intent-retirement write survived restart and credited exactly once. An ambiguous source write preserved the fence before and after restart. |
| Railway checkpoint failures | Confirmed rejection of the paired owner transfer retained both previous balances. An injected ambiguous paired checkpoint preserved the exact attempted 789 station units and 20,000 locomotive units behind the railway recovery fence. The restart retained the fence and did not replay the transfer. |

## Measurements

| Live test | Amount | Wall time or observed rate |
| --- | ---: | ---: |
| Ordinary Fluid Tank feeding the pipe | 5 L after the first liter | 2.484 s (2.01 L/s) |
| Pipe feeding a T2 station | 192 L after the first two-liter cycle | 47.985 s (4.00 L/s) |
| Automatic Biofuel Locomotive refueling to 75% | Measured between first credit and departure | 4.001 L/s |
| Automatic Coal Locomotive refueling on T2 | 20 lumps / 8,000 units | 5.410 s including a confirmed rejected write |

## Model and localization

The standalone station generator uses the existing modeling toolkit primitives, atlas, OBJ conversion and preview renderer. The approved footprint is one node. The open rear-fed bunker, front panel, vertical tank, sight glass and centered right brass socket follow the approved concept. The model uses 980 triangles, one static atlas and a 32×32 inventory icon. The installed T1 assets also matched a clean build (796 triangles). Every vertex fits the registered collision bounds. No duplicate triangles were found.

The exported front-right isometric, front, rear, right and top images and all four collision/selection overlays were visually inspected. The core geometry has a recognizable divided silhouette, the rear intake is distinct from the round right socket, the amber sight glass reads on the front and neither connector crosses the one-node bounds. Artistic assessment: silhouette 4/5, functional expression 5/5, proportions 4/5, visual unity 4/5, style consistency 4/5 and readability 4/5 (25/30). The native view shows the real pipe meeting the brass socket. The English form, canister change and disposal dialog were operated via X11. Both translation catalogs passed `msgfmt --check`.

Local render and client evidence: [model](../../../screenshots/railway_station_t2/model.png), [connected station](../../../screenshots/railway_station_t2/station-client.png), [menu](../../../screenshots/railway_station_t2/menu-client.png), [disposal confirmation](../../../screenshots/railway_station_t2/disposal-client.png).

## Reproduce

Run from the repository root with Luanti, Minetest Game and Xvfb. Set `XVFB` to the executable if it is outside PATH. The native driver also uses Python Xlib and Pillow. Use unused output directories and ports.

```bash
python3 -m tools.generate_railway_station --tier 1 --check
python3 -m tools.generate_railway_station --tier 2 --check --preview-dir /tmp/station-t2-previews
bash tests/tier2p10/railway_station_t2/run.sh /tmp/station-t2-main
STATION_T2_CAPACITY=true bash tests/tier2p10/railway_station_t2/run.sh /tmp/station-t2-capacity
STATION_T2_INTERMEDIATE=true bash tests/tier2p10/railway_station_t2/run.sh /tmp/station-t2-intermediate
STATION_T2_DOCKED=true bash tests/tier2p10/railway_station_t2/run.sh /tmp/station-t2-docked
STATION_T2_DOCKED=true STATION_T2_OFFLINE=true bash tests/tier2p10/railway_station_t2/run.sh /tmp/station-t2-offline
STATION_T2_DOCKED=true STATION_T2_NATIVE=true bash tests/tier2p10/railway_station_t2/run.sh /tmp/station-t2-native
STATION_T2_UNCERTAIN=true bash tests/tier2p10/railway_station_t2/run.sh /tmp/station-t2-uncertain
STATION_T2_RECEIPT=true bash tests/tier2p10/railway_station_t2/run.sh /tmp/station-t2-receipt
STATION_T2_RAIL_UNCERTAIN=true bash tests/tier2p10/railway_station_t2/run.sh /tmp/station-t2-rail-uncertain
bash tests/tier2p10/railway_station_t1/run.sh /tmp/station-t1-regression
STATION_TEST_T2=true bash tests/tier2p10/railway_station_t1/run.sh /tmp/station-t2-coal
TIMETABLE_TEST_MATRIX=true bash tests/tier2p10/railway_timetables/run.sh /tmp/station-timetable
bash tests/tier2p10/railway_freight/run.sh /tmp/station-freight-regression
FREIGHT_TEST_STATION_T2=true bash tests/tier2p10/railway_freight/run.sh /tmp/station-freight-t2
bash tests/tier2p10/biofuel/run.sh core
bash tests/tier2p10/run.sh core
bash tests/tier2p10/run.sh industry
bash tests/tier2p9/run.sh machines
```

The progression core reported 20 checkpoints and 766 recipe/infrastructure edges. The station, timetable matrix, freight, biofuel and industry regressions passed.

## Verification boundaries

Lua syntax, translations and deterministic model exports are static checks. Connected server tests exercised actual callbacks with real players in disposable worlds. Native mouse input verified the English station form on a visible connected model, canister filling, and opening and cancelling the disposal prompt. The engine's recipe lookup and the four rotation cases were automated server checks. The docked fuel wait was asserted on the saved/runtime station and timetable status. Russian client rendering, native recipe-grid interactions and native screenshots of every orientation and fuel wait were outside this run.

The checkpoint fixtures simulate confirmed rejection or an ambiguous return from StorageRef and orderly engine restart. They do not simulate abrupt process death, power loss or every mixed backup across separate save domains. A confirmed rejected source write leaves the source unchanged. An observed debit with a rejected station credit is held with the saved receipt until settlement. Recovery does not assume that Lua readback is a disk flush. Full-network checkpoint cost at large factory scale and custom third-party protection providers are outside the measured scope. The station's local sight glass is decorative and the authoritative volume is in its formspec.
