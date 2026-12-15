# Luantorio Technical Architecture

Start at the [architecture index](docs/architecture/README.md) to find the subsystem contracts, implementation files, public APIs and verification reports relevant to your task. The numbered links below preserve older references.

| Original section | Canonical location |
| --- | --- |
| <a name="1-core-coding-standards--conventions"></a>1. Core Coding Standards & Conventions | [core.md](docs/architecture/core.md#1-core-coding-standards--conventions) |
| <a name="2-module-architecture--load-order"></a>2. Module Architecture & Load Order | [core.md](docs/architecture/core.md#2-module-architecture--load-order) |
| <a name="3-storage-system--universal-api-api_storagelua"></a>3. Storage System & Universal API (`api_storage.lua`) | [storage.md](docs/architecture/storage.md#3-storage-system--universal-api-api_storagelua) |
| <a name="4-tiered-virtual-conveyor-pipelines"></a>4. Tiered virtual conveyor pipelines | [transport.md](docs/architecture/transport.md#4-tiered-virtual-conveyor-pipelines) |
| <a name="5-logistics-junctions-and-lifts"></a>5. Logistics junctions and lifts | [transport.md](docs/architecture/transport.md#5-logistics-junctions-and-lifts) |
| <a name="6-starter-resources-and-construction"></a>6. Starter Resources and Construction | [materials.md](docs/architecture/materials.md#6-starter-resources-and-construction) |
| <a name="7-lv-and-mv-electricity"></a>7. LV and MV Electricity | [energy.md](docs/architecture/energy.md#7-lv-and-mv-electricity) |
| <a name="8-electric-machines-and-recipe-apis"></a>8. Electric Machines and Recipe APIs | [machines.md](docs/architecture/machines.md#8-electric-machines-and-recipe-apis) |
| <a name="9-luantorio-warfare"></a>9. Luantorio Warfare | [warfare.md](docs/architecture/warfare.md#9-luantorio-warfare) |
| <a name="10-forge"></a>10. Forge | [machines.md](docs/architecture/machines.md#10-forge) |
| <a name="11-tier-2-materials-and-components"></a>11. Tier 2 materials and components | [materials.md](docs/architecture/materials.md#11-tier-2-materials-and-components) |
| <a name="12-universal-multiblock-api-v1"></a>12. Universal multiblock API v1 | [multiblock.md](docs/architecture/multiblock.md#12-universal-multiblock-api-v1) |
| <a name="13-universal-fluid-infrastructure-v1"></a>13. Universal fluid infrastructure v1 | [fluids.md](docs/architecture/fluids.md#13-universal-fluid-infrastructure-v1) |
| <a name="14-multiblock-coke-oven"></a>14. Multiblock Coke Oven | [thermal-machines.md](docs/architecture/thermal-machines.md#14-multiblock-coke-oven) |
| <a name="15-advanced-alloy-furnace"></a>15. Advanced Alloy Furnace | [thermal-machines.md](docs/architecture/thermal-machines.md#15-advanced-alloy-furnace) |
| <a name="16-verification"></a>16. Verification | [verification.md](docs/architecture/verification.md#16-verification) |
| <a name="17-coal-power-plant"></a>17. Coal Power Plant | [mv-machines.md](docs/architecture/mv-machines.md#17-coal-power-plant) |
| <a name="18-multiblock-modeling-toolkit"></a>18. Multiblock Modeling Toolkit | [modeling.md](docs/architecture/modeling.md#18-multiblock-modeling-toolkit) |
| <a name="19-luantorio-multiblock-modeler-codex-skill"></a>19. Luantorio Multiblock Modeler Codex skill | [modeling.md](docs/architecture/modeling.md#19-luantorio-multiblock-modeler-codex-skill) |
| <a name="20-mv-assembler"></a>20. MV Assembler | [mv-machines.md](docs/architecture/mv-machines.md#20-mv-assembler) |
| <a name="21-handheld-mining-drills-and-lv-charging"></a>21. Handheld mining drills and LV charging | [tools.md](docs/architecture/tools.md#21-handheld-mining-drills-and-lv-charging) |
| <a name="22-industrial-sieve-and-ore-processing"></a>22. Industrial Sieve and ore processing | [machines.md](docs/architecture/machines.md#22-industrial-sieve-and-ore-processing) |
| <a name="23-industrial-sawmill-and-wood-recycling"></a>23. Industrial Sawmill and wood recycling | [machines.md](docs/architecture/machines.md#23-industrial-sawmill-and-wood-recycling) |
| <a name="24-handheld-chainsaws-and-the-universal-tree-api"></a>24. Handheld chainsaws and the Universal Tree API | [tools.md](docs/architecture/tools.md#24-handheld-chainsaws-and-the-universal-tree-api) |
| <a name="25-advanced-and-powder-metallurgy"></a>25. Advanced and powder metallurgy | [metallurgy.md](docs/architecture/metallurgy.md#25-advanced-and-powder-metallurgy) |
| <a name="26-mv-gantry-quarry-and-filter-splitter"></a>26. MV Gantry Quarry and Filter Splitter | [mining.md](docs/architecture/mining.md#26-mv-gantry-quarry-and-filter-splitter) |
| <a name="27-organic-fertilizers-and-fertile-soil"></a>27. Organic fertilizers and fertile soil | [agriculture.md](docs/architecture/agriculture.md#27-organic-fertilizers-and-fertile-soil) |
| <a name="28-ethanol-production-and-portable-fuel"></a>28. Ethanol production and portable fuel | [fluids.md](docs/architecture/fluids.md#28-ethanol-production-and-portable-fuel) |
| 29. Universal Railway API | [railway.md](docs/architecture/railway.md) |

<details>
<summary>Original subsection links</summary>

| Original subsection | Canonical location |
| --- | --- |
| <a name="universal-storage-api-methods"></a>Universal Storage API Methods | [storage.md](docs/architecture/storage.md#universal-storage-api-methods) |
| <a name="multiblock-cache-network-luantoriocache"></a>Multiblock Cache Network (`luantorio:cache`) | [storage.md](docs/architecture/storage.md#multiblock-cache-network-luantoriocache) |
| <a name="node-interaction--mining-protection-cachelua--strongboxlua"></a>Node Interaction & Mining Protection (`cache.lua` & `strongbox.lua`) | [storage.md](docs/architecture/storage.md#node-interaction--mining-protection-cachelua--strongboxlua) |
| <a name="orientation-connection-and-recovery"></a>Orientation, connection and recovery | [transport.md](docs/architecture/transport.md#orientation-connection-and-recovery) |
| <a name="scheduling-and-persistence"></a>Scheduling and persistence | [transport.md](docs/architecture/transport.md#scheduling-and-persistence) |
| <a name="visuals-and-jam-recovery"></a>Visuals and jam recovery | [transport.md](docs/architecture/transport.md#visuals-and-jam-recovery) |
| <a name="t2-crafting"></a>T2 crafting | [transport.md](docs/architecture/transport.md#t2-crafting) |
| <a name="membership-and-persistence"></a>Membership and persistence | [energy.md](docs/architecture/energy.md#membership-and-persistence) |
| <a name="allocation-and-statistics"></a>Allocation and statistics | [energy.md](docs/architecture/energy.md#allocation-and-statistics) |
| <a name="transformer-operation"></a>Transformer operation | [energy.md](docs/architecture/energy.md#transformer-operation) |
| <a name="integration-examples"></a>Integration examples | [energy.md](docs/architecture/energy.md#integration-examples) |
| <a name="shared-forge-and-constructor-interface"></a>Shared Forge and Constructor interface | [machines.md](docs/architecture/machines.md#shared-forge-and-constructor-interface) |
| <a name="unified-inventory-recipe-guide"></a>Unified Inventory recipe guide | [machines.md](docs/architecture/machines.md#unified-inventory-recipe-guide) |
| <a name="vanilla-iron-display-names"></a>Vanilla Iron display names | [materials.md](docs/architecture/materials.md#vanilla-iron-display-names) |
| <a name="registered-materials-and-production"></a>Registered materials and production | [materials.md](docs/architecture/materials.md#registered-materials-and-production) |
| <a name="constructor-production"></a>Constructor production | [materials.md](docs/architecture/materials.md#constructor-production) |
| <a name="metallurgy-and-assembly"></a>Metallurgy and assembly | [materials.md](docs/architecture/materials.md#metallurgy-and-assembly) |
| <a name="pattern-registration-and-coordinates"></a>Pattern registration and coordinates | [multiblock.md](docs/architecture/multiblock.md#pattern-registration-and-coordinates) |
| <a name="public-api"></a>Public API | [multiblock.md](docs/architecture/multiblock.md#public-api) |
| <a name="lifecycle-protection-and-persistence"></a>Lifecycle, protection and persistence | [multiblock.md](docs/architecture/multiblock.md#lifecycle-protection-and-persistence) |
| <a name="lifecycle-callbacks-and-offline-processing"></a>Lifecycle callbacks and offline processing | [multiblock.md](docs/architecture/multiblock.md#lifecycle-callbacks-and-offline-processing) |
| <a name="logistics-and-crafting"></a>Logistics and crafting | [multiblock.md](docs/architecture/multiblock.md#logistics-and-crafting) |
| <a name="example-controller-registration"></a>Example controller registration | [multiblock.md](docs/architecture/multiblock.md#example-controller-registration) |
| <a name="formed-member-variants"></a>Formed member variants | [multiblock.md](docs/architecture/multiblock.md#formed-member-variants) |
| <a name="storage-rates-and-devices"></a>Storage, rates and devices | [fluids.md](docs/architecture/fluids.md#storage-rates-and-devices) |
| <a name="public-lua-apis"></a>Public Lua APIs | [fluids.md](docs/architecture/fluids.md#public-lua-apis) |
| <a name="topology-scheduling-and-conservation"></a>Topology, scheduling and conservation | [fluids.md](docs/architecture/fluids.md#topology-scheduling-and-conservation) |
| <a name="recipes-and-player-interactions"></a>Recipes and player interactions | [fluids.md](docs/architecture/fluids.md#recipes-and-player-interactions) |
| <a name="extension-examples"></a>Extension examples | [fluids.md](docs/architecture/fluids.md#extension-examples) |
| <a name="implementation-files"></a>Implementation files | [fluids.md](docs/architecture/fluids.md#implementation-files) |
| <a name="controller-crafting-and-structure"></a>Controller crafting and structure | [thermal-machines.md](docs/architecture/thermal-machines.md#controller-crafting-and-structure) |
| <a name="recipes-and-processing"></a>Recipes and processing | [thermal-machines.md](docs/architecture/thermal-machines.md#recipes-and-processing) |
| <a name="lifecycle-interface-and-effects"></a>Lifecycle, interface and effects | [thermal-machines.md](docs/architecture/thermal-machines.md#lifecycle-interface-and-effects) |
| <a name="fuel-and-offline-balance"></a>Fuel and offline balance | [thermal-machines.md](docs/architecture/thermal-machines.md#fuel-and-offline-balance) |
| <a name="implementation-files-1"></a>Implementation files | [thermal-machines.md](docs/architecture/thermal-machines.md#implementation-files) |
| <a name="controller-crafting-and-structure-1"></a>Controller crafting and structure | [thermal-machines.md](docs/architecture/thermal-machines.md#controller-crafting-and-structure-1) |
| <a name="ingredient-equivalence-and-recipes"></a>Ingredient equivalence and recipes | [thermal-machines.md](docs/architecture/thermal-machines.md#ingredient-equivalence-and-recipes) |
| <a name="production-lifecycle-and-recovery"></a>Production, lifecycle and recovery | [thermal-machines.md](docs/architecture/thermal-machines.md#production-lifecycle-and-recovery) |
| <a name="implementation-files-2"></a>Implementation files | [thermal-machines.md](docs/architecture/thermal-machines.md#implementation-files-1) |
| <a name="manual-transition-to-tier-2-task-094"></a>Manual transition to Tier 2 Task 09.4 | [thermal-machines.md](docs/architecture/thermal-machines.md#manual-transition-to-tier-2-task-094) |
| <a name="tier-2-task-06"></a>Tier 2 Task 06 | [verification.md](docs/architecture/verification.md#tier-2-task-06) |
| <a name="controller-recipe-and-structure"></a>Controller recipe and structure | [mv-machines.md](docs/architecture/mv-machines.md#controller-recipe-and-structure) |
| <a name="fuel-water-and-mv"></a>Fuel, Water and MV | [mv-machines.md](docs/architecture/mv-machines.md#fuel-water-and-mv) |
| <a name="catch-up-effects-and-maintenance"></a>Catch-up, effects and maintenance | [mv-machines.md](docs/architecture/mv-machines.md#catch-up-effects-and-maintenance) |
| <a name="files-and-verification"></a>Files and verification | [mv-machines.md](docs/architecture/mv-machines.md#files-and-verification) |
| <a name="model-sources-and-processing"></a>Model sources and processing | [modeling.md](docs/architecture/modeling.md#model-sources-and-processing) |
| <a name="reference-migration-and-results"></a>Reference migration and results | [modeling.md](docs/architecture/modeling.md#reference-migration-and-results) |
| <a name="construction-and-ports"></a>Construction and ports | [mv-machines.md](docs/architecture/mv-machines.md#construction-and-ports) |
| <a name="assembly-recipe-api"></a>Assembly Recipe API | [mv-machines.md](docs/architecture/mv-machines.md#assembly-recipe-api) |
| <a name="production-and-maintenance"></a>Production and maintenance | [mv-machines.md](docs/architecture/mv-machines.md#production-and-maintenance) |
| <a name="formed-appearance-and-verification"></a>Formed appearance and verification | [mv-machines.md](docs/architecture/mv-machines.md#formed-appearance-and-verification) |
| <a name="state-crafting-and-excavation"></a>State, crafting and excavation | [tools.md](docs/architecture/tools.md#state-crafting-and-excavation) |
| <a name="tunnel-mining"></a>Tunnel mining | [tools.md](docs/architecture/tools.md#tunnel-mining) |
| <a name="charging-and-maintenance"></a>Charging and maintenance | [tools.md](docs/architecture/tools.md#charging-and-maintenance) |
| <a name="construction-and-progression"></a>Construction and progression | [machines.md](docs/architecture/machines.md#construction-and-progression) |
| <a name="sieving-recipe-api"></a>Sieving Recipe API | [machines.md](docs/architecture/machines.md#sieving-recipe-api) |
| <a name="production-and-recovery"></a>Production and recovery | [machines.md](docs/architecture/machines.md#production-and-recovery) |
| <a name="group-recipe-api-and-finalization"></a>Group Recipe API and finalization | [machines.md](docs/architecture/machines.md#group-recipe-api-and-finalization) |
| <a name="wood-and-organic-crushing"></a>Wood and organic crushing | [machines.md](docs/architecture/machines.md#wood-and-organic-crushing) |
| <a name="construction-and-operation"></a>Construction and operation | [machines.md](docs/architecture/machines.md#construction-and-operation) |
| <a name="manufacturing-and-tool-state"></a>Manufacturing and tool state | [tools.md](docs/architecture/tools.md#manufacturing-and-tool-state) |
| <a name="cutting-and-power"></a>Cutting and power | [tools.md](docs/architecture/tools.md#cutting-and-power) |
| <a name="tree-api"></a>Tree API | [tools.md](docs/architecture/tools.md#tree-api) |
| <a name="ownership-and-harvest-safety"></a>Ownership and harvest safety | [tools.md](docs/architecture/tools.md#ownership-and-harvest-safety) |
| <a name="refractory-furnace"></a>Refractory Furnace | [metallurgy.md](docs/architecture/metallurgy.md#refractory-furnace) |
| <a name="components-and-formed-presentation"></a>Components and formed presentation | [metallurgy.md](docs/architecture/metallurgy.md#components-and-formed-presentation) |
| <a name="area-and-excavation"></a>Area and excavation | [mining.md](docs/architecture/mining.md#area-and-excavation) |
| <a name="mining-and-safety"></a>Mining and safety | [mining.md](docs/architecture/mining.md#mining-and-safety) |
| <a name="autonomous-loading"></a>Autonomous loading | [mining.md](docs/architecture/mining.md#autonomous-loading) |
| <a name="presentation-and-sorting"></a>Presentation and sorting | [mining.md](docs/architecture/mining.md#presentation-and-sorting) |
| <a name="agriculture-api"></a>Agriculture API | [agriculture.md](docs/architecture/agriculture.md#agriculture-api) |
| <a name="farming-and-persistence"></a>Farming and persistence | [agriculture.md](docs/architecture/agriculture.md#farming-and-persistence) |
| <a name="fermenter"></a>Fermenter | [fluids.md](docs/architecture/fluids.md#fermenter) |
| <a name="containers-and-fluid-filler"></a>Containers and Fluid Filler | [fluids.md](docs/architecture/fluids.md#containers-and-fluid-filler) |
| <a name="portable-fuel-and-saved-tools"></a>Portable fuel and saved tools | [fluids.md](docs/architecture/fluids.md#portable-fuel-and-saved-tools) |

</details>
