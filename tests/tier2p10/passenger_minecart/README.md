# Task 10.1h.3 Passenger Minecart verification

The Tier 1 Passenger Minecart carries one directly attached native rider. Its reservation follows the wagon's stable ID through offline travel and changes to the consist. The production movement solver checks the chassis, integrated axle volumes, fixed furniture, couplers and track. Route builders provide rider clearance. [Specification](../../../Task%2010.1h.3.md) · [Railway architecture](../../../docs/architecture/railway.md#passenger-minecart)

## Environment and assets

The disposable worlds ran Luanti 5.18.1 with LuaJIT and Minetest Game release 38214. Native input, camera, attachment, environmental and transport cases used real Luanti clients. Server-driven tests used connected players to invoke the same registered interactions and APIs. The earlier Railway Core passenger envelope and manual recovery checks describe the superseded implementation. [Luanti attachment Lua API](https://github.com/luanti-org/luanti/blob/5.18.1/doc/lua_api.md) · [Native attached movement](https://github.com/luanti-org/luanti/blob/5.18.1/src/client/localplayer.cpp#L210-L218)

The generator reproduced the passenger OBJ, atlas and icon byte-for-byte, along with both freight wagons. The four-wall Passenger Minecart has 968 triangles and 544 exported vertices. The asset fixture checked the runtime-sized chassis, shell, backrest and wheel bounds and 24 rail contact samples. Front and side captures from a Luanti 5.18.1 client showed the lower stock rider, the rim at mid-arm height, and both legs inside the extended footwell. The wagon uses Luanti's 10 OBJ units per node. [Generator](../../../tools/generate_minecarts.py) · [Registration](../../../minecart.lua)

## Local travel and route removal

The Luanti 5.18.1 passenger fixture boarded and exited a parked unassigned cart through its production interaction. A seated owner used **Start** and **Stop** to drive an unassigned Biofuel Locomotive and passenger wagon across multiple bounded track windows. The run consumed the expected level fuel, issued zero railway data loads and finished with zero activation leases and pending restorations. When the owner disconnected, an unassigned Coal Locomotive stopped and a routed consist continued. The dedicated server geometry fixtures checked the updated mesh with the Biofuel and Coal production profiles.

The shared-track fixture ran a fueled Coal Locomotive on unassigned track and checked its stopping position and fuel at a simulated inactive rail boundary. After a later local departure and orderly restart, the locomotive stayed stopped with its saved position and fuel. The fixture also right-clicked a rail with the Factory Wrench, chose one of two overlapping routes and removed it. The selected route's parked consists kept their positions and resources, and the other route remained available. The fixture uses connected clients and dispatches registered callbacks from server Lua. The exported mesh was reviewed in the modeling preview renderer.

The routed freight fixture resumed after an orderly restart, reached its saved destination with no connected clients, and reported 167 existing-data loads and zero activation leases.

## Seated locomotive menu

On Luanti 5.18.1, the owner right-clicked the occupied passenger cart and clicked **Locomotive** in the native client. Connected-player checks opened the same Biofuel Locomotive menu from the last wagon of a four-vehicle train, beyond the five-node reach limit for a direct locomotive interaction. The checks stopped an unassigned moving train from that menu, refueled and recovered an Ethanol canister while parked, and returned through **Passenger menu** while still attached. Exiting invalidated the old locomotive form. The guest menu omitted the button and the server rejected the guest's submitted locomotive action. The direct interaction fixtures passed for both Biofuel and Coal locomotives.

With the same engine version, the seated **Route** page displayed compatible routes and the disembark instruction. Revoking `interact` removed the seated owner's controls and the **Exit** button still released the seat. A revoked guest reconnected without attaching or acquiring a restoration lease, then used `/rail_exit` to release the saved reservation. An in-memory test also verified that reconnect rejected a seat that had become protected.

## Results

| Coverage | Observed result |
| --- | --- |
| Recipe and progression | The exact 3×3 recipe returned one wagon using registered red Wool and two different wood types. The recipe inputs resolved to the LV Constructor, vanilla Iron and Bronze, Industrial Casing, and the wood and wool groups. |
| Placement and ownership | An item placed an unassigned wagon on supported rail. The empty wagon returned once through guarded retrieval. Mixed freight and passenger consists ran behind both production locomotives. Access grants enabled boarding. A forged Start from a rider and an unseated owner's `/train` were rejected. |
| Geometry | The base suite passed 120 complete sweeps. Production profiles passed 160 with Biofuel and 120 with Coal, covering level track, 45° ascent and descent, transitions, 2×3 tunnels, widened bends, four cardinal directions and both travel directions. Live production riders inherited the grade's 45° wagon pitch. |
| Native controls | An X11 client right-clicked its own cart from the seat and opened the passenger menu. The fixture also invoked the registered cart interaction while moving and with a wrench equipped. The rider stayed attached and kept the same seat. X11 clients exercised independent camera movement, Aux1 release, individual Sneak and Jump, a brief Aux1 plus Jump chord, and a held chord. The held chord exited. The formspec dispatched the owner's train. `/train` and `/rail_exit` used the caller's own seat. |
| Exit | Stationary exits and moving exits near 2, 4 and 8 nodes/s succeeded. Live 4-node/s exits succeeded on ascent and descent. The reverse exit near 8 nodes/s preserved dispatch. A narrow, obstructed tunnel and a protected site rejected exit and retained the attachment. Cosmetic restoration preserved a later eye-height change. A foreign parent retained control until it detached. Death released the seat and ordinary respawn completed. |
| Low roof | The production train carried an attached rider through a roof that intersected the seated head space and cleared the wagon. The train continued and the rider emerged with 20 HP in this fixture. |
| Offline and restart | A disconnected passenger's train continued more than 18 nodes underground while consuming fuel. It paused for reconnect, activated the wagon and resumed. An offline seat blocked boarding and retrieval, and survived uncoupling, coupling, route replacement and access revocation. An orderly restart resumed dispatch with two offline seats and zero projections. Both clients then restored their original wagon seats. The same test also passed with two legacy tickets seeded with obsolete route and consist IDs. The guest also restored into a parked, unassigned wagon after route removal. |
| Reconnect faults | Injected activation delay exercised the temporary lease and then resumed dispatch. Failed projection creation timed out. A second disconnect during injected existing-data unavailability released the pause and allowed a later attempt. An explicit Stop during restoration kept distance and fuel fixed, and the timeout released temporary restrictions, requests and leases while preserving later physics changes. |
| Shared rails | Two occupied production consists passed each other in opposite directions and both riders retained their HP and attachments. Shared-track and freight regressions also preserved route removal, unassigned parking, and the existing contacts with unattached objects. |

The geometry module removed occupied-seat cache keys, limb, eye and hazard envelopes, and passenger-to-passenger and passenger-to-wagon comparisons. The lifecycle replaced exact recurring player-property audits with parent and identity checks. Voluntary exits use up to eight lateral candidates and native collision boxes. Railway-owned player state and any scoped activation lease are released with their runtime work.

## Performance sample

The same legacy mixed four-vehicle consist, including two attached riders, made a forward and reverse trip at up to 8 nodes/s on the same bent route. The previous workspace revision was `0ee81d9`. Its disposable baseline added counters at the existing geometry budget and seated checks. It preserved the same verified arrival coordinates, fuel use and 93 freight items in both runs. Geometry work below counts budget units spent by the terrain and shape verification calls. Callback p95 is sampled from each run's existing rolling scheduler window.

| Measurement | Previous | Task 10.1h.3 |
| --- | ---: | ---: |
| Geometry verification calls | 1,658 | 1,658 |
| Geometry work units | 1,342,538 | 131,859 |
| Recurring attachment checks, including old inner movement checks | 2,198 | 1,100 |
| Scheduler callback p95 | 16,729 µs | 8,607 µs |
| Active projections at arrival | 15 | 15 |
| Cold data loads | 0 | 0 |

Neither equivalent trip needed restoration. The separate remote reconnect fixture observed a temporary activation request and verified that it cleared. The cold freight fixture completed 181 data loads and finished with zero activation leases. These measurements describe the sampled routes and clients. The scheduler timings can vary with map residency and host load.

## Reproduction

Run these commands from the mod root. The test scripts create disposable worlds. Native runs use Xvfb or `RAIL_TEST_DISPLAY`. Set `XVFB` or `LUANTI_TEST_PORT` when needed. The keyboard fixture also uses Python Xlib and XTest.

```bash
python3 -m tools.generate_minecarts --check
bash tests/tier2p10/railway_core/run.sh geometry
RAIL_TEST_PRODUCTION_ENGINE=true bash tests/tier2p10/railway_core/run.sh geometry
RAIL_TEST_COAL_ENGINE=true bash tests/tier2p10/railway_core/run.sh geometry
PASSENGER_NATIVE_KEYS=true bash tests/tier2p10/passenger_minecart/run.sh
PASSENGER_LEGACY_TICKETS=true bash tests/tier2p10/passenger_minecart/run.sh
RAIL_TEST_COAL_ENGINE=true RAIL_TEST_SPEED=2 bash tests/tier2p10/railway_core/run.sh native
RAIL_TEST_PRODUCTION_ENGINE=true RAIL_TEST_GRADE_EXIT=true bash tests/tier2p10/railway_core/run.sh native
RAIL_TEST_PRODUCTION_ENGINE=true RAIL_TEST_LAYOUT=bend RAIL_TEST_PASSENGER_FAULTS=true bash tests/tier2p10/railway_core/run.sh native
RAIL_TEST_LAYOUT=bend RAIL_TEST_LEGACY_WAGON=true bash tests/tier2p10/railway_core/run.sh native
bash tests/tier2p10/railway_core/run.sh shared
bash tests/tier2p10/railway_core/run.sh freight
bash tests/tier2p10/railway_core/run.sh faults
bash tests/tier2p10/minecarts/run.sh
bash tests/tier2p10/biofuel_locomotive/run_interactions.sh
RAIL_TEST_COAL_ENGINE=true bash tests/tier2p10/biofuel_locomotive/run_interactions.sh
bash tests/tier2p10/biofuel_locomotive/run_checkpoint_faults.sh
RAIL_TEST_COAL_ENGINE=true bash tests/tier2p10/biofuel_locomotive/run_checkpoint_faults.sh
```

The existing Minecart T1/T2 fixture exercised native cargo inventory clicks, dropped-item collection, coupling, retrieval, and graded departure. The locomotive regressions covered survival interaction, both fuel denominations, checkpoint failure and restart reconciliation. English and Russian translation catalogs passed `msgfmt --check`. [Minecart regression](../minecarts/README.md) · [Biofuel regression](../biofuel_locomotive/README.md) · [Coal regression](../coal_locomotive/README.md)

## Coverage limits

Orderly restart was verified. Abrupt process termination and independent engine saves of player data and ModStorage remain outside the verified persistence scope. Dedicated gaps include native attachment refusal and permanently missing vehicle definitions. Reconnect distance in the fixture was tens of nodes. The stable vehicle lookup applies independently of logout position. Third-party player models and protection providers remain outside the native coverage. The local Coal boundary case simulates inactive track with the engine's active-block query.
