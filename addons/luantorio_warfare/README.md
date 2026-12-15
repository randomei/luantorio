# Luantorio Warfare

Enable this addon alongside Luantorio in Luanti's world configuration. It uses
Minetest Game's TNT mod for the gunpowder item. For a manual installation, place
the addon directory in your Luanti mods folder next to the Luantorio directory.

| Recipe | Output |
| --- | --- |
| 1 Brass Ingot in the Electric Constructor | 4 Bullet Casings at 120 FE per batch |
| 1 Lead Ingot in the Electric Constructor | 4 Bullet Tips at 100 FE per batch |
| 1 Bullet Casing, 1 Bullet Tip, and 1 Gun Powder in any pattern | 1 Turret Ammo |

Craft a Basic Turret using this grid.

| Left | Middle | Right |
| --- | --- | --- |
| | Iron Rod | |
| Iron Plate | Iron Gear | Iron Plate |
| Iron Screw | Copper Wire | Iron Screw |

Load Turret Ammo by right-clicking the turret or feeding it from a conveyor
on any horizontal side. A loaded turret checks for visible hostiles within
12 nodes once per second, consuming one round per shot for 4 base damage.
It targets untamed entities whose mob mod marks them as monsters. Minetest
Game itself does not spawn hostile mobs.

Nearby mobs, including Mobs Redo monsters, animals, and NPCs, show a health
bar above them. It updates as they take damage or heal.

The turret sound uses a single shot trimmed from Felix Blume's CC0 1.0
[rifle recording](https://freesound.org/people/felix.blume/sounds/136399/).
