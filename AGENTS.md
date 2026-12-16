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

- Railway routes can share track. Consists own their position, vehicle resources and passenger claims. Use bounded existing-data loading, validate the full swept consist and keep rolling-stock projections transient. See [railway architecture](docs/architecture/railway.md).
- Keep minecart ItemStacks on the stable vehicle record. Detached inventories and decorative objects are transient views. Reconcile native cargo moves after engine callbacks and preserve exact remainders for dropped-item pickup.
- Keep Coal and Ethanol denominations in locomotive fuel adapters. Use the common distance-based solver, guarded inventory exchange, and core consist validation for both locomotives.

## Protection and lifecycle

- Recheck authorization, protection, exact placement or ItemStack identity and applicable callbacks at the mutation boundary. Preserve placement provenance across node transitions. Autonomous mining requires the explicit geological whitelist, authorization for custom protection and compatible dig observers.
- Unavailable data suspends a structure. Structural damage stops production and transfers and requires manual repair and reactivation. Keep the reservation until it is released through the lifecycle API.
- Visual swaps preserve metadata, original node and param2, and resource ownership. Validate the full current binding before restoration. Check newly occupied collision volume against nearby players and physical entities, then defer blocked or unavailable restorations through guarded member metadata. An old pending position alone cannot authorize a replacement.

## Verification

- Use disposable worlds for runtime checks. Exercise the affected live entry points and relevant save, recovery, ownership and protection cases. Check existing fixtures and evidence through the [verification index](docs/architecture/README.md#verification).
- Distinguish offline or static checks, server integration and actual Luanti client verification. Report the engine version and scope where relevant. Report unexecuted coverage and unresolved limitations without treating prior evidence as a fresh run.

## Agent Orchestration and Usage Efficiency

### Primary Agent

The primary agent owns task classification, planning, delegation, implementation, integration and final verification.

Prefer single-agent execution for small, localized or sequential tasks. Use specialized subagents only when their expected benefit justifies the additional context and coordination cost.

### Specialized Agents

- `explorer`: Read-only repository exploration, dependency mapping, existing API discovery and external technical reference research.
- `implementer`: Independent, well-scoped feature implementation and bug fixes.
- `tester`: Automated test execution, test development when assigned, regression verification and failure analysis.
- `reviewer`: Independent review of implementation correctness, invariants and regression risks.
- `documentation`: Technical documentation, verification reports and English/Russian localization.
- `architect`: Complex architectural decisions, shared API design, difficult debugging and critical engineering problems.
- `modeler`: Multiblock geometry, textures, visual assets and Modeling Toolkit integration using the repository-local modeling skill.

### Automatic Routing

Delegate substantial repository exploration to `explorer` when relevant implementation details are not already established.

Delegate implementation to `implementer` only when the work can be separated into an independent, explicitly owned file scope.

Delegate substantial test execution, regression analysis or test development to `tester`. Execute trivial validation commands directly.

Use `reviewer` for independent review of changes affecting shared APIs, persistence, resource ownership, protection, scheduling or multiblock lifecycle.

Delegate substantial documentation and localization updates to `documentation` after implementation decisions and verification results are established.

Use `architect` only when existing architecture is insufficient, critical invariants are affected, or a complex problem cannot be resolved reliably by the primary agent.

Delegate formed multiblock visual work to `modeler` when a separate visual workflow is beneficial. Require the existing Modeling Skill and Toolkit.

### Escalation Policy

Use the lowest-cost available model capable of completing each task reliably.

Do not escalate merely because a task is large. Escalate when technical uncertainty, complexity or risk warrants stronger reasoning.

If an agent cannot complete its assigned task, collect its partial findings before deciding whether to escalate, revise the assignment or continue directly.

Never silently substitute any configured model.

If a configured model or reasoning effort is unavailable,
report the limitation and request approval before using
a different model or reasoning effort.

### Coordination and Resource Limits

- Limit concurrently open subagent threads to two.
- Subagents must not spawn additional agents.
- Assign explicit file ownership and non-overlapping write scopes.
- Never allow concurrent agents to modify the same file.
- Pass compact task descriptions, relevant file references, verified findings and acceptance criteria.
- Avoid redundant repository exploration and repeated full-document reads.
- Prefer deterministic scripts for builds, validation, calculations and regression testing.
- Do not require repeated verification unless independent review is necessary.
- Reuse completed agent findings instead of restarting equivalent work.
- Close completed subagent threads when their results are no longer needed.
- Do not spawn agents solely because they are available.

### Integration and Verification

The primary agent must inspect delegated changes, resolve conflicting findings and retain responsibility for the final integrated result.

Review findings must be resolved or explicitly documented before task completion.

Never claim that unexecuted tests passed. Distinguish offline, server and client verification.

Report delegated roles, significant decisions, actual verification results, unresolved risks and blockers.

Keep orchestration reports concise. Report model and usage telemetry when available without inventing unavailable measurements.
