# Autonomous mining

[Architecture index](README.md)

## 26. MV Gantry Quarry and Filter Splitter

The 5×3×3 Quarry uses the layers `SSSSS/SSSSS/SSSSS`, `RRCRO/R...R/RRERR`, and `R...R/R...R/RRRRR`, bottom to top and front to back. S is Industrial Casing and R is Reinforced Casing. There are 36 physical members and nine reserved air positions. C is the front-center controller. O exposes item output to the right at local (2, 0, 0). E is MV input facing the rear at (0, 0, 2). The controller holds 16000 FE with a 320 FE/s MV intake and sixteen output slots. It invests up to 160 FE and examines up to 32 coordinates per live one-second callback.

The controller crafting grid uses Molybdenum Steel Plate / Industrial Drill Bit / Molybdenum Steel Plate, Heavy-Duty Bearing / Reinforced Casing / Gearbox, and Servo Motor / Basic Control Circuit / Servo Motor. The permanent Drill Bit is made in the MV Assembler from a Molybdenum Steel Shaft and four Carbide Cutting Inserts for 1920 FE. A vertical Iron Rod, Copper Wire, and Iron Plate craft yields four Quarry Markers.

### Area and excavation

Form the Quarry with the Factory Wrench. Put all four markers at the controller elevation, choose Link Markers in the controller, and right-click each marker with the wrench in any order. Confirm the calculated region and press Start. At rotation zero the near excavation row is local Z = −2, with a 3–9-node length extending toward negative Z. Local X begins at `-floor(width/2)` with width 3–9. Even widths extend one node farther left. Markers sit one node outside each corner. The first layer is one node below the markers. Depth runs from 1 through 32. The region, marker layout, and port faces rotate together. The boundary display expires and places no terrain.

Sessions bind the owner's name, controller UID, instance and generation, and all four selected marker UIDs. The persistent spatial index maps reserved cuboids and markers to controller identity. It blocks conflicts with installed structures and other reservations. Pause, waiting, and completed passes keep reservations. Release Area and unforming release them. The current region and excavation resources stay with the controller. A new confirmed configuration or a manual rescan resets the cursor without refunding spent work. Traversal version 1 descends world-Y layers. It visits intersecting mapblocks in Z then X order and uses alternate X directions on consecutive world-Z rows within each block. The persisted zero-based cursor determines the exact next position.

### Mining and safety

`luantorio.mining.register_material` adds vetted standard-dig nodes to the exact-name geological whitelist. `inspect` validates the node and its side effects. `prepare` evaluates the ordinary drop once and reuses a compatible saved result. `execute` rechecks the prepared target and current authorization before removing it. Soil, Sand and Gravel cost 40 FE, Stone 80 FE, ore 160 FE and Obsidian 240 FE. Air and vanilla Water, River Water and Lava of both forms are free skips. Excavation never generates items for skipped nodes. An unsupported solid stops the cursor.

The adapter uses the installed node's ordinary drop definition, synchronous removal, and the engine falling check. It evaluates adjacent attachments and panes, bounded falling columns and landing paths, and immediate liquid exposure. Compatible external callbacks can register an automated observer. Player-only callbacks are excluded from autonomous execution, and unaudited dig hooks block it. Unsupported callbacks, timers, metadata and uncertain support paths stop the Quarry. The Quarry rechecks the persisted owner's interact permission and node protection. Protection mods must supply a strict `register_authorizer` adapter for offline authorization. The preflight uses no player ObjectRef. Previously unmarked buildings made of geological blocks can resemble natural terrain. Ordinary player placement marks supported geology in node metadata. Normal falling and liquid behavior can reshape the pit after a cut.

The entire saved drop must fit the controller output before any new work. FE and invested work are separate. A 240 FE target can carry 160 FE of work into the next live callback and leave 80 FE of that callback for a subsequent target. Before removal, the controller writes a bounded interruption record. Confirmed removal credits verified output, FE and cursor writes, then clears the record. A definite failure leaves the cursor. An uncertain interruption stops the machine and quarantines the pass until the owner inspects and abandons it. Normal saves preserve the exact cursor and prepared result. Independent mapblock and ModStorage writes prevent unconditional crash atomicity.

### Autonomous loading

Discovery persists only placement and binding identity. Transient references are reacquired and checked independently from the readiness of the node data.

`luantorio.maploading` normalizes positions to 16³ mapblocks with floor division. Its request, acquire, preload and release functions manage engine transient references by placement and activation identity. Shared owners retain one engine reference. The per-Quarry budget is up to eight stationary blocks, the current excavation block and one data-only preload. The bounded manager stages activation groups serially and rolls back incomplete groups on failure. Defaults are 64 active blocks, four acquisition or preload operations per cycle, and five seconds before retry. The engine timeout and forceload settings still apply.

Existing data is read with `core.load_area`. Before requesting a transient engine reference, the manager requires resident data throughout the block and rejects ignore cells. Production also requires the exact target in an active mapblock. The Quarry never calls `emerge_area`. On ordinary restart the bounded discovery index revalidates the saved placement and resumes its live one-second timer with its saved progress. The Quarry has no catch-up handler. Waiting for energy, output space or available terrain releases the excavation lease. Pause, completion and structural failure release station leases. Activation covers only the Quarry and current excavation window. Put generators and output machinery close enough to be in those blocks or independently keep them active.

The railway core registers bounded data-only requests with the same manager. The manager services railway reads and Quarry discovery and leases within the shared acquisition allowance. Data requests recheck the actual node and take no lease. [Railway maploading](railway.md#budgets)

### Presentation and sorting

The stationary model uses 36 formed mappings and an active controller with the same geometry. The external frame aligns with the markers. A bridge, trolley, scaled shaft, and rotating bit follow the authoritative target. These five optional objects exist only for nearby viewers during work and have no inventory, persistence or collision. The operating panel displays marker and cursor information, power, work, leases and blockage. The boundary view uses temporary particles.

The [Filter Splitter routing and crafting contract](transport.md#filter-splitter) is documented with other item junctions.
