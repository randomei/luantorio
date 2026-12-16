# Task 10.1h.2 Minecart verification

The fixture uses Luanti 5.18.1 and Minetest Game release 38214 in disposable SQLite worlds. The headless client uses Xvfb and python-xlib to exercise the ordinary Luanti inventory UI. [Production contracts](../../../docs/architecture/railway.md#minecarts) · [Recipe grids](../../../docs/architecture/materials.md#minecart-crafting)

## Reproduce

Run from the Luantorio mod directory. Set `XVFB` to an alternate Xvfb binary if required. Each runner accepts a fresh output directory for its world and logs.

```bash
python -m tools.generate_minecarts --check
bash tests/tier2p10/minecarts/run.sh
MINECART_NATIVE=false MINECART_VERIFY_SAVE=true bash tests/tier2p10/minecarts/run.sh
RAIL_TEST_MINECARTS=true BIOFUEL_TEST_DEPTH=35 bash tests/tier2p10/biofuel_locomotive/run.sh
RAIL_TEST_MINECARTS=true RAIL_TEST_COAL_ENGINE=true BIOFUEL_TEST_DEPTH=35 bash tests/tier2p10/biofuel_locomotive/run.sh
RAIL_TEST_MINECARTS=true RAIL_TEST_MINECART_BEND=true BIOFUEL_TEST_DEPTH=35 bash tests/tier2p10/biofuel_locomotive/run.sh
RAIL_TEST_MINECARTS=true RAIL_TEST_MINECART_BEND=true RAIL_TEST_COAL_ENGINE=true BIOFUEL_TEST_DEPTH=35 bash tests/tier2p10/biofuel_locomotive/run.sh
```

## Results

- Asset regeneration was byte-identical. OBJ validation found 840 triangles on T1 and 864 on T2, with every exported vertex inside the registered chassis and axle boxes. The rendered inventory media show the open interiors and the two different chassis finishes.
- The server fixture checked both engine craft results, empty placement, both slot counts, name/count restrictions, an exact metadata-bearing world-item remainder, checkpoint rollback, denied pickup behind terrain and protection, custom pickup restrictions, projection reconstruction, three attached representatives and empty retrieval. Only the receiving wagon was credited when two adjacent carts were projected. A stationary T1 picked up a worn stack on a 45-degree grade and preserved a fueled T2 Drill. Its cargo child stayed attached, its detached view closed at departure, and cargo pickup remained disabled in motion. A second connected player was denied access while the owner had the form open.
- The native client crafted T1, upgraded the empty item to T2, placed a T1 on an owned rail, and opened both native inventory forms. It split a stack, shift-clicked a worn tool into the wagon, swapped that tool with a filled Ethanol Canister, moved cargo from slot 3 to slot 8, merged it back into the player inventory and recovered after a rejected checkpoint. A shift-click into a full player inventory left the cargo and all player slots intact. The client also threw a worn tool into the opening, placed a T2 from a terminal coupler, uncoupled it through the Factory Wrench and retrieved it with the native form. The cart's original center was preserved during coupled placement.
- A disposable restart with an unknown saved item kept the exact unknown slot and its neighbor. The consist entered recovery and its cargo adapter denied access. The craft guard also rejected an upgrade with a tagged T1 input.
- Four-wagon Coal and eight-wagon Biofuel consists used both minecart tiers. They completed forward and reverse runs through 2×3 tunnel grades with up to 70 nodes of rise, preserved every saved slot including worn and metadata-bearing stacks and filled Ethanol Canisters, and matched independent distance-based fuel calculations. Both runs restarted orderly during dispatch and restored exact fuel and slot snapshots. Existing-map data loads were observed with zero permanent activation, zero force-load calls and zero active leases.
- Both maximum consists completed a widened right-angle tunnel bend in both directions after an orderly restart. The Coal travel distances were 78.9 and 79.1 nodes and the Biofuel distances were 71.1 and 71.3 nodes. Coupled placement beyond each locomotive's wagon limit was rejected with the existing consist unchanged.
- Fresh existing regressions passed for the railway geometry matrix, legacy freight restart, external count-transfer reconciliation, native passenger recovery, a widened passenger bend, both locomotive checkpoint suites, the industry and storage integration suite, conveyor machine integration and the shared mapblock-loading limit check.

The transport fixture checks exact cargo at each sampled position and after reconstruction from ModStorage. Its independent fuel reference integrates each vehicle center on the rail segments and compares the recorded balance continuously.

## Limits

Player inventories, world entities and ModStorage save independently. A process kill in the cross-domain save window can leave an earlier source state and a later destination state, or the reverse. Confirmed runtime write failures are rolled back and observed ambiguous operations are fenced with evidence. The abrupt-kill window and a native inventory write that fails during rollback were not exercised in this task.

The asset review used the generated inventory media. Attachment and clearance checks cover model movement. A separate visual review of all cargo counts on a moving grade and an injected ambiguous world-entity write remain outside the executed coverage.
