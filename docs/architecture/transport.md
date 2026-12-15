# Item transport

[Architecture index](README.md)

## 4. Tiered virtual conveyor pipelines

The common Transportation API lives under `luantorio.conveyor`. It serves ordered belt paths and lift columns. Electrical energy tiers are independent of these speeds. Both transportation tiers are passive.

| Property | T1 | T2 |
| --- | ---: | ---: |
| Speed | 4 blocks/s | 8 blocks/s |
| Travel interval per block | 250000 μs | 125000 μs |
| Nominal throughput | 4 items/s | 8 items/s |
| Capacity | 1 item per block | 1 item per block |

| API | Contract |
| --- | --- |
| `register_tier({id, speed, capacity_per_node})` | Registers a unique numeric tier ID and derives the interval from speed. The scheduler supports integer speeds up to 8 with an exact microsecond interval and one item of capacity per node. |
| `get_tier(id)` | Returns a copy of the definition including `interval_us`. |
| `get_node_tier(name)` and `get_node_kind(name)` | Return the declared tier ID and physical family for every supported straight, corner or lift variant. |
| `are_compatible(a, b)` | Accepts two equal, registered tier IDs for direct transportation. |
| `register_machine_ports(name, {inputs, outputs})` | Declares local input and output faces on a universal device. |
| `get_machine_face_dir(node, face)` and `get_neighbor_role(neighbor, pos, tier)` | Resolve world directions and classify neighbors. Omit `tier` to use the transport type at `pos`. |
| `rebuild_line_at(pos)` and `update_adjacent(pos)` | Reconcile affected paths and refresh their physical variants and endpoints. |
| `insert_at(pos, item_name, count, source_pos)` | Offers one item to a belt segment and returns the remainder. Automation supplies its physical source for direction and tier checks. |

### Orientation, connection and recovery

Belt flow is the inverse of `core.facedir_to_dir(node.param2)`. Each path retains one tier, its ordered members, and its position-to-line and segment indices. Feeder candidates are limited to that tier before applying the existing straight priority and perpendicular hash tie-break. Additional feeders can side-load at the segment index. The head and tail validate actual participants and directions before transferring. Head-on pairs and closed loops can jam.

Automatic placement tries to pair an adjacent source and a distinct target. It ranks compatible belt ends ahead of eligible machine ports, then storage. Aligned ends and the pointed node influence candidates within a priority. The fallback uses the player's facing, and Sneak forces that fallback. Only a compatible open upstream head may bend after placement succeeds. Protected members require authorization.

A T1 belt may sit alongside T2 without merging, presenting a connected corner or accepting direct transfer. A belt addresses only a matching lift tier. A mismatch at the exit keeps the item in the original queue and pauses admission. Replacing the endpoint with a compatible one permits the queued item to continue. Storage devices, machines and logistics junctions remain independent universal owners between tiers.

Wrench left-click reverses a homogeneous belt path and validates every member and its protection before changing it. Right-click rotates an individual belt. Rebuilds inspect affected old paths, including unloaded mapblocks that can be loaded on demand, and retain known ownership when required map data is unavailable. Rebuilt paths accept reclaimed items only from the same tier up to the surviving capacity. Excess items drop at the break through ordinary item salvage. Unknown explicit saved tiers cannot process or merge as T1.

### Scheduling and persistence

Belts, junctions and lifts use the same nominal 50 ms scheduler. It calls each subsystem once per pass and skips excess whole passes after a delay. A belt's travel time is the number of remaining physical blocks times its tier interval. A lift uses its full height from entry to exit. Belt queues are ordered by ready time, so a farther downstream side-load can reach the exit first.

T2 keeps independent admission and output deadlines. Tail extraction, side-loading, lift delivery, Splitter and Merger output, and direct insertion all share the destination's admission deadline. The source retains its item until the destination accepts it. The scheduler processes output before tail extraction, so a full one-block line can refill in the same pass. T2 computes each item's ready time from its logical admission slot. An event less than one slot late keeps its phase. An expired slot or a blocked output starts a new phase, and one pass admits and delivers at most one item per line. T1 retains the prior tail cooldown and ready-queue output behavior.

`conveyor_lines` stores tier, source and destination, ordered positions, queue entries and jam state. Each entry retains name, count, segment index and timing. T2 records save the checkpoint clock and next eligible deadlines so remaining travel and phase can be rebased on restart without granting offline transfer credit. Existing saves without a tier resolve to T1. Older `flow_dir` records still expand into ordered positions, and T1 retains its previous startup rebasing policy. Dirty queues checkpoint every five seconds and at shutdown. Topology changes checkpoint immediately. Luanti persists map data and ModStorage separately, so a crash can still interrupt a transfer between owners.

### Visuals and jam recovery

Only recognized legacy queue records without a tier may default to T1. Preserve existing queue ownership through rebuild, reversal and recovery, including mixed lift columns that are offline.


Running belt information reports tier, speed, nominal throughput and travel, length and occupancy. Jammed belts reuse an extraction-only detached inventory and display the blockage reason where known. Recovery sessions are bound to the current queue owner and require the existing access checks. Extraction debits the corresponding authoritative queue entries and leaves remaining entry timestamps intact.

The same `luantorio:visual_item` entity traces both tiers at their declared speed. It is transient, nonphysical and non-authoritative. The system retires outdated entities when their queue entry is recovered or delivered, when a route is rebuilt, or when an invalid endpoint is detected. T2 reuses the established straight and corner geometry with amber guard rails, reinforced trim and a distinct 32-pixel tread.

## 5. Logistics junctions and lifts

- Splitters accept items from the back and try the left, forward and right in round-robin order. They skip blocked outputs and hold zero items. A rejected route leaves the item with its source.
- Mergers hold one item per input face. The front output draws from the left, back and right inputs in round-robin order at up to four items per second. Occupied slots and the rotation index remain under `merger_latches`. Both tiers can feed or receive from a universal junction.
- A lift needs at least two blocks and carries one item per member. The bottom and top ports face independently. The active entry and exit roles depend on travel direction. Wrench left-click reverses a homogeneous column, and right-click rotates an endpoint. T2 has reinforced guide rails and a separate downward shaft appearance.
- Normal placement rejects a lift block above or below a different-tier lift. If external changes create a mixed column, its affected queues remain owned and its entry and exit are disabled. Once the column is repaired or split into homogeneous sections, valid sections reclaim only matching-tier items. Excess items use the same salvage as belts.
- Lift queues are stored under `conveyor_lifts`, with direction, homogeneous tier and endpoint positions. The common scheduler, rebase rules, access checks and extraction-only recovery apply to both lift tiers. Rebuilds refresh belts at both endpoint elevations.

### T2 crafting

Four Conveyor T1, one Gearbox and one Bearing produce four Conveyor T2. Two Conveyor Lift T1, one Electric Motor and one Gearbox produce two Conveyor Lift T2. Crafting uses the ordinary grid and provides the only upgrade path.

```text
Conveyor T2    Conveyor Lift T2
B G B          L M L
B R B          . G .
```

`B` is Conveyor T1, `L` is Conveyor Lift T1, `G` is Gearbox, `R` is Bearing and `M` is Electric Motor.

See the [Tier 2 Task 09 verification report](../../tests/tier2p9/README.md) for controlled timing, real throughput, comparative performance, save recovery and client screenshots.

---

### Filter Splitter

The Filter Splitter has a rear input, exact-name lists of up to sixteen entries for the left and right routes, and a forward route for unmatched items. Its crafting grid uses Iron Plates around a Basic Control Circuit, Servo Motors around an ordinary Splitter, and an Electrum Wire below. Each item matches at most one list. The authorized interface configures names and shows item icons without consuming items. The junction keeps no item inventory and enforces a single 125 ms interval across all successful transfers. A blocked chosen destination rejects the transfer. T1 and T2 retain their existing source and destination timing and queue ownership. [Verification, model previews and client screenshots](../../tests/tier2p9_7/README.md)
