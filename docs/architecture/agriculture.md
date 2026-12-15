# Agriculture

[Architecture index](README.md)

## 27. Organic fertilizers and fertile soil

The Electric Constructor converts four Mulch to one Organic Fertilizer for 120 FE at 50 FE/s. The ordinary shapeless recipe combines two Organic Fertilizer with one Saltpeter Dust for two Enriched Fertilizer. Both fertilizer items stack to 99. Only the Constructor produces Organic Fertilizer.

| Fertilizer | Apply or craft cost | Untilled / dry / wet node suffixes | Capacity | Wet growth rate |
| --- | ---: | --- | ---: | ---: |
| Mulch | 4 | `mulched_dirt`, `mulched_soil`, `mulched_soil_wet` | 16 | 1.5× |
| Organic Fertilizer | 2 | `fertilized_dirt`, `fertilized_soil`, `fertilized_soil_wet` | 32 | 2× |
| Enriched Fertilizer | 4 | `enriched_dirt`, `enriched_soil`, `enriched_soil_wet` | 64 | 3× |

The three soil recipes combine one ordinary Dirt with the listed fertilizer quantity. Untilled fertile dirt items are plain stackable nodes. Player placement initializes the full capacity. All nine placed nodes drop one ordinary Dirt and carry no fertility in their drops. Wet and dry farmland are hidden construction states. The world stores the integer balance as `luantorio:fertility` in the soil node. Missing, invalid and exhausted balances revert to the appropriate ordinary dirt or farmland without refilling. The normalizer runs on load for the nine registered nodes.

Right-click with a fertilizer to apply it to ordinary Dirt, standard dry or wet farmland, or an existing fertile equivalent. Use the same material for a refill or a stronger one for an upgrade. Existing cultivation and hydration are preserved. The transaction verifies an online player, interact privileges, protection, reach, a plain material stack at the current wield slot, quantity and the soil snapshot. A successful survival application commits the exact debit. Creative mode requires the appropriate held stack and quantity and leaves it in the inventory. Same-level full soil, downgrades and protected targets leave the stack untouched.

### Agriculture API

| Method | Contract |
| --- | --- |
| `register_soil(def)` | Load-time registry for an ID, numeric level, capacity and multiplier, a material and cost, and registered `nodes.base`, `nodes.dry` and `nodes.wet` names. Provider adapters own placement and transitions. |
| `register_crop(def)` | Records a unique ID, seed and ordered stage names. Validates the registered `next_plant` chain. The provider adapter installs callbacks for verified crops. |
| `get_fertility(pos)` | Returns a snapshot of node, state, level, amount, capacity and effective multiplier, or `nil` and a reason. |
| `get_growth_multiplier(pos)` | Returns the multiplier for valid wet supported soil, or 1. |
| `get_provider()` | Returns the selected provider identifier and a boolean indicating whether fertilization is enabled. |
| `fertilize(pos, context)` | Takes a `context.player` and its exact `context.stack`. Returns `true` and the updated wielded ItemStack after committing, or `false` and a reason. |
| `consume_fertility(pos, 1, context)` | Requires an internal one-use growth authorization and a confirmed stage transition. A caller cannot debit arbitrary nodes through this method. |

### Farming and persistence

The Standard Farming adapter uses Minetest Game's original Wheat and Cotton timers, validated stage chains and unmodified growth checks. Germination keeps the ordinary timer. After a successful callback, the adapter shortens the provider's newly sampled 166–286 second timer for an eligible wet-soil crop. It records the current stage, original interval and multiplier in `luantorio:crop_schedule` on the crop. Fertilization leaves any interval already running undisturbed. If an accelerated timer fires early and its supporting soil can no longer sustain its scheduled rate, it waits the remaining ordinary interval. Failed growth uses the provider retry interval and consumes no fertility. For an eligible shortened interval, the confirmed transition debits exactly one nutrient unit, including a callback serviced later than its deadline. Exhaustion leaves the crop intact and its next timer ordinary. Choice of fertilizer never changes crop drops.

The Standard Farming hoe and hydration integration preserves the provider's tool wear, water radius, wet/dry groups and reversion rules. Soil swaps preserve unrelated metadata, inventories, timers and relevant node parameters. The adapter updates matching geological placement marks with the new node name. Marked ordinary tilling, farmland reversion, grass and snow transitions preserve that mark. Custom infotext is preserved. Fertility presentation uses owned infotext only where no other display takes precedence. The Quarry has no entries for fertile nodes and rejects a marked ordinary replacement as placed geology.

The Farming Redo adapter verifies the Farming provider's registered functions, soil definitions and hydration ABM. It enables the same fertilizer items, craft recipes, hydration and nutrient balances with Farming Redo release 2026-11-25. Ordinary hoes and the Hoe Bomb preserve fertility when tilling. The growth adapter checks the stock native stage definitions for Wheat, Cotton, Corn, Potato, Beetroot, Barley, Oat, Rye and Rice when registered. Native germination and the first directly planted interval run at their ordinary rate. Later shortened timers delegate to the native growth checks, cap the callback at one stage and debit one nutrient after confirming that stage. Ordinary timers retain the native elapsed-time behavior. Bonemeal growth leaves fertility unchanged. Grapes on trellises, Tomatoes on stakes and other unaudited growth paths use their provider's ordinary behavior. An unsupported provider leaves valid existing fertility dormant. [Farming Redo release](https://content.luanti.org/packages/TenPlus1/farming/releases/39959/)

Agriculture adds no global step, mapblock leases, background catch-up process or permanent entities. Standard node timers persist through ordinary restart and mapblock reload. The transaction runs synchronously. An abrupt crash can persist the soil and crop mapblocks independently near their boundary, and player inventories and mapblocks are also saved separately. The [Task 10 verification](../../tests/tier2p10/README.md) records natural and controlled timing, native client checks and the industrial fixtures. [Luanti 5.18.1 Lua API](https://github.com/luanti-org/luanti/blob/5.18.1/doc/lua_api.md)
