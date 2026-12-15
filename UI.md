# Luantorio: Migrate the Electric Constructor to the Unified Machine UI

## 1. Objective

Replace the existing Electric Constructor interface with the visual recipe selection interface already implemented for the Forge.

Both machines must share the same visual language, layout, recipe selection mechanics, and reusable UI components.

The primary difference between their interfaces must be the energy source:

- Forge: solid fuel and remaining burn time.
- Electric Constructor: electrical energy and FE buffer.

This is primarily a UI migration and refactoring task. Do not redesign the Constructor's production mechanics.

## 2. Repository inspection

Before implementation:

- Read `AGENTS.md` and the [shared machine interface contract](docs/architecture/machines.md#shared-forge-and-constructor-interface).
- Inspect the current Forge implementation in `forge.lua`.
- Inspect `api_machine_ui.lua` or the equivalent shared UI implementation.
- Inspect `constructor.lua`, `api_machines.lua`, `api_recipes.lua`, and `api_energy.lua`.
- Review the existing formspec assets and localization catalogs.
- Use the official Luanti Lua API corresponding to the installed engine version.

Treat the implemented Forge interface as the authoritative visual reference.

Reuse its actual layout, dimensions, spacing, textures, colors, and interaction patterns rather than independently recreating them from the original specification.

## 3. Target interface

Replace the Constructor's existing recipe selector with a persistent left-hand recipe sidebar.

The interface must contain three main sections:

- Left: scrollable recipe catalog.
- Right: graphical recipe preview, machine inventory, processing progress, electrical energy indicator, and status.
- Bottom: player inventory.

### Layout reference

```text
+-----------------------------------------------------+
| Electric Constructor                                |
+------------------+----------------------------------+
| Recipes          | Selected recipe: Iron Gear       |
|                  |                                  |
| [ G ] [ G ] [ P ]| Recipe                           |
| [ P ] [ W ] [ R ]|                                  |
| [   ] [   ] [   ]| [Ingot x2] --> [Gear x2]         |
| [   ] [   ] [   ]|             160 FE               |
|                 ^|                                  |
|                 ||----------------------------------|
|                 || Input     Progress       Output  |
|                 ||                                  |
|                 || [   ]    [-------->]     [   ]   |
|                 ||              0%                  |
|                 ||                                  |
|                 || Energy                           |
|                 v| [======================------]  |
|                  |         1500 / 2000 FE           |
|                  | Status: Waiting for ingredients  |
+------------------+----------------------------------+
| Player inventory                                    |
| [ ] [ ] [ ] [ ] [ ] [ ] [ ] [ ]                    |
| [ ] [ ] [ ] [ ] [ ] [ ] [ ] [ ]                    |
| [ ] [ ] [ ] [ ] [ ] [ ] [ ] [ ]                    |
| [ ] [ ] [ ] [ ] [ ] [ ] [ ] [ ]                    |
+-----------------------------------------------------+
```

The schematic is illustrative. Match the actual Forge interface wherever possible.

## 4. Recipe sidebar

Reuse the Forge's recipe catalog implementation.

Requirements:

- Exactly three recipe icon columns.
- Vertical scrolling.
- Fixed visible viewport matching the Forge.
- Actual registered output item icons.
- Identical icon dimensions and spacing.
- Identical selected-recipe highlight.
- Translated tooltips.
- Deterministic recipe ordering.
- Automatic scrollbar range calculation.
- Hidden or disabled scrollbar when scrolling is unnecessary.
- Persistent scroll position during regular UI updates.
- Selected recipe visible when reopening the interface.

Use the Constructor recipe registry as the recipe source.

Include all registered Constructor recipes, including recipes registered by external addons such as Luantorio Warfare.

Do not hardcode the recipe list.

Do not introduce categories, search, filters, or pagination.

Remove the previous dropdown or other obsolete recipe selection controls.

## 5. Graphical recipe preview

Display the selected Constructor recipe in the same position and visual style as the Forge.

The preview must show:

- Translated recipe name.
- Actual ingredient item icon.
- Required ingredient quantity.
- Processing direction arrow.
- Actual output item icon.
- Output quantity.
- Total electrical energy required per batch, in FE.

Example:

```text
Iron Gear

[Steel Ingot ×2] --> [Iron Gear ×2]
                    160 FE
```

Optionally display the nominal processing duration at full operating power if this fits the existing shared layout without clutter.

Calculate the nominal duration using the actual recipe energy requirement and the Constructor's configured processing power.

Do not hardcode processing durations or energy values.

If nominal duration is displayed, make it clear that actual processing time can increase when insufficient electrical power is available.

The recipe preview must remain informational only. Its icons must not act as inventory slots.

## 6. Recipe selection behavior

Match the Forge's recipe selection behavior wherever compatible with the Constructor's existing processing mechanics.

Requirements:

- Select a recipe with one click.
- Immediately update the selection highlight.
- Immediately update the graphical preview.
- Preserve the existing persistent `recipe_id` metadata.
- Allow selecting recipes without possessing the necessary ingredients.
- Do not automatically transfer ingredients from the player inventory.
- Do not discard existing inventory contents.
- Do not reset valid processing progress when clicking the already selected recipe.
- Prevent unsafe recipe changes during unfinished processing or while incompatible ingredients remain in the source inventory.
- Provide a translated explanation when recipe selection is blocked.

Preserve compatibility with existing saved Constructor nodes and their selected recipes.

Use the existing recipe-selection safety logic where possible. Do not silently change processing semantics as part of this UI migration.

## 7. Electrical energy panel

Replace the Forge's fuel slot and burn-time indicator with an electrical energy panel.

Display:

- Electrical energy icon.
- Horizontal energy buffer bar.
- Current stored energy in FE.
- Maximum buffer capacity in FE.

Example:

```text
Energy
[======================------]
         1500 / 2000 FE
```

The energy bar must use the actual machine energy metadata and configured buffer capacity.

Do not hardcode the maximum capacity.

Use the existing energy API and machine configuration as the source of truth.

The energy buffer indicator and processing progress indicator must remain separate.

The Constructor must not display:

- Fuel inventory slots.
- Flame or fuel-burning indicators.
- Remaining burn duration.
- Fuel-related status messages.

Use an electrical energy color consistent with the existing Luantorio visual style.

## 8. Processing progress and machine status

Reuse the Forge's processing progress indicator and inventory layout.

Display progress based on the Constructor's actual accumulated processing energy relative to the selected recipe's energy requirement.

Support the existing machine states, including:

- No recipe selected.
- Waiting for ingredients.
- Insufficient energy.
- Processing.
- Output full.

Preserve existing behavior under partial power supply.

Progress must reflect actual production state and must not be estimated solely from elapsed wall-clock time.

Do not add a Start button.

The Constructor must continue processing automatically when the required conditions are satisfied.

## 9. Shared UI architecture

Extend the existing reusable machine UI implementation rather than copying the Forge formspec into `constructor.lua`.

The shared UI should provide common functionality for:

- Recipe catalog generation.
- Scrollable three-column icon grid.
- Recipe selection highlighting.
- Recipe tooltips.
- Graphical recipe preview.
- Input and output inventories.
- Processing progress.
- Machine status.
- Player inventory.
- Machine-specific energy panels.

The machine-specific configuration should provide:

- Machine title.
- Recipe registry.
- Selected recipe ID.
- Inventory references.
- Current processing state.
- Progress values.
- Recipe cost presentation.
- Energy source type.
- Energy-source-specific UI data.

Conceptual architecture:

```text
api_machine_ui.lua
    |
    +-- Shared recipe catalog
    +-- Shared graphical recipe preview
    +-- Shared machine inventories
    +-- Shared progress indicator
    +-- Shared status display
    +-- Shared player inventory
    |
    +-- Fuel panel
    |       |
    |       +-- Forge
    |
    +-- Electrical energy panel
            |
            +-- Electric Constructor
```

Keep the actual API consistent with the already implemented Forge UI architecture.

Avoid unnecessary abstractions or a large UI framework.

Do not duplicate formspec generation, scrolling calculations, or recipe icon rendering.

Do not migrate the Electric Crusher, Electric Smelter, or Solid-Fuel Generator to the new interface in this task.

## 10. Interface refresh and multiplayer behavior

Ensure that normal production updates do not interfere with player interaction.

Requirements:

- Preserve recipe sidebar scroll position.
- Preserve current inventory interactions.
- Do not close and reopen the formspec during normal processing.
- Avoid unnecessary full formspec refreshes.
- Update processing progress and electrical energy indicators correctly.
- Support multiple players viewing the same Constructor.
- Maintain independent scrollbar positions for each viewer.
- Synchronize selected recipe and machine state between viewers.
- Validate all formspec submissions server-side.
- Respect existing node protection rules.

Reuse the Forge's existing UI session and refresh mechanisms where applicable.

## 11. Preserve existing Constructor functionality

Do not change:

- Registered node IDs.
- Existing component item IDs.
- Constructor crafting recipe.
- Registered production recipes.
- Ingredient and output quantities.
- Recipe energy costs.
- Configured processing power.
- Energy buffer capacity.
- Maximum energy intake.
- Electrical grid integration.
- Conveyor input and output ports.
- Universal storage API integration.
- Automated item insertion and extraction.
- Active and inactive node variants.
- Working sounds.
- Rotation behavior.
- Processing persistence.
- Unloaded mapblock catch-up behavior.

The Constructor must continue to support both Tier 0 and Tier 1 components registered in its recipe registry.

Preserve compatibility with Luantorio Warfare and other addons using `luantorio.recipes.register_constructing()`.

Existing Constructors in saved worlds must receive the new interface without requiring dismantling, replacement, or manual metadata migration.

## 12. Localization

Follow the existing translation conventions.

Reuse existing English and Russian strings whenever possible.

Add missing translations for electrical energy indicators and recipe preview labels.

Suggested terminology:

| English | Russian |
|---|---|
| Energy | Энергия |
| Energy consumption | Расход энергии |
| Energy buffer | Буфер энергии |
| Insufficient energy | Недостаточно энергии |
| Recipes | Рецепты |
| Selected recipe | Выбранный рецепт |
| Input | Сырьё |
| Output | Выход |
| Progress | Прогресс |

Preserve the existing localized Constructor name.

Do not introduce untranslated interface strings.

## 13. Expected file changes

| File | Responsibility |
|---|---|
| `api_machine_ui.lua` | Extend shared UI with electrical energy presentation |
| `constructor.lua` | Integrate the Constructor with the shared UI |
| `api_machines.lua` | Minimal UI integration changes if required |
| `forge.lua` | Shared UI compatibility adjustments only if required |
| `textures/` | Electrical UI assets if required |
| `locale/` | Missing English and Russian translations |
| `docs/architecture/machines.md` | Document the unified machine UI |

Adjust the exact file list according to the current repository architecture.

Avoid unrelated changes.

## 14. Testing and acceptance criteria

Run Lua syntax validation for all modified Lua files.

Test the implementation in a disposable Minetest Game world.

### Interface tests

- Constructor and Forge share the same layout and visual style.
- Exactly three recipe columns.
- Vertical scrolling works with a large recipe catalog.
- All registered Constructor recipes appear automatically.
- Addon recipes appear in the catalog.
- Recipe icons and tooltips are correct.
- Selection highlighting works.
- Graphical previews show correct ingredients, quantities, outputs, and FE costs.
- Selected recipes persist after closing and reopening the interface.
- Scroll position is preserved during processing.
- Energy buffer and processing progress indicators update correctly.
- English and Russian interfaces render correctly.
- Simultaneous viewers maintain independent scroll positions.

### Constructor regression tests

- Manual ingredient insertion.
- Automated conveyor insertion.
- Automated conveyor extraction.
- Universal storage API integration.
- Correct ingredient consumption.
- Correct output quantities.
- Correct electrical energy consumption.
- Processing under partial power.
- Processing resumption after power restoration.
- Output inventory blockage.
- Safe recipe switching.
- Persistence after server restart.
- Mapblock unloading and catch-up processing.
- Existing saved Constructor compatibility.
- Luantorio Warfare recipe compatibility.

### Forge regression tests

- Existing Forge interface remains functional.
- Recipe selection and scrolling remain functional.
- Fuel indicators remain correct.
- Forge processing mechanics remain unchanged.

Use temporary test recipes to verify scrolling if necessary. Do not ship dummy recipes.

## 15. Final report

After implementation, provide:

1. Summary of the UI migration.
2. List of modified files.
3. Description of shared UI functionality.
4. Screenshots of the Forge and Constructor interfaces for visual comparison, if available.
5. Tests performed and actual results.
6. Known limitations or deviations from the specification.

Update the technical architecture documentation to reflect the shared machine interface.

Do not report unexecuted tests as passed.

Keep all unrelated functionality unchanged.
