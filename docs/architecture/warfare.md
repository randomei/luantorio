# Luantorio Warfare addon

[Architecture index](README.md)

## 9. Luantorio Warfare

* The addon uses the internal ID `luantorio_warfare` and depends on Luantorio and Minetest Game's TNT mod. Its Constructor recipes produce four Bullet Casings from one Brass Ingot for 120 FE and four Bullet Tips from one Lead Ingot for 100 FE. One casing, one tip, and one Gun Powder craft one Turret Ammo. The Basic Turret grid is in the [Warfare README](../../addons/luantorio_warfare/README.md).
* The Basic Turret accepts ammo by hand or from any horizontal face. A loaded turret checks for the nearest visible, untamed and unowned monster in its 12-node range, subject to area protection. A shot consumes one round and applies four base fleshy damage. The turret fires at most once per second and plays a positional rifle shot while showing a temporary tracer.
* Mob health bars update every 0.25 seconds for supported monsters, animals, or NPCs within 24 nodes of a player. They read Mobs Redo's health when available and otherwise use engine HP. Attachment height accounts for collision and selection boxes, mesh scaling, and measured mesh heights for Tree Monsters and Obsidian Flans. The bars are recreated as needed.
