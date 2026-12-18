# Luantorio workspace notes

Luantorio is an industrial and logistics mod for Luanti. Its internal mod ID is `luantorio`. Core logistics include networked bulk caches, 32-slot strongboxes and virtual conveyor lines.

## Documentation and selective loading

- Start with the [architecture index](docs/architecture/README.md). Read only the subsystem documents relevant to the assigned task. Follow their dependency and verification links when the change crosses those boundaries. Share the relevant paths when assigning work to an agent.
- Use [core conventions](docs/architecture/core.md) for shared Lua style and module load order. Read the actual implementation and relevant task specification when changing a contract. Record subsystem details in the corresponding architecture document and test results in the verification report.
- Use the Lua API from [Luanti's Git repository](https://github.com/luanti-org/luanti) at `doc/lua_api.md` for the installed engine version.
- Use the repository-local [Luantorio Multiblock Modeler skill](.agents/skills/luantorio-multiblock-modeler/SKILL.md) and [Modeling Toolkit](docs/architecture/modeling.md) for formed multiblock visuals. Preserve the approved structure and runtime port declarations. Review actual exported previews, validate against Lua registration and resolve technical failures before integration. Geometry budgets are advisory.

## Coding and compatibility

- Use the `core` namespace. Write identifiers, comments and source strings in English. Use the owning mod's translator for user-facing strings and maintain both English and Russian catalogs.
- Preserve registered IDs, persisted resources and work, callback behavior and supported migration paths. Keep vanilla steel IDs intact for Iron, including `default:steel_ingot`. Change only their displayed names. Industrial Steel uses `luantorio:steel_ingot`. See [materials and progression](docs/architecture/materials.md).
- Reuse shared storage, network and multiblock APIs. Use hashed node positions for traversal and position indexes. Restore required tables when loading JSON records, including queues encoded as null.
- Treat `ignore` as unavailable map data. Keep saved queues, ownership and reservations until identity and availability can be verified. Use bounded existing-mapblock loading only where the subsystem permits it. Autonomous excavation must never generate terrain.

## Resource ownership and transactions

- Give each inventory, queue, tank, pipe segment and FE balance one authoritative owner. Belts and lifts use virtual queues, and cosmetic entities carry no resources or authority. Name-and-count automation must preserve stacks with wear or custom metadata by leaving them at the source.
- Use `luantorio.multiblock` with declarative layers and one controller for all machine resources and progress. Casings and ports own bindings. Checked cells, including required air, are reserved exclusively. A structure may have one energy input and one energy output with independent roles, tiers and external faces. Both may address the same buffer.
- Validate live node and controller identities, placement, binding generation, port role, tier and external face before transferring. Keep incompatible tiers isolated at topology and transfer boundaries. Use physical positions for electrical participation. Cables and port proxies hold zero FE.
- Use integer FE and liters. Energy and fluid schedulers budget from starting balances and free space, reserve both sides before committing, and defer newly received resources and newly freed space to the next cycle. Preserve separate source and destination limits, conservation and domain-specific rules for loss and disposal.
- For recipe processing, verify complete output capacity and revalidate the inputs and balances before mutation. Commit recipe debits, outputs and work as one guarded logical operation with the existing rollback and failure handling. Spent FE stays consumed when work is cancelled or invalidated. Keep historical network deliveries, extraction, drainage and power out of catch-up. Use only the eligible time, actual local resources and free capacity supported by the machine.
- Luanti saves nodes and ModStorage separately. Preserve checkpoint and reconciliation behavior without assuming crash atomicity. Leave unavailable transfers at the source and reject stale identities during reload or retry.

- Railway routes can share track. Consists own their position and vehicle resources. Seat reservations follow stable wagon IDs across offline travel and changes to the consist. Native player attachments are transient and passenger bodies are outside movement clearance. The route builder provides rider clearance. Use bounded existing-data loading, validate the full swept consist and keep rolling-stock projections transient. See [railway architecture](docs/architecture/railway.md).
- Keep minecart ItemStacks on the stable vehicle record. Detached inventories and decorative objects are transient views. Reconcile native cargo moves after engine callbacks and preserve exact remainders for dropped-item pickup.
- Keep Coal and Ethanol denominations in locomotive fuel adapters. Use the common distance-based solver, guarded inventory exchange, and core consist validation for both locomotives.
- Keep station fuel in the railway checkpoint with locomotive fuel. Fence station service by placement, orientation, route and consist identity. Live map data must confirm the station ID and stopping marker before any automatic transfer.
- Persist railway arrival order, service stage and remaining eligible time. Only the verified FIFO head can service a train. Check timeout before fuel and cargo, checkpoint the end of consist-wide unloading before loading, and keep completed or expired visits closed across pause and restart.
- Keep timetables and consist cursors in the railway checkpoint. Commit each automatic target and cursor together before releasing station service. Resume a saved leg only after validating the plan, route, consist and expected station. Keep timed waits tied to verified live service and preserve explicit Stop across passenger restoration and restart.

## Protection and lifecycle

- Recheck authorization, protection, exact placement or ItemStack identity and applicable callbacks at the mutation boundary. Preserve placement provenance across node transitions. Autonomous mining requires the explicit geological whitelist, authorization for custom protection and compatible dig observers.
- Unavailable data suspends a structure. Structural damage stops production and transfers and requires manual repair and reactivation. Keep the reservation until it is released through the lifecycle API.
- Visual swaps preserve metadata, original node and param2, and resource ownership. Validate the full current binding before restoration. Check newly occupied collision volume against nearby players and physical entities, then defer blocked or unavailable restorations through guarded member metadata. An old pending position alone cannot authorize a replacement.

## Verification

- Use disposable worlds for runtime checks. Exercise the affected live entry points and relevant save, recovery, ownership and protection cases. Check existing fixtures and evidence through the [verification index](docs/architecture/README.md#verification).
- Distinguish offline or static checks, server integration and actual Luanti client verification. Report the engine version and scope where relevant. Report unexecuted coverage and unresolved limitations without treating prior evidence as a fresh run.

