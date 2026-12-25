---
sidebar_position: 4
---

# Limit rewards with stock

Set `stock` to cap how many times a row can be selected in one player's state. Use `stock = 1` for a collectible that leaves the pool after the player receives it.

```lua
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local DropTable = require(ReplicatedStorage.Packages.DropTable)

local pool = DropTable.new()
    :add("Potion", 1, { stock = 2, qty = { min = 3 } })
    :add("Banner", 1, { stock = 1 })
    :build()

local state = pool:createState()
local drops, nextState = pool:rollMany(3, { state = state, merge = true })

for _, drop in drops do
    print(drop.id, drop.qty)
end

local empty = pool:roll({ state = nextState })
assert(#empty == 0)
```

Each hit spends one unit of stock regardless of how many items it awards. The three draws above grant six Potions and one Banner, in whichever order their first hits occurred. A stock of two gives the Potion two selections. Its base weight is still one while either selection remains.

## What happens as stock runs out

A sold-out row has zero chance and the remaining rows are reweighted. If the Banner is already gone, the Potion has 100% of the remaining chance. If every row is exhausted, a roll gives an empty array. [Preview rows](./previews.md) still include sold-out entries with `remainingStock = 0`, so an interface can show them as collected.

Leave `stock` out on rows that should remain available indefinitely. For duplicate stateful rows sharing a reward ID, assign each row its own stable `entryId`. The resulting rewards can still be merged by reward ID.

## Set the scope of a limit

Stock is per state. Use a separate state per player for personal limits and [save it](./saving-progress.md) if the limit should survive rejoins. A stock limit on a parent branch counts entries into the branch, even if it makes multiple child draws or produces no items. Limits on child rows count their own selections instead.

To restart the whole pool for a new season, reset the player's state and save the fresh value. This also clears pity and nested progress in that pool. To limit a particular reward to a fresh season without clearing unrelated progress, keep that reward in its own table with its own state.
