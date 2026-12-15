# Luantorio industrial visual style

Build a readable machine, starting with a foundation and its largest working
assembly. Tie components together with plausible supports, couplings,
manifolds and material paths. Give heat, load, and operator-facing parts
different profiles so the structure reads as one installation. Use asymmetry
when it explains the flow. Leave negative space around access points and avoid
parts that cross reserved cells or player approach paths.

| Machine purpose | Useful visual cues |
| --- | --- |
| Power generation | Boiler or combustion chamber, turbine and generator train, flanges, pipes, reinforced base, exhaust where appropriate |
| Assembly | Work surface, chamber, gantry or manipulators, feed path, product guides, motors and controls |
| Metallurgy | Refractory-lined chamber, reinforced shell, heat shielding, coils or access door, thermal indicator |
| Fluid handling | Vessel profile, reinforcing rings, Brass flanges, inspection window and level indicator |

These cues guide appearance within the approved layout.

## Material and connector language

Use the [shared palette](../../../../tools/multiblock_modeler/materials.py)
and established pixel-art media. Steel carries main structures, dark steel
marks heavy housings and reinforcement, and iron suits basic supports. Brass
suggests fluid fittings and decorative pipes. Copper signals LV, while
Electrum signals MV. Refractory surfaces convey heat, insulation protects
electrical contacts, and glass suits inspection openings. Prefer crisp tile
details and the normal 64×64 atlas unless another supported size serves the
model. Check that adjacent atlas sampling preserves intended details and seams.

- Use a hopper, intake tray, or chute for item input. Use a discharge slot
  and product guide for item output.
- Center fluid fittings on the Brass Pipe contact and leave clearance for its
  connection. Align Copper LV and Electrum MV housings with their actual cable
  face and contact.
- Put a recognizable control surface on an accessible face. Reuse the same
  mesh for active and idle controllers where possible. Show operation with
  atlas changes, status lights, or authorized bounded effects.
- Use pipe runs and mechanical details to describe function. Keep permanent
  structural decoration in segmented node geometry and keep active effects
  separate from production logic.

Judge these choices in the assembled exports. Recheck front and rear views
and one side after adding details so the front panel, ports, and moving-product
paths remain legible.
