# Luantorio — Task 10.1h.1a
## Tier 1 Coal Locomotive

**Status:** Approved for production implementation.

### 1. Objective

Introduce an early industrial Coal Locomotive available during Tier 1 Electrification.

Reuse the implemented Universal Railway API and the existing Biofuel Locomotive infrastructure.

The Coal Locomotive must provide slower, smaller-scale railway transportation before the player gains access to agricultural Ethanol, Industrial Steel and MV assembly.

Preserve all approved Biofuel Locomotive characteristics.

### 2. Repository inspection

Follow the current `AGENTS.md` and its agent orchestration requirements.

Read:

- `Luantorio Technical Architecture.md`
- `docs/architecture/README.md`
- `docs/architecture/railway.md`
- `docs/architecture/materials.md`
- `docs/architecture/core.md`
- `docs/architecture/modeling.md`
- `Task 10.1g.md`
- `Task 10.1h.1.md`
- `api_railway.lua`
- `railway_fuel.lua`
- `railway_geometry.lua`
- `railway_routes.lua`
- `railway_passengers.lua`
- `biofuel_rolling_stock.lua`
- `biofuel_locomotive.lua`
- `api_maploading.lua`
- `api_fluid_containers.lua`
- `components.lua`
- `crafts.lua`
- `wrench.lua`
- `init.lua`
- `tools/generate_biofuel_locomotive.py`
- Existing railway core and Biofuel Locomotive verification reports.

The current Biofuel Locomotive implementation already provides structured gradient-dependent fuel accounting, production geometry, route commissioning, native interaction, manual fuel exchange and inventory conflict recovery.

Reuse these mechanisms rather than implementing a second railway subsystem.

### 3. Scope

Implement:

- Coal Locomotive item and registered vehicle definition.
- Original steam locomotive model, textures and inventory icon.
- Tier 1 crafting recipe.
- Coal-based propulsion.
- Locomotive-specific wagon limit.
- Manual coal loading and recovery.
- Shared locomotive interface and placement workflow.
- Compatibility with existing railway routes and rolling-stock profiles.
- Verification, balance measurements and documentation.

Do not implement:

- Steam or heat networks.
- Water consumption.
- Boiler pressure simulation.
- Engine wear.
- New industrial rails.
- Automatic coal refueling stations.
- Production freight or passenger wagons.
- New signaling or routing mechanics.
- Changes to Ethanol production or Biofuel Locomotive balance.

### 4. Coal Locomotive registration

Register:

```text
luantorio:coal_locomotive
```

English description: Coal Locomotive.

Russian description: Угольный локомотив.

Inventory stack maximum: 1.

A newly crafted and placed locomotive starts with zero fuel.

The inventory item represents an empty locomotive. Its authoritative identity and fuel balance exist only in the railway store while deployed.

### 5. Crafting recipe

Ordinary 3×3 crafting grid.

| | | |
|---|---|---|
| Iron Plate | Iron Rod | Iron Plate |
| Industrial Casing | Furnace | Industrial Casing |
| Bronze Bushing | Iron Gear | Bronze Bushing |

Exact recipe:

```lua
{
    {
        "luantorio:iron_plate",
        "luantorio:iron_rod",
        "luantorio:iron_plate",
    },
    {
        "luantorio:industrial_casing",
        "default:furnace",
        "luantorio:industrial_casing",
    },
    {
        "luantorio:bronze_bushing",
        "luantorio:iron_gear",
        "luantorio:bronze_bushing",
    },
}
```

Output: one `luantorio:coal_locomotive`.

Bronze Bushings provide the Tier 1 Constructor dependency.

The recipe must not require:

- Industrial Steel.
- Coal Coke.
- Coke Oven.
- Advanced Alloy Furnace.
- MV electricity.
- MV Assembler.
- Ethanol Engine.
- Ethanol production.

Verify reachability through the actual Tier 1 progression graph.

Do not add an artificial technology-unlock system.

### 6. Approved propulsion parameters

| Parameter | Value |
|---|---:|
| Fuel item | `default:coal_lump` |
| Fuel units per Coal Lump | 400 |
| Fuel capacity | 8,000 units |
| Coal-equivalent capacity | 20 lumps |
| Level speed | 4 geometric nodes/s |
| Uphill speed | 2 geometric nodes/s |
| Downhill speed | 2 geometric nodes/s |
| Curve speed | 2 geometric nodes/s |
| Acceleration | 2 nodes/s² |
| Service braking | 4 nodes/s² |
| Maximum attached wagons | 4 |
| Passenger seats | 0 |
| Cargo capacity | 0 |
| FE consumption | 0 |
| Water consumption | 0 |
| Engine wear | None |

The locomotive may push or pull its consist.

Movement and fuel accounting must remain independent of the locomotive's visual facing.

### 7. Fuel model

Reuse `railway_fuel.lua`.

Approved coefficients:

```text
Locomotive base cost: 0.60 units/node
Additional wagon cost: 0.15 units/node

Level multiplier: 1.0
Uphill multiplier: 2.0
Downhill multiplier: 0.5
```

For uniform gradients:

```lua
units_per_node =
    (0.60 + 0.15 * wagon_count)
    * grade_multiplier
```

For mixed gradients, use the existing independent vehicle-center interval integration:

```lua
cost = ds * (
    0.60 * locomotive_grade_multiplier
    + 0.15 * sum_of_wagon_grade_multipliers
)
```

Integrate each contribution over actual committed movement intervals.

Preserve:

- Segment-boundary integration.
- Direction-dependent gradients.
- Affordable partial movement.
- Fractional fuel credit.
- Existing delayed-update handling.
- Zero fuel consumption for rejected movement.

Do not introduce a separate coal movement solver.

### 8. Generic fuel definitions

The current structured fuel model contains `units_per_liter`, which describes Ethanol-specific accounting.

Separate fuel presentation and refueling denomination from the generic movement cost model.

Suggested additional profile metadata:

```lua
fuel_supply = {
    kind = "solid_item",
    item = "default:coal_lump",
    units_per_item = 400,
}
```

For Biofuel Locomotive, retain the existing Ethanol container adapter and 400 units per liter.

Adapt the exact schema to the implemented registry.

Do not silently reinterpret saved Ethanol units as coal units.

Preserve compatibility with:

- Existing Biofuel Locomotive records.
- Existing structured fuel profiles.
- Existing constant-rate test profiles.

Coal and Ethanol are distinct fuels.

A Coal Locomotive must reject Ethanol containers. A Biofuel Locomotive must reject coal.

Do not introduce fuel conversion between locomotives.

### 9. Consumption policy

Fuel is consumed only for actual committed distance.

Consume no fuel while:

- Stationary.
- Waiting for dispatch.
- Waiting for map data.
- Waiting at a station.
- Blocked by an obstruction.
- Awaiting repair.
- Awaiting passenger recovery.
- The server is stopped.

Do not require boiler warm-up, pressure recovery or idle combustion.

The water cycle is abstracted for this technological stage.

Fuel exhaustion must hold the consist safely, including on 45-degree slopes.

### 10. Locomotive-specific consist limits

The existing railway core has a global limit of one locomotive and eight wagons.

Extend propulsion or vehicle capabilities with an optional maximum wagon count.

Approved production limits:

```text
Coal Locomotive: 4 wagons
Biofuel Locomotive: 8 wagons
```

Preserve the global nine-vehicle safety limit.

Enforce the locomotive-specific limit during:

- Coupling.
- Consist reconstruction.
- Route assignment where applicable.
- Departure.
- Persistent record validation.

Do not enforce the limit only through the formspec.

Reject coupling a fifth wagon to a Coal Locomotive before changing membership.

Preserve stationary groups without locomotives and existing split-group reservation semantics.

Existing profiles without the new field retain their previous eight-wagon allowance.

### 11. Balance reference

The following values are theoretical and must be checked against runtime accounting.

#### Horizontal travel

| Consist | Cost in units/node | Distance per Coal Lump | Coal-equivalent consumption/hour at 4 nodes/s |
|---|---:|---:|---:|
| Locomotive | 0.60 | 666.67 | 21.6 |
| Locomotive + 1 wagon | 0.75 | 533.33 | 27.0 |
| Locomotive + 2 wagons | 0.90 | 444.44 | 32.4 |
| Locomotive + 4 wagons | 1.20 | 333.33 | 43.2 |

#### Ideal 45-degree round trips

For elevation change `H`:

```lua
length = H * math.sqrt(2)

coal_equivalent =
    length
    * (0.60 + 0.15 * wagon_count)
    * 2.5
    / 400
```

| Elevation change | Locomotive + 1 wagon | Locomotive + 4 wagons |
|---:|---:|---:|
| 128 | 0.849 coal | 1.358 coal |
| 256 | 1.697 coal | 2.715 coal |
| 512 | 3.394 coal | 5.431 coal |
| 1024 | 6.788 coal | 10.861 coal |
| 2048 | 13.576 coal | 21.722 coal |

Fractional coal values describe consumed energy equivalents, not partially consumed inventory items.

A complete four-wagon round trip with a 2,048-node elevation change exceeds the approved 20-lump capacity.

Do not silently enlarge the tank or reduce consumption to accommodate that route.

Refueling at the other endpoint or switching to the Tier 2 locomotive is the intended progression.

Actual runtime costs include approaches, endpoint reserves and committed vehicle offsets.

### 12. Manual coal loading

Accept only ordinary, registered `default:coal_lump` ItemStacks.

Each successful Refuel operation:

- Consumes exactly one Coal Lump.
- Adds exactly 400 fuel units.

There is no returned empty container.

Require:

- Stationary locomotive.
- Authorized online player.
- Valid interaction distance.
- Exact vehicle identity.
- Current consist generation.
- Sufficient capacity for the entire lump.
- Valid live route state.
- No unresolved transaction or recovery conflict.

Do not partially consume coal items.

Do not accept Coal Dust, Coal Coke, Charcoal, wood or arbitrary furnace fuels.

Do not automatically load coal from the player's inventory during movement.

A later station task may add automated loading.

### 13. Coal recovery and residual fuel

Recover Fuel returns one ordinary Coal Lump for exactly 400 stored integer fuel units.

Require sufficient inventory capacity and the same guarded locomotive state used for refueling.

Never round residual fuel upward into a recoverable lump.

If less than 400 effective units remain, provide an explicitly confirmed residual-disposal action, following the existing Biofuel Locomotive policy.

Display the exact amount being discarded.

Account for both the integer fuel balance and fractional credit.

Retrieval requires a completely empty locomotive.

### 14. Inventory transaction reuse

Reuse and, where necessary, generalize the existing guarded inventory exchange infrastructure in `biofuel_locomotive.lua`.

Do not create a second independent transaction implementation.

Preserve:

- Exact inventory snapshots.
- Matching-slot restoration.
- Exact railway fuel mutations.
- Checkpoint verification.
- Player workflow fencing.
- Consist quarantine.
- Conflict recovery records.

A rejected operation must leave both owners unchanged.

An uncertain operation must fail closed.

Do not claim crash-atomicity across independently persisted player inventory and ModStorage.

Include coal-specific fault-injection tests.

### 15. Shared locomotive controls

Refactor the existing locomotive interaction code into a shared profile-driven mechanism where appropriate.

Reuse:

- Factory Wrench route commissioning.
- Route selection.
- Endpoint placement.
- Locomotive targeting.
- Viewer tokens.
- Owner authorization.
- Generation checks.
- Start, Stop and Reverse.
- Consist inspection.
- Retrieval.
- Inventory recovery.

Do not create separate route workflows or duplicate formspec event handlers for the two locomotive types.

Keep existing Biofuel Locomotive behavior and IDs unchanged.

### 16. Coal Locomotive formspec

Display:

- Coal Locomotive description.
- Current operating state.
- Blockage reason.
- Current speed.
- Route and destination.
- Wagon count out of four.
- Fuel gauge.
- Coal-equivalent fuel balance out of 20.
- Estimated level consumption per 1,000 geometric nodes.
- Estimated remaining level range.

Actions:

```text
Refuel
Recover Fuel
Start
Stop
Reverse
Route
Consist
Retrieve
```

Provide residual disposal when appropriate.

Do not display the coal balance in liters.

Do not display an Ethanol gauge or container return instructions for the Coal Locomotive.

Use English and Russian translations.

### 17. Production model

Create an original compact industrial steam locomotive.

Visual direction:

- Short cylindrical boiler.
- Small chimney.
- Coal bunker.
- Compact iron chassis.
- Four visible wheels.
- External mechanical drive rods.
- Clearly visible front and rear couplers.
- Dark iron, brass and muted industrial paint.
- No driver cabin.

The model must be visibly distinguishable from the Biofuel Locomotive.

Use reproducible asset generation and the existing unit-scale OBJ projection interface.

Create an original inventory icon consistent with Luantorio.

Do not add permanent entities for chimney, rods or decorative components.

Animated exhaust and rotating mechanical parts are not required.

### 18. Geometry and rail alignment

Use the verified Biofuel Locomotive geometry as a starting reference.

Its current production profile uses:

```text
Body length: 0.90 nodes
Body width: 0.72 nodes
Body height: 0.42 nodes
Axle spacing: 0.80 nodes
Body offset Y: 0.34 nodes
Preferred pitch: 1.95 nodes
Endpoint reserve: 0.55 nodes
Rail surface alignment: enabled
```

These are existing Biofuel Locomotive values, not mandatory final Coal Locomotive dimensions.

Choose the actual boiler height and chassis dimensions from the exported model.

Register matching geometry and wheel bounds.

Reuse `rail_surface` alignment and integrated wheel support.

Preserve the 1.95-node reference coupling pitch unless a different compatible profile has been validated.

Verify wheel contact and terrain clearance on:

- Level track.
- Continuous 45-degree grades.
- Grade transitions.
- Supported widened bends.
- All four cardinal orientations.
- Forward and reverse travel.

Retain the existing environmental clearance margin.

Minor visual overlap between neighboring vehicles remains allowed.

Do not relax passenger safety or terrain obstruction checks.

### 19. Rolling-stock compatibility

Both locomotives use the same general railway framework.

Coal Locomotive must support:

- Freight-only consists.
- Passenger-only consists.
- Mixed consists.
- Autonomous unoccupied operation.
- Direct native passenger attachment in compatible wagon profiles.

Test with existing isolated wagon fixtures.

Do not register production wagons during this task.

The four-wagon limit includes every attached wagon, regardless of type or occupancy.

Do not impose a separate wagon technology restriction unless the user approves one later.

### 20. Future Tier availability

Update the roadmap to reflect the approved progression:

| Component | Tier |
|---|---:|
| Coal Locomotive | 1 |
| Cargo Minecart | 1 |
| Passenger Minecart | 1 |
| Railway Station | 1 |
| Minecart Loader | 1 |
| Minecart Unloader | 1 |
| Coal Refueling Station | 1 |
| Biofuel Locomotive | 2 |
| Ore Minecart | 2 |
| Ethanol Refueling Station | 2 |

Only the Coal Locomotive is new production content in this task.

The remaining entries are planned availability, not implemented features.

Existing Tier 1 wagons and infrastructure must remain compatible with future locomotives.

Do not require replacing standard rails when upgrading traction technology.

### 21. Automated verification

Cover:

- Exact crafting recipe.
- Tier 1 reachability.
- Absence of Tier 2 dependencies.
- Valid registration and empty initial fuel state.
- Zero-, one-, two- and four-wagon fuel accounting.
- Rejection of a fifth wagon.
- Existing eight-wagon Biofuel Locomotive compatibility.
- Uniform and mixed gradients.
- Reverse travel and reversed locomotive orientation.
- Different movement subdivisions.
- Exact exhaustion and affordable partial movement.
- Fractional credit across restart.
- Capacity limits.
- Stationary fuel recovery.
- Confirmed residual disposal.
- Invalid fuel item rejection.
- Stale projection and generation rejection.
- Unauthorized refueling and retrieval.
- Inventory and checkpoint fault recovery.
- Existing route reservation semantics.

Use independent analytical fuel reference calculations.

### 22. Native client verification

Use actual Luanti clients.

Complete the survival workflow:

1. Produce the required Tier 1 components.
2. Craft a Coal Locomotive.
3. Commission a route using Factory Wrench.
4. Place the locomotive.
5. Load coal through the interface.
6. Start the locomotive.
7. Request service braking.
8. Reverse the direction.
9. Recover unused coal.
10. Confirm disposal of a residual balance if present.
11. Retrieve the empty isolated locomotive.

Test level and steep underground routes.

Verify straight graded 2×3 tunnel compatibility.

Test mixed passenger and freight consists with the existing longitudinal passenger profile.

Inspect actual rendered wheels, boiler, chimney and couplers.

Preserve native player attachment and the existing passenger safety contract.

### 23. Autonomous and balance testing

Run representative unattended routes using one and four test wagons.

Include:

- Horizontal transportation.
- A 512-node elevation-change route.
- A longer deep-mine route.
- Cold intermediate mapblocks.
- Stationary waiting.
- Orderly save and restart.

Record:

- Actual committed geometric distance.
- Coal-equivalent consumption.
- Integer balance and fractional credit.
- Effective travel speed.
- Waiting-for-map time.
- Cargo conservation.
- Map data loading.
- Forced activation count.
- Railway scheduler cost.

Verify no fuel consumption during stationary waits.

Compare with the theoretical balance and the existing Biofuel Locomotive measurements.

Report measured limitations separately.

Do not change approved fuel coefficients automatically.

### 24. Regression requirements

Preserve and rerun relevant tests for:

- Railway core.
- Biofuel Locomotive.
- Constant-rate propulsion.
- Passenger attachment and recovery.
- Route compilation and reservation.
- Existing-only maploading.
- Inventory exchange and conflict recovery.
- Industry progression.
- Optional Carts dependency behavior.

Do not claim previously outstanding verification gaps are resolved unless actually tested.

### 25. Documentation

Create:

```text
Task 10.1h.1a.md
tests/tier2p10/coal_locomotive/README.md
tests/tier2p10/coal_locomotive/fuel_balance.md
```

Update:

- `AGENTS.md`
- `docs/architecture/railway.md`
- `docs/architecture/materials.md`
- `docs/architecture/core.md`
- Architecture and verification indexes.
- Project roadmap.

Document actual registration fields, model dimensions, recipe, fuel handling, wagon limits, common locomotive controls and recovery semantics.

Include reproducible model generation and verification commands.

### 26. Acceptance criteria

Task 10.1h.1a is complete when:

1. Coal Locomotive is obtainable at Tier 1.
2. No Tier 2 industrial dependency is introduced.
3. The locomotive uses the shared railway and propulsion engine.
4. Approved speeds and fuel coefficients are implemented.
5. The four-wagon limit is enforced by the core.
6. Biofuel Locomotive retains its eight-wagon limit and original balance.
7. Manual coal loading and recovery conserve resources.
8. The production model has credible wheel alignment.
9. Existing graded 2×3 tunnels pass the required geometry checks.
10. Autonomous movement and ordinary restart preserve resources.
11. Passenger and mixed test consists remain compatible.
12. Shared interaction workflows work for both locomotives.
13. Relevant regression tests pass.
14. Documentation reflects actual implementation.

Report unexecuted tests and unresolved blockers.

Do not fabricate measurements or successful verification.

Do not automatically begin production wagon implementation.

### 27. Next task

After acceptance:

**Task 10.1h.2: Freight Rolling Stock**

Design and implement the Tier 1 Cargo Minecart and Tier 2 Ore Minecart using the shared railway storage and movement infrastructure.

### Implementation and verification

The Coal Locomotive is registered in `coal_rolling_stock.lua`. Its standard 3×3 recipe is in `crafts.lua`. The two locomotive items share commissioning, controls and inventory exchanges in `locomotive.lua`. The railway core validates each locomotive's wagon limit when rebuilding groups and checking route assignment, departure and saved state. [Railway architecture](docs/architecture/railway.md) · [Verification and commands](tests/tier2p10/coal_locomotive/README.md) · [Measured fuel balance](tests/tier2p10/coal_locomotive/fuel_balance.md)
