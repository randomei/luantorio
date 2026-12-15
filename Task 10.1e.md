# Luantorio — Tier 2 Heavy Industry
## Task 10.1e: Tunnel Mining Modes

### 1. Objective

Extend the existing handheld mining drills with three dedicated tunnel excavation modes:

- Horizontal Tunnel.
- Ascending Tunnel.
- Descending Tunnel.

Prepare practical underground transportation corridors for the future Luantorio Industrial Railways system.

Implement tunnel mining independently of railway development.

Do not implement rails, locomotives, wagons, passenger transportation or automatic railway construction in this task.

### 2. Repository inspection

Read the current:

- `AGENTS.md`
- [Handheld tools architecture](docs/architecture/tools.md#tunnel-mining)
- `api_drills.lua`
- `api_tool_fuel.lua`
- `drills.lua`
- `drills_ui.lua`
- `drills_view.lua`
- `api_chargeable.lua`
- Existing drill verification suites.
- Task 10 biofuel tool verification.

Inspect the actual installed Luanti API and existing native digging integration.

The implemented repository is authoritative.

Reuse existing state validation, digging transactions, fuel reservation, automatic refueling, maintenance UI and HUD infrastructure.

Do not introduce a second digging engine.

### 3. Mode catalog

Add three stable mode identifiers, following existing naming conventions:

```lua
tunnel_horizontal
tunnel_up
tunnel_down
```

| Mode | Drill T1 | Drill T2 | Drill T3 |
|---|---|---|---|
| Existing 1×1 | Yes | Yes | Yes |
| Existing 1×3 | Yes | Yes | Yes |
| Existing 2×3 | No | Yes | Yes |
| Existing 3×2 | No | Yes | Yes |
| Existing 3×3 | No | No | Yes |
| Horizontal Tunnel | No | 2×3 | 3×3 |
| Ascending Tunnel | No | 2×3 | 3×3 |
| Descending Tunnel | No | 2×3 | 3×3 |

Dimensions are width × height.

Do not change existing mode identifiers or geometry.

Existing legacy T3 drills may use the new modes, but their survival crafting remains deferred until Tier 3.

### 4. Coordinate system

Tunnel modes operate on vertical wall cross-sections.

Use:

- `P`: primary pointed node position.
- `U`: horizontal direction to the player's right, derived from the validated wall normal.
- `V`: world up, `(0, 1, 0)`.
- `F`: horizontal forward direction into the wall.

Reuse the existing wall-plane orientation convention.

Do not derive the tunnel slope from camera pitch.

For T2, horizontal offsets are:

```lua
{0, 1}
```

For T3:

```lua
{-1, 0, 1}
```

This preserves the existing even-width drill anchoring convention.

### 5. Exact patterns

Vertical offsets:

```lua
local tunnel_modes = {
    tunnel_horizontal = {-1, 0, 1},
    tunnel_up = {0, 1, 2},
    tunnel_down = {-2, -1, 0},
}
```

Candidate coordinates:

```lua
candidate = P + U * horizontal_offset
              + V * vertical_offset
```

Each candidate must occur exactly once.

The primary position must be the first candidate.

Use deterministic ordering for the remaining candidates.

The maximum candidate count remains:

- T2: 6.
- T3: 9.

Do not introduce multi-section excavation.

### 6. Reference geometry

For an example wall facing forward along positive Z:

```lua
P = {x = 0, y = 0, z = 0}
U = {x = 1, y = 0, z = 0}
```

T2 Horizontal Tunnel:

```text
y = +1: X X
y =  0: P X
y = -1: X X
```

T2 Ascending Tunnel:

```text
y = +2: X X
y = +1: X X
y =  0: P X
```

T2 Descending Tunnel:

```text
y =  0: P X
y = -1: X X
y = -2: X X
```

`P` is the primary target. `X` is an additional candidate.

The player advances into the new cross-section and aims at the next wall relative to the new tunnel elevation.

The intended displacement between consecutive cross-sections is:

```lua
horizontal_step = F
ascending_step = F + V
descending_step = F - V
```

Do not automatically move the player or retain a mandatory world-space tunnel anchor.

The selected mode determines a local pattern around each authorized primary target.

### 7. Interaction requirements

The three tunnel modes require a valid horizontal wall normal.

Floor and ceiling interactions must not initiate tunnel excavation.

Missing, stale or ambiguous pointed-face data must reject tunnel excavation with clear feedback.

Do not silently replace the selected tunnel mode with another pattern.

Preserve the existing fallback behavior of all non-tunnel modes.

Support all four cardinal directions.

Preserve the existing four-node drill reach and native dig timing validation.

### 8. Tunnel preflight

Implement a read-only preflight for the complete intended cross-section.

Classify candidates as:

- Already empty.
- Eligible geological material.
- Protected.
- Unsupported material.
- Unavailable map data.
- Outside authorized reach.
- Incompatible digging requirements.
- Insufficient resources.

Air candidates require no excavation.

Use the existing explicit geological whitelist for both primary and additional tunnel candidates.

Unlike ordinary single-block digging, tunnel mode must not accept crafted machines or construction materials as an alternative primary target.

Preserve existing digging capability and relative material-difficulty checks.

Do not include liquids, custom unsupported callbacks, or nodes carrying unsupported metadata in geological tunnel excavation.

Do not force-load mapblocks or generate terrain.

If any required solid candidate is ineligible, reject the complete tunnel operation before digging starts.

### 9. Resource accounting

Preserve current fuel and durability costs.

Drill T2:

```text
10 Ethanol units per successful excavation
400 Ethanol units per liter
4000 Ethanol units per full tank
```

Legacy Drill T3:

```text
20 FE per successful excavation
16000 FE maximum charge
```

Existing head durability costs:

```text
Ordinary stone and soil: 1
Ore-bearing stone: 2
Hard natural material: 3
```

Use actual candidate material definitions.

A full T2 six-node cross-section costs 60 fuel units, equivalent to 0.15 L Ethanol.

A full T3 nine-node cross-section costs 180 FE.

Before starting a tunnel operation, confirm that the complete eligible plan can be supplied with the current head and available fuel or charge.

Include eligible automatic refueling through the existing fuel API.

Respect canister return capacity and the complete 5 L refill rule.

The preflight itself must not consume fuel, heads or containers.

Do not automatically replace exhausted heads.

Do not charge for air or failed excavation.

### 10. Execution and transaction safety

Reuse the existing native player digging path.

Preserve ordinary drops, callbacks, falling-node behavior and liquid updates.

Revalidate the exact player, wielded tool, primary target and captured face before completion.

Revalidate every additional target immediately before excavation.

Reserve each successful node's fuel and head cost using the existing transaction helpers.

Preserve the existing player-scoped recursion guard.

If a node or inventory callback changes the world or tool state during excavation, stop safely.

Previously completed excavations and their resource costs remain committed.

Do not attempt to restore already mined terrain merely because a later candidate becomes invalid.

Do not promise atomic completion across independently persisted map and player data.

Preserve all existing ordinary drilling behavior.

### 11. Tunnel clearance

The nominal tunnel cross-sections are two or three blocks wide and three blocks high.

Do not remove the supporting floor immediately below the selected cross-section.

Do not automatically construct floors, ramps, stairs or rails.

Test repeated ascending and descending excavation with a real player.

Verify:

- Consistent 1:1 horizontal-to-vertical progression.
- Continuous connected excavation.
- Player head clearance.
- Practical walking and jumping between steps.
- Preserved supporting terrain where it existed.
- No unintended ceiling or floor cuts.

Natural caves and missing support nodes remain ordinary world conditions.

The future railway vehicle envelope is not yet defined.

Do not claim guaranteed compatibility with every future wagon geometry.

Document any extra clearance required at slope transitions.

### 12. Maintenance UI

Extend the existing graphical drill mode selector.

Keep ordinary excavation modes and tunnel modes visually separate.

Suggested English labels:

- Horizontal Tunnel.
- Ascending Tunnel.
- Descending Tunnel.

Russian labels:

- Горизонтальный тоннель.
- Восходящий тоннель.
- Нисходящий тоннель.

Each new mode must have a clear graphical representation.

Display its actual dimensions for the selected drill tier.

Unavailable modes must remain disabled or hidden according to existing UI conventions.

Preserve head replacement, manual refueling, automatic refueling and legacy charging information.

Reuse existing formspec session validation.

### 13. HUD and excavation preview

Extend the existing drill HUD with:

- Selected tunnel direction.
- Cross-section dimensions.
- Eligible candidate count.
- Required fuel or FE.
- Required head durability.
- Relevant blockage feedback.

Prefer a bounded, player-specific spatial target preview if supported safely by the installed Luanti API.

Suggested preview states:

- Green: eligible.
- Red: protected or unsupported.
- Amber: insufficient resources.
- Neutral: already empty.

If a precise world-space preview is unsuitable, provide a compact graphical cross-section in the existing HUD.

Use the existing 0.25-second held-tool update lifecycle where practical.

Do not introduce:

- A new continuous globalstep.
- Permanent preview entities.
- World nodes used as temporary selection markers.
- Forced mapblock loading.
- Unbounded raycasts.

Preview calculations are advisory. Actual excavation always uses authoritative revalidation.

Remove preview elements when the drill is no longer wielded, the target becomes invalid, the mode changes or the player disconnects.

### 14. Persistence and compatibility

Store new modes through the existing ItemStack state schema.

Preserve:

- Stable tool identity.
- Selected head.
- Remaining head durability.
- Ethanol fuel.
- Automatic refueling preference.
- Legacy electrical charge.

Do not reset existing tool resources when loading a saved stack.

Accept previously supported mode values without migration.

Extend the validated mode enumeration without renumbering historical modes.

Do not change tool recipes, speeds, fuel capacity, head recipes or durability values.

Do not restore T3 survival crafting.

### 15. Verification

Create a dedicated verification suite, preferably under:

```text
tests/tier2p10/tunnel_mining/
```

Test:

- All three new modes on T2 and legacy T3.
- Rejection of new modes on T1.
- Exact candidate coordinates.
- Four cardinal wall orientations.
- Primary-first ordering.
- Candidate uniqueness.
- Existing even-width anchoring.
- Floor and ceiling rejection.
- Missing or stale face data.
- Repeated horizontal excavation.
- Repeated ascending excavation.
- Repeated descending excavation.
- True 45-degree step geometry.
- Empty cells.
- Mixed geological materials.
- Protected candidates.
- Unsupported nodes.
- Unavailable mapblocks.
- Insufficient fuel.
- Insufficient durability.
- Automatic refueling.
- Empty-canister return.
- Exact per-node resource debit.
- Failed native digging.
- Tool replacement during a callback.
- Falling nodes and liquid exposure.
- Mode persistence after restart.
- Existing mode regressions.
- HUD cleanup.
- English and Russian interfaces.

Test real tunnels with representative lengths of 10, 50 and 100 cross-sections.

Measure callback execution cost and preview overhead.

Capture actual Luanti client screenshots of horizontal, ascending and descending tunnels.

Do not fabricate test results.

### 16. Documentation

Update:

```text
AGENTS.md
docs/architecture/tools.md
```

Document the actual mode identifiers, coordinate patterns, resource accounting, preview implementation and known clearance limitations.

Record verification commands and results.

### 17. Final requirements

The new modes must make manual tunnel excavation practical without changing established drill capabilities or resource economy.

Keep the implementation bounded to one cross-section per authorized operation.

Preserve the existing biofuel architecture and native digging safety.

Report all unresolved limitations before proceeding to railway development.

The next independent design task will be:

**Industrial Railways: Track Geometry, Rolling Stock, Coupling and Cargo Transportation.**
