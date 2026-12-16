# Luantorio — Tier 2 Heavy Industry
## Task 10.1h.1: Biofuel Locomotive

**Status:** Implemented. Verification scope and limitations are documented in the report below.

The Ethanol Engine, Biofuel Locomotive and railway controls are implemented. The [railway architecture](docs/architecture/railway.md#biofuel-locomotive) describes the survival workflow and recovery contract. The [verification report](tests/tier2p10/biofuel_locomotive/README.md) records the verified coverage and remaining limits.

### 1. Objective

Introduce the first survival-obtainable industrial locomotive using the implemented Universal Railway API.

The locomotive must provide economical industrial transportation using agricultural Ethanol. Its operating costs must remain practical for players who grow and harvest their own fuel crops.

Implement the Ethanol Engine component, Biofuel Locomotive, production model, manual refueling, basic route commissioning and locomotive controls.

Preserve the existing railway architecture.

### 2. Repository inspection

Follow the current `AGENTS.md`, including its agent orchestration and verification requirements.

Read:

- `Luantorio Technical Architecture.md`
- `docs/architecture/README.md`
- `docs/architecture/railway.md`
- `docs/architecture/fluids.md`
- `docs/architecture/agriculture.md`
- `docs/architecture/materials.md`
- `docs/architecture/mv-machines.md`
- `docs/architecture/core.md`
- `docs/architecture/modeling.md`
- `Task 10.1g.md`
- `api_railway.lua`
- `railway_routes.lua`
- `railway_geometry.lua`
- `railway_passengers.lua`
- `api_maploading.lua`
- `api_fluid_containers.lua`
- `api_tool_fuel.lua`
- `fermentation_recipes.lua`
- `components.lua`
- `crafts.lua`
- `wrench.lua`
- `init.lua`
- `mod.conf`
- `tests/tier2p10/railway_core/README.md`
- `tests/tier2p10/biofuel/README.md`

Use actual implemented contracts rather than the earlier railway design examples.

The verified baseline is Luanti 5.18.1 with Minetest Game release 38214. Confirm the local environment.

### 3. Scope

Implement:

- Ethanol Engine component.
- Biofuel Locomotive item and registered vehicle definition.
- Original production mesh, textures and inventory icons.
- Economical consist-dependent fuel accounting.
- Direction-dependent gradient consumption.
- Manual Ethanol Canister refueling.
- Safe locomotive placement and retrieval.
- Basic route creation and commissioning.
- Locomotive operating formspec.
- Runtime verification and balance measurements.

Do not implement:

- Production freight wagons.
- Production passenger wagons.
- Automatic refueling stations.
- Loading and unloading stations.
- Railway signaling or switches.
- New industrial rails.
- Diesel fuel or Tier 3 engines.
- Engine wear or maintenance consumables.
- Automatic farming or harvesting.
- Changes to existing fermentation recipes, crop yields or growth speeds.

Use existing research or test wagon profiles for loaded-consist verification.

Do not expose test wagons as survival content.

### 4. Ethanol Engine

Register:

```text
luantorio:ethanol_engine
```

English description: Ethanol Engine.

Russian description: Этаноловый двигатель.

Ordinary stackable crafting component, stack maximum 99.

Create an original 32×32 inventory icon consistent with existing Luantorio components.

#### Crafting recipe

Ordinary 3×3 crafting grid.

| | | |
|---|---|---|
| Reinforced Plate | Brass Tube | Reinforced Plate |
| Bearing | Steel Shaft | Bearing |
| Steel Gear | Basic Control Circuit | Steel Gear |

Exact item IDs:

```lua
{
    {"luantorio:reinforced_plate",
     "luantorio:brass_tube",
     "luantorio:reinforced_plate"},

    {"luantorio:bearing",
     "luantorio:steel_shaft",
     "luantorio:bearing"},

    {"luantorio:steel_gear",
     "luantorio:basic_control_circuit",
     "luantorio:steel_gear"},
}
```

Output: one `luantorio:ethanol_engine`.

Use existing component registrations and crafting helpers.

Do not introduce separate pistons, valves, spark plugs or crankshafts.

Do not use the existing Gearbox component in this recipe because its production requires an Electric Motor.

The Ethanol Engine is a passive crafting component. It does not generate FE.

### 5. Biofuel Locomotive

Register the inventory item and vehicle type using:

```text
luantorio:biofuel_locomotive
```

English description: Biofuel Locomotive.

Russian description: Биотопливный локомотив.

Use a normal empty vehicle item. It must not duplicate authoritative locomotive fuel or persistent identity in ItemStack metadata.

Suggested stack maximum: 1.

A newly crafted and placed locomotive starts with zero fuel.

#### Crafting recipe

| | | |
|---|---|---|
| Reinforced Plate | Brass Tube | Reinforced Plate |
| Industrial Casing | Ethanol Engine | Industrial Casing |
| Bearing | Steel Gear | Bearing |

Exact item IDs:

```lua
{
    {"luantorio:reinforced_plate",
     "luantorio:brass_tube",
     "luantorio:reinforced_plate"},

    {"luantorio:industrial_casing",
     "luantorio:ethanol_engine",
     "luantorio:industrial_casing"},

    {"luantorio:bearing",
     "luantorio:steel_gear",
     "luantorio:bearing"},
}
```

Output: one `luantorio:biofuel_locomotive`.

Verify recipe reachability through the existing Tier 2 production chain.

### 6. Locomotive capabilities

| Parameter | Value |
|---|---:|
| Fuel | Ethanol |
| Fuel units per liter | 400 |
| Tank capacity | 50 L |
| Integer fuel capacity | 20,000 units |
| Level speed | 8 geometric nodes/s |
| Uphill speed | 4 geometric nodes/s |
| Downhill speed | 4 geometric nodes/s |
| Curve speed | 4 geometric nodes/s |
| Acceleration | 4 nodes/s² |
| Service braking | 8 nodes/s² |
| Maximum wagons | 8 |
| Passenger seats | 0 |
| Cargo capacity | 0 |
| FE consumption | 0 |
| Engine wear | None |

The locomotive may push or pull its consist in either direction.

Do not require the locomotive to face the direction of travel.

Do not introduce traction degradation as a function of cargo weight in this task.

### 7. Fuel accounting

Retain the existing Ethanol convention:

```text
1 L Ethanol = 400 fuel units
5 L Ethanol Canister = 2,000 fuel units
50 L locomotive tank = 20,000 fuel units
```

The approved consumption coefficients are:

```text
Base locomotive cost: 0.20 fuel units per geometric node
Additional wagon cost: 0.05 fuel units per geometric node

Level multiplier: 1.0
Uphill multiplier: 2.0
Downhill multiplier: 0.5
```

On a uniform segment:

```lua
units_per_node =
    (0.20 + 0.05 * wagon_count) * grade_multiplier
```

Every attached wagon counts once, regardless of type, occupancy or cargo contents.

Do not introduce different costs for empty and loaded wagons.

### 8. Mixed-gradient fuel accounting

Calculate grade consumption independently for the locomotive and each attached wagon.

For committed movement distance `ds`:

```lua
cost = ds * (
    0.20 * locomotive_grade_multiplier
    + 0.05 * sum_of_wagon_grade_multipliers
)
```

Determine uphill and downhill from the direction of actual travel along the recorded route.

Do not infer the gradient from the locomotive's visual facing.

On a transition, the locomotive may be on a level segment while some wagons remain on a slope.

Integrate each vehicle's contribution over the actual traveled route interval.

Split the calculation at relevant segment boundaries, or use an equivalent deterministic cumulative-distance method.

The result must be independent of movement subdivision and must not significantly change with scheduler timestep.

Reversing the consist must correctly reverse the uphill and downhill classifications.

A horizontal curve retains the level fuel multiplier. Its speed restriction remains independent of fuel consumption.

### 9. Extend the existing propulsion registry

The current Railway API supports a constant `propulsion.units_per_node`.

Extend it with an optional structured fuel model.

Suggested definition:

```lua
propulsion = {
    capacity = 20000,
    level = 8,
    uphill = 4,
    downhill = 4,
    curve = 4,
    acceleration = 4,
    braking = 8,

    fuel_model = {
        units_per_liter = 400,
        base_units_per_node = 0.20,
        wagon_units_per_node = 0.05,
        level_multiplier = 1.0,
        uphill_multiplier = 2.0,
        downhill_multiplier = 0.5,
    },
}
```

Adapt the registration schema to the actual implementation.

Validate finite numbers, positive capacity, bounded coefficients and supported model parameters.

Preserve the existing constant-rate profiles and their saved fuel accounting.

Reject ambiguous definitions that select incompatible fuel models simultaneously.

Keep the structured model extensible for future diesel and electric locomotives without implementing those technologies.

Do not introduce arbitrary per-wagon callbacks in the movement hot path.

### 10. Fractional fuel conservation

Reuse the existing integer fuel balance and `fuel_credit` mechanism.

Calculate the exact fuel requirement for the proposed movement interval.

If the available balance is insufficient:

- Find the maximum affordable verified movement interval.
- Commit only that distance.
- Debit only its fuel requirement.
- Enter the existing out-of-fuel hold state.

Keep fractional credit bounded and persist it with the authoritative locomotive record.

Account for both remaining integer fuel and prepaid fractional credit when checking effective tank capacity.

Do not permit refilling above the physical 50 L capacity through fractional credit.

Movement, fuel debit and credit update must remain one coherent railway-state operation.

Verify that repeated short movements cannot exploit rounding.

### 11. Zero-consumption conditions

Consume no fuel when:

- Stationary.
- Waiting for dispatch.
- Waiting for map data.
- Waiting for loading or unloading.
- Blocked by an obstacle.
- Blocked by route damage.
- Waiting for recovery.
- Stopped because a validation budget is exhausted.
- The server is offline.

Consume fuel only for actual committed distance, including movement during acceleration and service braking.

No separate startup or idle cost is required.

Powered Rails provide no free propulsion.

Fuel exhaustion on a slope must hold the consist without downhill drift.

### 12. Approved balance reference

The following values are theoretical calculations, not measured runtime results.

#### Horizontal travel

| Consist | Units/node | Distance per liter | Ethanol/hour at 8 nodes/s |
|---|---:|---:|---:|
| Locomotive | 0.20 | 2,000 | 14.4 L |
| Locomotive + 1 wagon | 0.25 | 1,600 | 18.0 L |
| Locomotive + 4 wagons | 0.40 | 1,000 | 28.8 L |
| Locomotive + 8 wagons | 0.60 | 666.67 | 43.2 L |

#### Uniform 45-degree mining route

For elevation change `H`, one-way geometric length is:

```lua
length = H * math.sqrt(2)
```

The theoretical round-trip cost is:

```lua
liters = length
    * (0.20 + 0.05 * wagon_count)
    * (2.0 + 0.5)
    / 400
```

| Elevation change | Locomotive + 1 wagon | Locomotive + 4 wagons | Locomotive + 8 wagons |
|---:|---:|---:|---:|
| 128 | 0.283 L | 0.453 L | 0.679 L |
| 256 | 0.566 L | 0.905 L | 1.358 L |
| 512 | 1.131 L | 1.810 L | 2.715 L |
| 1024 | 2.263 L | 3.620 L | 5.431 L |
| 2048 | 4.525 L | 7.241 L | 10.861 L |

Actual trips include endpoint reserves, consist offsets, transition geometry and any level approaches. Compare runtime costs with an independently calculated reference for the actual committed intervals.

### 13. Agricultural balance requirements

The existing ordinary Wheat fermentation recipe consumes:

```text
4 Wheat
4 L Water
400 FE

Produces:
2 L Ethanol
1 Mulch
```

The Fermenter processes this recipe in 10 seconds at its existing 40 FE/s working rate.

One continuously supplied Fermenter can theoretically produce 720 L/hour using Wheat.

For the approved locomotive balance:

- A personal train continuously traveling at 8 nodes/s needs 36 Wheat/hour.
- A full eight-wagon train continuously traveling at 8 nodes/s needs 86.4 Wheat/hour.
- A four-wagon train completing two ideal 512-node-deep round trips needs approximately 3.62 L.
- Two full Wheat fermentation batches provide 4 L using 8 Wheat, 8 L Water and 800 FE, producing 2 Mulch.

Include water pumping and container filling when reporting the complete production energy cost.

Use the actual current recipes and registered Farming provider.

Do not increase fermentation output or change agriculture to compensate for an unfavorable result.

### 14. Farm sustainability verification

Measure or inspect the actual supported crop growth intervals, harvested item yield and seed availability.

Test or estimate practical farm production for:

- Ordinary wet soil.
- Mulched Soil.
- Fertilized Soil.
- Enriched Soil.

Include finite fertility and replenishment costs.

Do not assume that a fertilized crop's complete growth cycle receives the full nominal multiplier, since germination and already scheduled intervals retain their existing behavior.

Use representative farms of:

```text
16 plants
32 plants
64 plants
128 plants
```

Calculate sustainable Ethanol production for:

- One personal train.
- One four-wagon industrial train.
- One eight-wagon industrial train.
- Three industrial trains.

Compare movement duty cycles of 25%, 50%, 75% and 100%.

Do not require all trains to move continuously in a real gameplay scenario.

Distinguish:

- Measured harvests.
- Controlled accelerated test clocks.
- Source-derived growth and drop calculations.
- Theoretical long-term production.
- Actual fuel consumed in live railway trips.

Report farming labor and time separately from industrial processing time.

Do not silently treat manual harvesting as an automated process.

If the balance appears unsuitable, submit measured evidence and alternative coefficients for user approval. Retain the approved values until a change is authorized.

### 15. Manual refueling

Use the existing sealed 5 L Ethanol Canister:

```text
luantorio:ethanol_canister
```

Return:

```text
luantorio:empty_fuel_canister
```

One successful refueling operation transfers exactly 2,000 fuel units.

Require:

- Stationary locomotive.
- Authorized online player.
- Valid interaction distance.
- Exact vehicle identity.
- Current consist generation.
- Valid live route state.
- Ordinary registered full canister.
- Sufficient free tank capacity for the entire canister.
- Space for the returned empty canister.
- No unresolved transfer or recovery conflict.

Do not partially drain a sealed canister.

Reuse the existing Fluid Container API inspection and inventory-return planning.

Do not copy the handheld-tool tank limit into the locomotive implementation.

Do not allow refueling while moving.

Do not introduce automatic inventory refueling.

The initial production locomotive uses only the approved 5 L canister interface. Other container types may be added later.

### 16. Refueling transaction

The existing `railway.change_fuel()` method adjusts the railway balance only.

It does not own player inventory mutations.

Implement a guarded bridge between the player's inventory and the authoritative locomotive balance.

Preflight both resource owners before committing.

Recheck the exact canister stack, return capacity, locomotive identity, generation and available tank space.

A successful operation must:

- Consume one full canister.
- Return one empty canister.
- Credit exactly 2,000 units.

An ordinary rejected operation must leave both owners unchanged.

Use existing inventory snapshot, commit and rollback helpers where applicable.

If a write fails, restore only matching transaction state.

If rollback is uncertain, quarantine the affected operation and prevent further access to ambiguous railway resources.

Do not claim crash-atomicity across independently persisted player inventory and ModStorage.

Document any remaining interruption window and the required recovery procedure.

### 17. Production model

Create original locomotive artwork.

Visual direction:

- Compact underground mining locomotive.
- Low-profile engine enclosure.
- Industrial steel chassis.
- Four visible wheels.
- Protective engine panels.
- Small exhaust pipe.
- Fuel cap or fuel gauge.
- Clearly visible front and rear coupler points.
- Distinctive industrial color scheme.
- No driver cabin or passenger seat.

Use the repository's existing modeling conventions and tooling where applicable.

Do not force a moving entity into the static multiblock model pipeline.

Provide reproducible source files for the model and texture generation.

Use the existing railway visual projection interface.

The current registry supports a unit-scale OBJ mesh and texture.

Keep authoritative resources in the existing railway records.

Avoid separate permanent entities for decorative parts.

### 18. Initial geometry target

Use the verified compact railway geometry as the starting point.

Suggested production design envelope:

| Parameter | Initial target |
|---|---:|
| Body length | 0.70–0.90 nodes |
| Body width | 0.70–0.85 nodes |
| Body height | 0.60–0.80 nodes |
| Axle sample separation | approximately 0.84 nodes |
| Preferred vehicle pitch | 1.95 nodes initially |

These dimensions are modeling targets, not a certified final profile.

Choose the exact body offset, axle configuration, wheel bounds and coupler pivots from the real exported mesh and verified route geometry.

Preserve the initial 1.95-node reference spacing until a smaller spacing is validated with the actual rolling stock.

Register geometry using the real fields accepted by `railway_geometry.lua`.

Respect the existing bounded geometry limits and reservation corridor.

### 19. Wheel and rail contact

Resolve the research prototype's visibly floating wheels.

Inspect the actual rendered standard rail surface and the railway coordinate convention.

Align the wheel tread and axle center to the rail surface on:

- Horizontal track.
- Continuous 45-degree ascent.
- Continuous 45-degree descent.
- Level-to-grade transitions.
- Widened level bends.

Do not simply lower the whole locomotive without revalidating its body and underframe clearance.

Match rendered wheel geometry to the registered environmental bounds.

Small visually unavoidable discrepancies during sharp transitions are acceptable. Persistent floating wheels on straight track are not.

Keep axle-based body orientation.

Do not implement physical wheel forces or suspension simulation.

### 20. Geometry acceptance

The production locomotive must fit the existing Drill T2 2×3 tunnel on straight and continuous graded sections.

Validate:

- All four cardinal orientations.
- Forward and reverse movement.
- Level routes.
- Continuous 45-degree grades.
- Grade entry and exit.
- Supported widened bends.
- Mixed level and graded routes.

Use the existing terrain clearance margin and validator.

Minor decorative overlap between adjacent vehicles of the same consist remains explicitly permitted.

Do not relax terrain clearance or passenger safety to accommodate the locomotive mesh.

Include the approved directly attached longitudinal passenger test profile in mixed-consist compatibility tests.

Do not modify passenger attachment behavior.

### 21. Route commissioning

Provide the smallest usable survival route workflow required to operate the locomotive.

Reuse the existing route compilation and reservation API.

Prefer Factory Wrench interaction for selecting route endpoints.

The player should be able to:

1. Select the first existing rail endpoint.
2. Select the second existing rail endpoint.
3. Request route compilation.
4. Inspect the compilation result or failure reason.
5. Select the completed owned route for locomotive placement.

Use player-scoped, bounded interaction sessions.

Recheck exact endpoints, reach, permissions and session identity.

Expose route discovery progress and cancellation.

Do not create a separate route engine.

Do not introduce station nodes.

Keep the existing seven-node conservative reservation separation unchanged in this task.

Do not modify the existing reservation revision and migration rules.

### 22. Locomotive placement

Use the existing:

```lua
luantorio.railway.create_vehicle(
    type_id, placement, context
)
```

Inspect the actual return values and authorization requirements.

Require a valid owned route.

Calculate a legal initial track-relative coordinate that respects the vehicle's full extent and endpoint reserve.

Allow the locomotive to face either route orientation.

Do not place it outside the verified route.

Validate the exact held locomotive item and the player's interaction permissions.

A successful survival placement consumes exactly one locomotive item.

A rejected placement consumes nothing.

Creative placement must not bypass route safety or ownership checks.

Prevent stale or repeated placement requests from creating duplicate locomotives.

Account for inventory and ModStorage as separate persistence domains.

### 23. Locomotive interaction and retrieval

The existing railway projection entity is nonpointable in the core implementation.

Introduce a narrow, identity-validated interaction mechanism for production rolling stock.

Either enable an appropriate body selection box and guarded interaction callbacks, or use another existing compatible targeting method.

Do not make cosmetic entities authoritative.

A stale visual projection must not authorize an operation.

Use Factory Wrench or an explicit locomotive interface action for retrieval.

Ordinary pickup requires:

- Stationary isolated locomotive.
- Authorized owner.
- Valid live identity.
- Empty fuel tank.
- No passenger claim.
- No unresolved transaction.
- No attached wagons.
- Space for the returned locomotive item.

Reuse `railway.remove_vehicle()`.

A successful pickup returns exactly one locomotive item.

Provide a safe way to recover fuel in complete 5 L canisters using ordinary empty canisters.

Fuel amounts smaller than one full canister cannot be packed into partial containers.

If necessary, offer an explicit confirmed disposal of remaining fuel and fractional credit before pickup. Display the amount to be discarded and never discard it silently.

Do not allow retrieval to duplicate fuel or discard attached vehicles.

### 24. Locomotive interface

Create a practical formspec consistent with existing Luantorio machines and tools.

Display:

- Localized locomotive description.
- Fuel gauge.
- Ethanol liters and percentage.
- Current speed.
- Current state and blockage reason.
- Route identity or name.
- Current destination.
- Number of wagons.
- Level consumption in L per 1,000 geometric nodes.
- Estimated remaining level range.

Provide actions:

```text
Refuel
Recover Fuel
Start
Stop
Reverse
Route
Consist
```

Use only implemented operations.

For the Consist view, a read-only ordered vehicle list is sufficient.

Full production coupling UI will be completed during rolling-stock integration.

Start dispatches toward the selected legal endpoint in the current travel direction.

Stop requests the existing service braking operation.

Reverse requires a stationary consist.

Do not introduce free-form driving, throttle simulation or remote dispatch.

Distinguish a theoretical level range estimate from guaranteed range on the actual route.

Use viewer tokens and current record generation to reject stale formspec events.

Recheck access, proximity and state for every mutation.

### 25. Preserve existing behavior

Do not change:

- Vanilla Carts movement.
- Standard rail registrations.
- Existing drills and chainsaws.
- Existing tool fuel capacities.
- Fermenter recipes or speed.
- Crop growth or drop definitions.
- Fluid Filler behavior.
- Quarry maploading.
- Conveyor throughput.
- Existing railway passenger recovery.
- Existing constant-rate propulsion profiles.

Keep Carts and player API integrations optional.

If no compatible tracks are available, report the reason and reject locomotive placement without consuming the item.

### 26. Fuel-model automated tests

Test zero, one, four and eight wagons.

Cover:

- Horizontal travel.
- Uphill travel.
- Downhill travel.
- Reversed consist orientation.
- Pushing and pulling.
- Mixed gradients beneath different vehicles.
- Crossing a segment boundary within one movement update.
- Short repeated movements.
- Different timestep subdivisions.
- Insufficient fuel.
- Exact fuel exhaustion.
- Blocked movement.
- Delayed updates.
- Stationary waits.
- Power Rails.
- Fractional credit across save and restart.
- Capacity verification with fractional credit.
- Legacy constant-rate profiles.

Use an independent reference calculation.

Verify that rejected movement consumes no fuel.

Verify that no movement is credited without its corresponding fuel expenditure.

### 27. Item and interaction tests

Test:

- Both recipes.
- Correct localized descriptions.
- New locomotive starts empty.
- Placement on a valid owned route.
- Placement without a route.
- Insufficient route length.
- Protected or obstructed track.
- Unauthorized placement.
- Repeated placement requests.
- Stale projection interaction.
- Successful manual refueling.
- Nearly full tank rejection.
- Full inventory without return space.
- Invalid, worn or customized canisters.
- Refueling while moving.
- Recovering a full 5 L canister.
- Confirmed residual-fuel disposal.
- Retrieval while coupled.
- Retrieval with remaining fuel.
- Successful empty locomotive retrieval.
- Inventory and railway-state rollback failures.

No unexplained resource duplication or disappearance is acceptable.

### 28. Native client verification

Use actual Luanti clients.

Verify that a player can complete the survival workflow:

1. Craft the Ethanol Engine.
2. Craft the Biofuel Locomotive.
3. Register a standard rail route.
4. Place the locomotive.
5. Open its interface.
6. Refuel it.
7. Dispatch it.
8. Stop and reverse it.
9. Recover fuel.
10. Retrieve the isolated empty locomotive.

Exercise both level and steep underground routes.

Inspect actual rendered wheel contact and model clearance.

Verify mixed consists with test cargo and passenger wagons.

Preserve direct native passenger attachment with inherited wagon pitch and yaw.

Run representative tests at the approved 4 and 8 nodes/s speed bands.

Temporary screenshots and native visual captures may remain in disposable output directories. Do not commit unnecessary research captures.

### 29. Autonomous transportation and farm balance

Run unattended round trips with one, four and eight test wagons on representative routes.

Include:

- 512-node elevation change.
- A longer deep-mine route.
- Cold intermediate mapblocks.
- Stationary waiting periods.
- Orderly save and restart.

Record:

- Actual geometric distance.
- Actual uphill and downhill distance.
- Fuel consumed.
- Fractional credit.
- Effective travel speed.
- Waiting-for-map time.
- Cargo conservation.
- Existing-data loading calls.
- Forced activation count.
- Railway callback cost.

No permanent activation of intermediate route mapblocks is permitted.

Compare measured fuel requirements with the approved analytical model.

Calculate the agricultural supply required for the measured operating schedules.

Do not confuse configured locomotive speed with effective autonomous freight throughput.

### 30. Regression verification

Run relevant existing suites:

- Railway core.
- Biofuel.
- Tunnel mining.
- Agriculture.
- Industry progression.
- Conveyor throughput.
- Quarry and Filter Splitter.

Pay particular attention to:

- Existing constant-rate propulsion.
- Direct passenger attachment.
- Route reservation persistence.
- Decorative-overlap policy.
- Shared Mapblock Loading API.
- Integer resource accounting.
- Optional dependency behavior.

Report previously outstanding Railway Core verification gaps separately.

Do not claim they have been resolved unless actually tested.

### 31. Documentation and deliverables

Create or update:

```text
Task 10.1h.1.md
docs/architecture/railway.md
docs/architecture/materials.md
docs/architecture/core.md
docs/architecture/README.md
tests/tier2p10/biofuel_locomotive/README.md
tests/tier2p10/biofuel_locomotive/fuel_balance.md
tests/tier2p10/biofuel_locomotive/farm_balance.md
```

Include model sources, exported assets and reproducible validation commands.

Document actual:

- Component and locomotive recipes.
- Production geometry.
- Fuel model.
- Refueling and retrieval contracts.
- Route commissioning workflow.
- Locomotive controls.
- Fuel conservation results.
- Agricultural balance calculations.
- Native client evidence.
- Known limitations.

Update the architecture index and roadmap as appropriate.

Distinguish implemented production features from future rolling stock and station functionality.

### 32. Acceptance criteria

Task 10.1h.1 is complete when:

1. Ethanol Engine and Biofuel Locomotive are obtainable through the approved Tier 2 recipes.
2. The locomotive uses the existing Universal Railway API.
3. Survival placement, route commissioning and retrieval work.
4. The production model has credible wheel-to-rail alignment.
5. Straight graded 2×3 tunnel compatibility is verified.
6. Fuel consumption follows the approved consist-dependent and gradient-dependent coefficients.
7. Fuel accounting is independent of movement subdivision.
8. No fuel is consumed during stationary waits or rejected movement.
9. Manual refueling and fuel recovery conserve resources.
10. Autonomous journeys preserve cargo and fuel across orderly restart.
11. Existing passenger and freight test profiles remain compatible.
12. Agricultural fuel supply has been evaluated using actual supported crop mechanics.
13. Relevant regression suites pass.
14. No unapproved balance changes have been introduced.
15. Documentation reflects the actual production implementation.

If a test cannot be executed or a requirement cannot be satisfied, report the specific blocker.

Do not fabricate test success.

Do not automatically proceed to the next task.

### 33. Next task

After acceptance:

**Task 10.1h.2: Freight Rolling Stock**

Introduce Ore Minecart and Cargo Minecart with their final capacities, models, recipes and storage contracts.
