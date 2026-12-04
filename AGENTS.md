# Luantorio workspace notes

- Luantorio is a Luanti Lua mod for networked bulk caches, 32-slot strongboxes, and virtual conveyor lines. Its internal mod ID is `luantorio`. See [Luantorio Technical Architecture](Luantorio%20Technical%20Architecture.md) for behavior and API contracts.
- Cache and conveyor storage represent items by name and count. Cache deposits and automated strongbox pulls leave stacks with wear or custom metadata in place.
- A cache holds 5,000 items. When more than 100 caches are physically connected, each cache uses local storage until the component is split into smaller groups. This keeps different access points from updating overlapping subsets.
- Conveyor topology rebuilds load existing mapblocks on demand so unloaded sections of a line remain connected. Queue changes are checkpointed every five seconds and at shutdown. Topology changes checkpoint immediately. Luanti persists map data and mod storage separately, so transfers can still become inconsistent after a crash.
- Verified on Luanti 5.17.0 in a disposable Minetest Game world, including stack preservation, the 100-cache boundary, automated transfer, and rebuild across an initially unloaded mapblock after restart. All six Lua files passed `luac -p`.
- Always use mod API for current installed Luanti version from Luanti git (https://github.com/luanti-org/luanti) at doc/lua_api.md
