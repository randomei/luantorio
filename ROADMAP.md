# Luantorio technology roadmap

| Tier | Name | Scope |
| --- | --- | --- |
| 0 | Primitive Industry | Solid-fuel Forge, bulk storage and basic components |
| 1 | Electrification | LV generation and processing, passive conveyor logistics, Coal Locomotive, Minecart T1, Passenger Minecart, Railway Station T1 with integrated coal refueling |
| 2 | Heavy Industry | MV generation, multiblock production, advanced metallurgy, T2 transport, portable tools, automated excavation, finite-fertility farming, renewable Ethanol for T2 tools, Biofuel Locomotive, Minecart T2, planned Railway Station T2 |
| 3 | Petrochemical Industry | Future planning, including battery production and survival access to T3 tools and the Charging Station |
| 4 | Atomic Industry | Future planning |
| 5 | Space Age | Future planning |
| 6 | Interplanetary Industry | Future planning |

Future agriculture work may include chemical fertilizers and phosphate processing, irrigation, greenhouses, hydroponics, farm automation and extraterrestrial cultivation. The implemented behavior and evidence for Tier 2 are recorded in the technical architecture and the Task 10 and 10.1 verification reports. [Technical architecture index](docs/architecture/README.md) · [Task 10 verification](tests/tier2p10/README.md) · [Task 10.1 verification](tests/tier2p10/biofuel/README.md)

Both locomotives can haul mixed consists of freight and passenger wagons on shared standard rail routes. Rolling stock can be placed and pushed by hand before a route is assigned. The Tier 1 Passenger Minecart provides native seating and offline travel. [Railway architecture](docs/architecture/railway.md)

| Railway component | Tier | Status |
| --- | ---: | --- |
| Coal Locomotive | 1 | Available |
| Minecart T1 | 1 | Available |
| Passenger Minecart | 1 | Available |
| Railway Station T1 with integrated coal refueling | 1 | Available |
| Station timetable system | 1 | Planned |
| Minecart Loader | 1 | Planned |
| Minecart Unloader | 1 | Planned |
| Biofuel Locomotive | 2 | Available |
| Minecart T2 | 2 | Available |
| Railway Station T2 with integrated coal and Ethanol refueling | 2 | Planned |

Both station tiers operate without electricity and associate automatically with the adjacent rail at the front. Named stations with stable IDs provide the stops for automatic timetables. Each station tier integrates its own refueling. Separate, scalable Minecart Loaders and Unloaders will handle cargo. [Station design](docs/architecture/railway.md#stations)

## Railway development

| Task | Description | Status |
| --- | --- | --- |
| [10.1g](Task%2010.1g.md) | Railway Core | Implemented |
| [10.1h.1](Task%2010.1h.1.md) | Biofuel Locomotive | Implemented |
| [10.1h.1a](Task%2010.1h.1a.md) | Coal Locomotive | Implemented |
| [10.1h.2](Task%2010.1h.2.md) | Freight Minecarts | Implemented |
| [10.1h.3](Task%2010.1h.3.md) | Passenger Minecart and passenger simplification | Implemented |
| 10.1h.4 | Rolling Stock Integration | Substantially covered by completed tasks |
| [10.1i.1](Task%2010.1i.1.md) | Railway Station T1 and station infrastructure | Implemented |
| 10.1i.2 | Timetable System and Automatic Dispatch | Planned |
| 10.1i.3 | Minecart Loader and Minecart Unloader | Planned |
| 10.1i.4 | Railway Station T2 and Ethanol refueling | Planned |
| 10.1i.5 | Automated Railway Integration and Balancing | Planned |
| 10.1j | Railway Integration and Acceptance | Planned |
| 10.2 | Technology Progression Audit | Planned |
| 10.3 | Tier 2 System Integration | Planned |
| 10.4 | Tier 2 Balance | Planned |
| 10.5 | Performance and Persistence Verification | Planned |
| 10.6 | Final Tier 2 Acceptance and Freeze | Planned |

Task 10.1i.5 covers the remaining automated service and rolling-stock balance checks. Task 10.1j covers mixed-fleet gameplay, persistence, route and native interaction acceptance. [Railway verification index](docs/architecture/README.md#verification) · [Station T1 verification](tests/tier2p10/railway_station_t1/README.md)

### Planned timetable behavior

Players will create reusable named timetables by selecting an ordered list of stable station IDs. Several trains can use one timetable. Trains can make intermediate stops, pass stations omitted from the timetable and reverse as needed. The planned operating modes are Single Journey, Repeat Timetable and Shuttle. Local Travel and Manual Route remain available.

Each stop can specify a timed wait, full cargo, empty cargo, refueling to a specified level or manual departure. Cargo conditions become fully operational with the corresponding loaders and unloaders. Complex branches, switches, signal blocks, closed physical loops and automatic alternate-path selection remain future work.
