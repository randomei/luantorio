# Luantorio workspace notes

- Luantorio is a Luanti Lua mod for networked bulk caches, 32-slot strongboxes, and virtual conveyor lines. Its internal mod ID is `luantorio`. See [Luantorio Technical Architecture](Luantorio%20Technical%20Architecture.md) for behavior and API contracts.
- Cache and conveyor storage represent items by name and count. Cache deposits and automated strongbox pulls leave stacks with wear or custom metadata in place.
- A cache holds 5,000 items. When more than 100 caches are physically connected, each cache uses local storage until the component is split into smaller groups. This keeps different access points from updating overlapping subsets.
- Conveyor topology rebuilds load existing mapblocks on demand so unloaded sections of a line remain connected. Queue changes are checkpointed every five seconds and at shutdown. Topology changes checkpoint immediately. Luanti persists map data and mod storage separately, so transfers can still become inconsistent after a crash.
- The Tier 0 Forge uses solid fuel to make the nine basic components. Its inventories are manual-only. The Electric Constructor keeps its separate recipe registry, including Warfare's Constructor-only ammo components. Forge processing, restart recovery, and the English and Russian interfaces were checked on Luanti 5.18.1.
- `default:steel_ingot` represents vanilla Iron. Keep registered vanilla steel IDs intact and override only their displayed names. `luantorio:steel_ingot` is separate industrial Steel.
- Brass is the primary fluid-logistics material. Tier 2 and higher industrial components are excluded from the Forge. Rotor and Stator are reserved for the Assembler. The first Coal Power Plant and Assembler must be craftable without Assembler-exclusive components.
- Multiblock machines use `luantorio.multiblock` and declarative layers with exactly one authoritative controller. Controller nodes own all resources and progress. Casings and ports own bindings. Checked positions, including required air, are reserved exclusively. A structure may have one energy input and one energy output. Each port has its own role, tier and external face. Both may address the same controller buffer.
- Validate current controller identity, port identity, binding generation, and external face for every transfer. Unavailable map data suspends a structure. Structural damage requires manual reactivation. Machine-specific catch-up handlers may use actual stored inputs, fuel or energy and free output space. Historical network deliveries and power are excluded from catch-up.
- The original cache and conveyor checks on Luanti 5.17.0 covered stack preservation, the 100-cache boundary, automated transfer, and rebuild across an initially unloaded mapblock after restart. The current multiblock and Tier 2 integration checks use Luanti 5.18.1. See the architecture's verification section for coverage.
- Always use mod API for current installed Luanti version from Luanti git (https://github.com/luanti-org/luanti) at doc/lua_api.md
- Fluid volumes use integer liters with one fluid type and one authoritative owner per pipe network or independent tank. Brass Pipes contribute 2 L each to a shared virtual network of up to 1024 pipes. Each segment has independent 4 L/s input and output limits. Standalone tanks hold 200 L and a vanilla water bucket represents 10 L.
- Fluid transport uses the shared 0.5-second scheduler and aggregate source, destination, device, and energy budgets. Received fluid and released capacity become available in the next cycle. Rebuilds conserve volume except deterministic proportional pipe-removal loss. Keep membership and fluid reservations for unavailable pipes.
- Multiblock fluid ports address controller tanks through live bindings. Machine catch-up may consume and produce locally persisted fluid within actual capacity. Historical fluid transport, replenishment, and waste removal are excluded from catch-up.
- The Coke Oven uses the Universal Multiblock API with a fixed 3×3×3 footprint and one reserved air cell. Its controller owns the input, output, Creosote tank, progress and settings. Damaged ovens need manual repair and reactivation.
- One Coal Lump produces one Coal Coke and 1 L of Creosote in 12 seconds at 0 FE with Coal as the sole ingredient. Commit both outputs and the Coal debit together. Coal Coke burns for 30 seconds. Installed Minetest Game Coal Lump was measured at 40 seconds.
- Keep the Coke Oven and passive Creosote drainage constructible before industrial Steel. The controller's Creosote tank holds 50 L and drains through its output port at up to 4 L/s. Catch-up uses local stored resources and capacity. Historical conveyor deliveries and fluid drainage are excluded.
- The Advanced Alloy Furnace uses the Universal Multiblock API with a fixed 3×2×2 structure. Its controller owns the separate one-slot inputs, output, FE and work. LV intake is 160 FE/s, working consumption is 80 FE/s and capacity is 4000 FE. Keep initial construction available before industrial alloys.
- Alloy recipes are selected manually and define fixed roles for inputs A and B. Corresponding metal ingots and dusts are equivalent only for recipe matching and remain distinct ItemStacks. Commit both ingredient debits with the complete output. Work tracks actual spent FE, so partial power advances work and cancellation or incompatible ingredients leave spent FE consumed.
- Steel uses 4 Iron and 1 Coal Coke for 4 Steel at 960 FE. Brass uses 1 Copper and 1 Zinc for 2 Brass at 320 FE. Electrum uses 1 Gold and 1 Silver for 2 Electrum at 480 FE. Solder uses 1 Tin and 1 Lead for 2 Solder at 320 FE. Bronze uses 8 Copper and 1 Tin for 9 vanilla Bronze Ingots at 1440 FE. Keep the existing Brass Blend route and the vanilla Bronze crafting recipe.
- Alloy Furnace catch-up uses local ingredients, previously invested work, stored FE and output capacity. Historical conveyor deliveries, grid power and output extraction are excluded.
- The Advanced Alloy Furnace uses 12 position-specific formed meshes generated from `tools/machine_models/alloy_furnace`. Its idle and working controllers share geometry and use different chamber and status textures. Keep the 3×2×2 pattern, rotated port faces and controller-only effects.
- The Coke Oven uses three position-specific cube port variants with the original connector artwork over Refractory Casing. Keep the ordinary universal ports and use the shared formed variants lifecycle to restore the original blocks and facedirs.
- Before switching to Tier 2 Task 09.4, disable existing Alloy Furnaces and Coke Ovens, recover items and stored Creosote as needed, and unform them with the Factory Wrench. After updating, form them again. This development transition is manual. Normal save and restart recovery applies to newly formed machines.
- LV is Tier 1 and MV is Tier 2. They share the Universal Energy API, and incompatible tiers remain isolated. Electrical participants use physical positions. Cables and port proxies own zero FE. Each machine or controller has one authoritative FE balance.
- Power is allocated as integer FE every 0.5 seconds using the energy and free buffer space at the start of the cycle. Reserve both sides before committing. Received FE and space released by discharge become eligible in the next cycle. Preserve LV allocation, roles, saved resources and callbacks.
- The MV–LV transformer is a fixed 3×1×1 `MCL` structure with an 8000 FE buffer and independent 320 FE/s input and output limits. It transfers stored energy only from MV to LV at 100% efficiency with zero idle FE use. Parallel transformers keep separate buffers. Historical network transfers are excluded from catch-up.
- Multiblocks may declare position-specific formed visual variants. Static segmented node meshes keep every part inside its physical cell and preserve the original item and param2. A visual swap preserves metadata and never changes ownership. Every formed member must match the pattern, placement UID, binding generation, role, orientation and port identity. Existing structures opt in explicitly.
- Damage disables transfers and production before restoring construction visuals. Check newly occupied collision volume against nearby players and physical entities. Defer blocked or unavailable restoration and recover it from guarded member metadata. Never use a pending position alone to replace a node or overwrite a newer binding. Permanent decorative entities are excluded.
- The Coal Power Plant forms in a fixed 3×3×3 footprint with 24 physical members and three reserved air cells. It uses existing Constructor components and owns a one-slot Coal inventory, a 100 L Water tank with 4 L/s intake, and a 16000 FE buffer with 320 FE/s MV output. Ordinary Coal Lump is the sole fuel, and one Coal supplies ten successful one-second steps of 1 L Water and 320 FE each. Blockage preserves loaded fuel. Generation starts without FE, and disabling it leaves stored FE available through a valid port.
- The plant catches up using elapsed world game time and local Coal, Water, loaded fuel and free FE space. Historical item, fluid and energy transfers and operating effects are excluded. Steam lines, combustion glow, smoke and turbine sound are decorative.
- New formed multiblock models use the development-only toolkit in `tools/multiblock_modeler`, with a versioned Machine Manifest and trusted machine-specific Python source. Keep controller-relative axes and all four runtime orientations. Check the manifest against actual Lua registration.
- Keep meshes inside occupied cells and preserve UVs, normals, materials and intended continuity at seams. Review collisions and selection separately. Stage and validate deterministic outputs before installation and preserve existing assets, formed IDs, exact construction identities and runtime bindings during tooling migrations.
- The Coal Power Plant is the reference model. Report offline preview results separately from Luanti client checks. Luanti loads generated assets without the modeling toolkit or its dependencies.
- Use the repository-local `luantorio-multiblock-modeler` skill for formed multiblock visual work. Reuse the toolkit's geometry, exports and validation, keep art decisions within the approved gameplay structure, and resolve technical failures before integration. Inspect real exported previews and report offline, server and client verification separately. Geometry budgets are advisory.
- The MV Assembler uses the fixed 3×3×2 `SSS/SSS, ICO/JRE, RR./RR.` pattern with 16 physical members and two required air cells. Inputs A and B face left, output faces right, and the MV input faces rear. The controller owns three separate one-slot inventories, selected recipe, work and its 8000 FE buffer. MV intake is 320 FE/s and working consumption is at most 160 FE per live callback.
- Assembly recipes are manually selected with exactly two fixed ingredient roles and explicitly declared alternatives. Preserve all nine Assembler-exclusive recipes, including their quantities, yields and FE costs. Craft the first Assembler without any of its own products.
- Assembly work tracks actual FE, carries remaining tick budget into eligible batches and commits both ingredient debits with the complete output. Input incompatibility and cancellation discard work without refund. Catch-up uses only local resources and eligible game time.
- Use Formed Mesh Variants, the Toolkit and the repository Modeling Skill for Assembler visuals. Keep occupied cells, reserved air and port faces intact. Keep the manipulator static and avoid permanent decorative entities. Document offline preview, server integration and client verification separately.
- Passive item transport uses T1 at 4 blocks/s and T2 at 8 blocks/s through the shared 0.05-second scheduler. Each physical transport node contributes one item of virtual capacity. Both T2 recipes upgrade the existing T1 blocks with approved Assembler components.
- Virtual belt paths and contiguous lift columns are homogeneous. Reject direct cross-tier transfers and side-loading at both topology and storage boundaries. Incompatible belts may sit adjacent. Mixed lift columns retain their existing queues while offline. Caches, strongboxes, machines, Splitters and Mergers accept both tiers through their own rules. A Merger still outputs at most 4 items/s.
- T2 uses 125000 μs logical deadlines with bounded phase preservation, a shared admission budget and independent delivery budget. Discard elapsed opportunities during blockage or inactivity. Preserve authoritative queues and ownership during rebuilds, reversal and recovery, use T1 only for recognized legacy records without tier fields, and keep cosmetic entities non-authoritative.
- Handheld Drill T1 always permits eligible primary digging with a usable head. Each extra node uses one coal unit and a plain Coal Lump yields 40 units. T2 requires 10 Ethanol units and legacy T3 requires 20 FE for every successful block. Validate power and durability before the original dig callback, preserve the tool body on head exhaustion, and keep the selected mode across wall, floor, ceiling, and resource limitations.
- Drill state belongs to the individual ItemStack. Preserve identity, mode and exact head durability when upgrading to T2. A new or migrated T2 starts with zero Ethanol. Legacy T3 keeps exact eligible FE through charging. The maintenance formspec uses four graphical head item choices. Replacement alone consumes an ordinary head and replaces the installed head. Automated logistics must leave metadata-bearing drills intact. Keep existing industrial recipes and transportation behavior.
- T2 and legacy T3 support `tunnel_horizontal`, `tunnel_up` and `tunnel_down` on cardinal wall faces. Keep one primary-first cross-section per native dig. Horizontal offsets are `{0,1}` for T2 and `{-1,0,1}` for T3. Vertical offsets are `{-1,0,1}`, `{0,1,2}` and `{-2,-1,0}` respectively. Use the existing geological whitelist for the whole section and preflight durability, power and automatic canister return without debiting anything. Revalidate the captured face, planned cells and exact held tool through the native drill transaction. Leave the local supporting floor in place.
- The tunnel HUD uses a compact cross-section and the existing 0.25-second held-tool update. Keep aiming reads bounded to loaded data and display wall, material and resource blockers. Player movement and aiming select the next section in a slope. Current clearance and verification are documented in the technical architecture.
- Drill maintenance initializes a single metadata-free, unworn T2 or legacy T3 as an empty body with zero durability and resources. Charging can initialize a plain legacy T3. Stacks with invalid stored fields or wear must pass normal state validation.
- The LV Charging Station owns a separate 2000 FE buffer, accepts 400 FE/s and charges at most 400 FE per live one-second callback. Existing T3 tools accept up to 400 FE/s. Keep T3 tools and the station available to existing saves and defer their survival recipes to Tier 3. Only the station joins the grid. The tool slot is manual-only and accepts registered chargeable stacks, including tools with exhausted heads. Offline charging and historical power delivery are excluded.
- Metallic Crusher ore and lump recipes yield one corresponding crushed ore at their original FE cost. The Industrial Sieve yields two existing metal dusts and one Gravel for 120 FE. Dirt yields one Clay Lump and one Gravel for 120 FE. Ordinary ore cooking and the Brass Blend remain unchanged. Preserve existing dust during migration and discard only incompatible Crusher work by its saved recipe key.
- The Industrial Sieve forms from `SSS/SSS, ICD/SEW` with seven Industrial Casings and independently bound left input, two right outputs and rear LV input. Its controller owns the three one-slot inventories and a 2000 FE buffer. It accepts 80 FE/s and works at most 40 FE per live one-second callback. Check both complete outputs before spending FE and commit the input, both outputs and work balances together. Automatically match one registered recipe per exact input identity.
- Sieve catch-up uses eligible game time and locally persisted input, compatible work, FE and space in both outputs. Use vanilla Bronze for Constructor-exclusive Bronze Bushings and vanilla Iron for Constructor-exclusive Iron Mesh. Keep the first Sieve independent of Brass, industrial Steel, MV and the Assembler.
- Crusher and Sawing definitions may use a validated single-group selector. Exact registered items take precedence. Higher group priority wins, and an unresolved equal-priority match excludes that item with a diagnostic. Register during normal mod loading. Finalization resolves groups and ordinary craft results once, and production looks up the concrete item directly.
- Automatic Log sawing requires an ordinary one-Log craft yielding four matching, plain Planks with no replacements. The Sawmill yields six of that species, one Sawdust and one Bark. Planks yield six Sticks and one Sawdust. Check only the recipe's required outputs and commit them with the source debit and work state. Keep the 3×2×3 structure, independent output ports, 4000 FE buffer, 120 FE/s LV intake and 60 FE per live callback.
- Wood recycling yields must stay within the audited ordinary-craft material bounds. Allow wear only for explicitly supported wooden tools in manual Crusher input. Preserve the accepted tool's wear through processing and bind work to it. Reject customized input and retain existing wear and metadata restrictions in automated logistics.
- Chainsaws use `whole_tree` and `single` modes and zero mechanical wear. T1 uses 400 integer fuel units per ordinary Coal Lump, 10 per extra wood and 1 per foliage block. T2 uses 10 Ethanol units per wood cut and 1 per Whole Tree foliage block. Legacy T3 uses 20 FE per wood cut and 2 FE per Whole Tree foliage block through the existing charging API.
- Keep `luantorio.trees` read-only and bounded. Detect wood without traversing foliage, require plausible roots and species-compatible crowns, preserve shared or competing foliage, and exclude marked player placements. Never force map loading or claim reliable provenance for old unmarked constructions.
- Preflight the complete Whole Tree plan and resources before timing the first cut. Add 0.20 seconds per extra log and 0.025 seconds per foliage node, divided by the saw's speed multiplier. Revalidate the plan and resources before completing that cut, then harvest the rest synchronously. Keep one bounded operation per player and recheck tool, target, privilege, protection and callbacks for each cut. Use normal digging, roll back definite failed reservations where safe, and guarantee the matching foliage item without repeating the drop roll or discarding saplings.
- Molybdenite, Cobaltite and Wolframite scatter in newly generated Stone down to −31000. Ceilings are −256, −384 and −512, with scarcity 2744, 4096 and 5832 and ore targets 6, 5 and 4 in size-three clusters. Crusher and Sieve produce concentrates for the Refractory Furnace. Keep primitive smelting bypasses and automatic ore retrogen out.
- The Refractory Furnace uses the fixed 3×3×3 `RRR/RRR/RRR, ICO/JBB/BBE, BBB/BBB/BBB` pattern with 27 formed mesh mappings, two left item inputs, one right output and one rear MV input. Its controller owns the three one-slot inventories and 8000 FE buffer. It accepts up to 320 FE/s and invests up to 160 FE per live callback.
- Refractory recipes require Input A and may omit Input B. Treat unused Input B as recoverable storage. Its contents cannot affect the work signature, eligibility or consumption. Require complete outputs before spending FE. Reuse shared rollback and local catch-up with the 86400 eligible game-second cap. Use the Modeling Toolkit and formed-variant lifecycle for the furnace.
- Keep Tungsten Carbide Powder and Cemented Carbide separate. Cemented Carbide requires Cobalt Dust as binder. Electric Smelter converts Cobalt Dust into Cobalt Ingot. Molybdenum Steel consumes industrial Steel. Keep the six metallurgy components Constructor-exclusive and the other three Assembler-exclusive. Carbide Drill Heads last 3600 units on every tier. The maintenance UI presents Iron, Steel, Carbide and Diamond-Coated heads in that order. The three ores cost two durability units. Preserve existing machine rates and drill power accounting.
- The MV Gantry Quarry uses the fixed `SSSSS/SSSSS/SSSSS, RRCRO/R...R/RRERR, R...R/R...R/RRRRR` structure with 36 members and nine reserved air cells. Its controller owns the 16-slot output, 16000 FE, region, work and cursor. The rear MV port accepts 320 FE/s. Each live callback examines up to 32 targets and invests up to 160 FE. Quarry excavation has no catch-up.
- Quarry reservations use four placement-bound markers, a 3–9 by 3–9 footprint at the approved rotated front offset, and depth 1–32. Preserve reservations while unavailable. Validate the controller, owner, markers, target, stored drop roll and complete output capacity before mutation. Keep the ore provenance mark and use the explicit Mining API whitelist. For custom protection and dig hooks, require explicit autonomous authorization and compatible observers.
- Quarry discovery persists placement and binding identity only. Existing terrain loads through `luantorio.maploading`. Use transient matching references, one active excavation block, up to eight stationary blocks, one preload without activation, group rollback and bounded retries. Keep engine limits authoritative. Independently validate active status and usable node data. Never call map generation from Quarry discovery or work.
- The Filter Splitter routes exact registered names left or right and unmatched items forward. A blocked route rejects the item at its source. Its shared admission interval is 125 ms and it owns no queue. Quarry formed meshes use the Modeling Toolkit. The five observer-gated gantry parts are transient and cosmetic.
- Agriculture gives Mulched, Fertilized and Enriched soil 16, 32 and 64 nutrients and wet growth multipliers of 1.5×, 2× and 3×. The Constructor makes Organic Fertilizer from four Mulch at 120 FE. Two Organic Fertilizer and one Saltpeter Dust craft two Enriched Fertilizer. Direct application and fertile dirt crafting both cost 4 Mulch, 2 Organic Fertilizer or 4 Enriched Fertilizer.
- Fertile items carry no per-stack balance. Legitimate player placement initializes fertility. Ordinary digging returns only Dirt. Invalid or exhausted soil converts to its corresponding ordinary node with metadata and provenance intact. Keep marked ordinary tilling, hydration, soil reversion and default dirt-cover changes protected from Quarry excavation.
- Standard Wheat and Cotton germinate at normal speed. Charge exactly one nutrient per confirmed stage whose existing provider timer was shortened. Fertilizing cannot reset a pending timer or retroactively accelerate elapsed time. Preserve provider checks and retries. Use one guarded crop transition, local node metadata and normal timers. The verified Farming Redo release 2026-11-25 uses its own tilling and hydration adapter, including the Hoe Bomb. Only its audited single-cell crops accelerate, with one native stage per accelerated debit. Keep special crops and external Bonemeal growth on their ordinary provider paths.
- The LV Fermenter uses `SSS/SSS, ICO/WEP` with 12 occupied positions. Its controller owns the only 4000 FE buffer, one input slot, one residue slot and separate 50 L Water and Ethanol tanks. Preserve 80 FE/s input, 40 FE per live callback and independent 4 L/s fluid ports. Commit both fluid changes, ingredient and residue with work. Offline processing uses local resources and the existing 86400-second eligibility cap.
- The Fluid Filler uses its one 50 L buffer, 2000 FE, 80 FE/s LV input and 40 FE per live callback. Keep Fill mode rear intake, Drain mode front output, top LV, left item input and right item output. Convert complete registered containers at 10 FE/L. Keep exact manual exchanges, Water and river-water behavior and bidirectional Redo bottle conversion at 1 L.
- T2 tool fuel is stored as integer units, 400 per liter and 4000 per tank. A full normal canister transfers 2000 units and must be returned empty to the player. Revalidate the exact held tool, reserve eligible fuel before digging, and allow automatic refill to be disabled per stack. Legacy version 1 T2 stacks retain their identity and equipment state and initialize with zero Ethanol.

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
