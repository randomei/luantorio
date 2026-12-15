# Proven Luantorio models

## Coal Power Plant

Use this reference for a coherent industrial silhouette and legacy
compatibility. Look at its shared metallic base, thermal and mechanical
assemblies, Brass piping, functional ports, and shared controller geometry
with idle and active atlases. It uses 24 occupied cells, 24 unique meshes,
and 2,460 triangles. Use its structure as an example alongside each new
machine's approved pattern.

- [Manifest](../../../../tools/machine_models/coal_power_plant/manifest.json) and [model source](../../../../tools/machine_models/coal_power_plant/model.py).
- [Generated data](../../../../coal_plant_geometry.lua), [runtime controller](../../../../coal_power_plant.lua), and [compatibility exporter](../../../../tools/generate_coal_plant_assets.py).
- [Offline preview](../../../../screenshots/modeler/coal-power-plant.png), [collision overlay](../../../../screenshots/modeler/coal-power-plant-collisions.png), and [Luanti capture](../../../../screenshots/modeler/coal-power-plant-luanti.jpg).
- [Task 07 server fixtures](../../../../tests/tier2p7/run.sh) and [registered definition exporter](../../../../tests/modeler/run-runtime.sh).

## Service Module

Use this four-cell test-only structure to study an off-center controller,
distinct original casing choices that share mesh media, a reserved air cell,
an ignored slot, and a port with a nonzero visual rotation. The port illustrates
separate collision and selection overrides and real logical face verification.
Keep this fixture out of production registration.

- [Fixture manifest](../../../../tests/modeler/fixtures/service_module/manifest.json) and [fixture model](../../../../tests/modeler/fixtures/service_module/model.py).
- [Port overlay](../../../../screenshots/modeler/service-module-ports.png) and [exploded preview](../../../../screenshots/modeler/service-module-exploded.png).
- [Disposable Lua integration](../../../../tests/modeler/runtime.lua) and [toolkit commands](../../../../tools/README-modeler.md#reference-and-runtime-verification).
