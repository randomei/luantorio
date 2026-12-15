# Integrate with Luanti

Read the current [Multiblock and formed variant contracts](../../../../Luantorio%20Technical%20Architecture.md#12-universal-multiblock-api-v1),
[registration and lifecycle code](../../../../api_multiblock.lua),
and [visual implementation](../../../../api_multiblock_visuals.lua).
Confirm the installed engine version and consult that exact tag of Luanti's
`doc/lua_api.md`. The current reference ran on
[Luanti 5.18.1](https://github.com/luanti-org/luanti/blob/5.18.1/doc/lua_api.md).

## Map each cell to its approved role

Layers go bottom to top (+Y), rows front to back (+Z at rotation 0), and
characters left to right (+X). Front is −Z at rotation 0. The controller's
`C` cell is the local origin, `.` is actual reserved air, and `_` is ignored.
Use `luantorio.multiblock.rotate_offset` and `rotate_face` as the runtime
reference. Keep OBJ scale, axis reflection, winding, pre-rotation and UV
conversion in the Toolkit.

A `formed_variants` entry has controller-relative `offset`, `base_node`,
`formed_node`, and optional `rotation_offset` and controller `active_node`.
The formed controller uses zero rotation adjustment. Register visual-only
mesh definitions with the existing adapter and nodebox conventions. Use the
generated mappings, texture references and distinct collision and selection
boxes. Keep alternate original construction nodes as distinct bindings even
when they share one mesh.

A port's outward role and face are declared logically in Lua. Mesh rotation
controls how its formed geometry faces within the cell. Keep port ID, role,
tier, outward face, construction identity, placement identity and binding
generation coherent. Confirm the port against the live bound controller.
The controller owns all inventories, processing state, FE and fluid. Formed
members own visual and binding data.

## Verify the actual runtime

Use [the existing test runner](../../../../tests/modeler/run-runtime.sh)
for its supported Coal Power Plant export and Service Module fixture. With a
different machine, use a small disposable fixture that exports its actual
registered definition, variant data and rotations through
`luantorio.multiblock.get_definition` and the existing runtime helpers.
The generic Toolkit will compare the structured JSON you pass through
`validate ID --runtime-definition PATH`. The shipped runner's `export` mode
is specific to the Coal Power Plant. A mismatched export stops integration.
Repair the source whose declaration is wrong relative to the approved pattern.

In a temporary world, test ordinary construction nodes, formation, idle and
active states, all four rotations, and conveyor, fluid or energy connections
for the machine's actual ports. Check independent selection, access to the
controller, and collision from realistic approach directions. Verify that
damage stops live operations, restores eligible original blocks and drops,
and defers restoration where expansion would intersect a player or physical
object. Check repair, manual unforming, suspension and restart as applicable.
Use a disposable copy of any earlier save needed for compatibility evidence.
An offline overlay checks geometry. A server check can verify bindings and
metadata. Use a Luanti client for rendering, actual interaction, and working
effects, and report unavailable checks separately.
