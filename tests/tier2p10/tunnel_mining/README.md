# Task 10.1e verification

The tunnel modes run through Luantorio's existing native drill callbacks. English and Russian were checked on Luanti 5.18.1 in disposable Minetest Game worlds. [Task specification](../../../Task%2010.1e.md) · [Drill architecture](../../../Luantorio%20Technical%20Architecture.md#tunnel-mining) · [Luanti 5.18.1 Lua API](https://github.com/luanti-org/luanti/blob/5.18.1/doc/lua_api.md)

## Geometry and clearance

T2 cuts a 2×3 section anchored at the left column. Legacy T3 cuts a 3×3 section anchored on the center column. Horizontal uses the center row for the target. Ascending uses the bottom row and Descending uses the top row. A new wall immediately ahead needs a one-node rise or fall to continue a 45-degree slope. The mode shapes the current section around the aimed block.

A native T2 session cut three successive sections per direction and walked into each of the nine sections. Ascending used a regular forward jump at every one-node step. Descending used forward walking. The fixture checked the player's resulting foot position and verified that the expected floor and ceiling blocks stayed in place. The three-high openings overlap by two vertical cells at a slope transition. That clearance was enough for the standard Minetest Game player. Future rolling stock or a larger collision box may need extra ceiling clearance.

The maintenance selector uses three directions with separate graphical cards and the dimensions for the held tier. The HUD shows the cross-section, eligible count, fuel or energy, head cost and any blocker. No target grid is displayed for an invalid face or with the drill unequipped. The preview uses the normal server eye position and conservatively declines rays through unavailable mapblocks.

## Server scenarios

The server suite verifies both tiers for all three patterns and four cardinal orientations. It compares exact ordered positions and checks the anchor, unique cells and bounds. It rejects tunnel modes on T1, tests missing, vertical, ambiguous and stale faces, and checks blockers including range, protection, unavailable data, liquids, crafted nodes, metadata and relatively harder material.

The suite covers mixed ore and Obsidian, partial-air sections, unchanged resources after rejection, exact Ethanol and FE costs, auto-refueling, the returned canister, loss of a canister between punch and dig, a full inventory, refused native digging, held-tool replacement and a callback mutating a pending block. The ordinary engine produced falling-sand and exposed-water updates. A second boot read back serialized T2 and legacy T3 tools with their mode, identity, head, exact resources and automatic-refuel preference. Legacy T3 remains unavailable through survival crafting.

The long-run fixture cut actual world nodes in 10-, 50- and 100-section corridors for each direction. It used the real engine digs on already-loaded terrain with a detached inventory actor and a controlled dig clock. Each run checked every cell of the cross-section and its supporting floor, plus exact resources. The native client separately supplied real input, player movement and collision verification.

| Direction | 10 sections | 50 sections | 100 sections |
| --- | ---: | ---: | ---: |
| Horizontal | 0.034 / 0.583 ms | 0.060 / 0.711 ms | 0.032 / 0.597 ms |
| Ascending | 0.036 / 0.587 ms | 0.039 / 0.674 ms | 0.039 / 0.667 ms |
| Descending | 0.036 / 0.743 ms | 0.041 / 0.723 ms | 0.040 / 0.708 ms |

Each cell gives the mean per section for the read-only preview calculation followed by both dig callbacks together. These measurements cover the local server fixture. The second boot passed the persistence check.

The older native drill fixture reproduced a Coal Power Plant-to-Charging Station failure on both the unmodified `0.1-alpha` tag and the tunnel implementation. A disposable copy omitted that separate power-chain setup and assertion. Its ordinary modes, materials, walking, guards, head replacement, manual legacy charging and restart passed on the tunnel implementation. The dedicated Transformer and biofuel-core suites passed separately.

## Commands

```bash
bash tests/tier2p10/tunnel_mining/run.sh
bash tests/tier2p10/biofuel/run.sh core
bash tests/tier2p6/run.sh transformer
LUANTI_CAPTURE_LANG=en python3 tests/tier2p10/tunnel_mining/capture.py /tmp/tunnel-en
LUANTI_CAPTURE_LANG=ru python3 tests/tier2p10/tunnel_mining/capture.py /tmp/tunnel-ru
```

The client script takes a new output directory and uses Xvfb, Pillow and python-xlib. `LUANTI_TEST_XVFB` may point to a specific Xvfb executable and `LUANTI_TEST_PORT` sets the local port. The client checks native dig input, walking and jumping, graphical mode selection, and preview cleanup after invalid aim and unequipping.

## Screenshots

- [Horizontal tunnel](../../../screenshots/tunnel-mining/horizontal.png)
- [Ascending tunnel](../../../screenshots/tunnel-mining/ascending.png)
- [Descending tunnel](../../../screenshots/tunnel-mining/descending.png)
- [Cross-section preview](../../../screenshots/tunnel-mining/preview.png)
- [English maintenance selector](../../../screenshots/tunnel-mining/maintenance-en.png) · [Russian maintenance selector](../../../screenshots/tunnel-mining/maintenance-ru.png)

The screenshots are local captures in the ignored `screenshots/` directory.
