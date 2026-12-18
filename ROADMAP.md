# Luantorio technology roadmap

| Tier | Name | Scope |
| --- | --- | --- |
| 0 | Primitive Industry | Solid-fuel Forge, bulk storage and basic components |
| 1 | Electrification | LV generation and processing, passive conveyor logistics, Coal Locomotive, Minecart T1, Passenger Minecart, Railway Station T1 with integrated coal refueling |
| 2 | Heavy Industry | MV generation, multiblock production, advanced metallurgy, T2 transport, portable tools, automated excavation, finite-fertility farming, renewable Ethanol for T2 tools, Biofuel Locomotive, Minecart T2, Railway Station T2 |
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
| Station timetable system | 1 | Available |
| Minecart Loader | 1 | Available |
| Minecart Unloader | 1 | Available |
| Biofuel Locomotive | 2 | Available |
| Minecart T2 | 2 | Available |
| Railway Station T2 with integrated coal and Ethanol refueling | 2 | Available |

Station T1 connects automatically to its adjacent front rail and supplies Coal during a dwell without electricity. Station T2 additionally receives Ethanol by pipe, holds 200 L and refuels Biofuel Locomotives directly during station service. Named stations provide stops for Single Journey, Repeat Timetable and Shuttle. Automatic Service prioritizes unloading across the whole consist, then loads freight, with concurrent refueling. Ordinary resource limits permit partial service. Each stop can instead cap service with a timeout or require a minimum passenger dwell. A logical FIFO serves both directions while trains can still overlap and pass on shared rails. Minecart Loaders and Unloaders automate freight transfer during station service and are craftable in Tier 1. [Station design](docs/architecture/railway.md#stations) · [Station T2 verification](tests/tier2p10/railway_station_t2/README.md) · [Unified service verification](tests/tier2p10/railway_integration/README.md)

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
| [10.1i.2](Task%2010.1i.2.md) | Timetable System and Automatic Dispatch | Implemented |
| [10.1i.3](Task%2010.1i.3.md) | Minecart Loader and Minecart Unloader | [Implemented and runtime-verified](tests/tier2p10/railway_freight/README.md) |
| [10.1i.4](Task%2010.1i.4.md) | Railway Station T2 and Ethanol refueling | [Implemented and runtime-verified](tests/tier2p10/railway_station_t2/README.md) |
| [10.1i.5](Task%2010.1i.5.md) | Unified Station Service, Logical Queues and Railway Integration | [Implemented and verified](tests/tier2p10/railway_integration/README.md) |
| 10.1j | Railway Integration and Acceptance | Planned |
| 10.2 | Technology Progression Audit | Planned |
| 10.3 | Tier 2 System Integration | Planned |
| 10.4 | Tier 2 Balance | Planned |
| 10.5 | Performance and Persistence Verification | Planned |
| 10.6 | Final Tier 2 Acceptance and Freeze | Planned |

Task 10.1j covers mixed-fleet gameplay, persistence, route and native interaction acceptance. [Railway verification index](docs/architecture/README.md#verification) · [Station T1 verification](tests/tier2p10/railway_station_t1/README.md)

Railway switches, signal blocks, closed physical loops and automatic alternate-path selection remain future work.
