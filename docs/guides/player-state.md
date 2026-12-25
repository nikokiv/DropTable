---
sidebar_position: 5
---

# Manage player state

A built drop table holds the rules. State holds the counters for one player using those rules, including pity, stock spent, and progress inside each subtable. Create a separate state for each player and root drop table that uses these features.

## Keep the state returned by a roll

```lua
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local DropTable = require(ReplicatedStorage.Packages.DropTable)

local pool = DropTable.new()
    :add("Potion", 9)
    :add("Banner", 1, { stock = 1 })
    :build()

local state = pool:createState()
local inventory = {}

local function collect()
    local rewards, nextState = pool:roll({ state = state })
    for _, reward in rewards do
        inventory[reward.id] = (inventory[reward.id] or 0) + reward.qty
    end
    state = nextState
    return rewards
end
```

This example keeps one player's state and inventory in memory. In a server handling multiple players, store a record for each player. The state you pass in is immutable. Keep the returned state when the reward update succeeds, even if the roll awarded nothing. If you reuse the old state, the next roll starts with the old counters.

`rollMany` takes and returns state the same way. Pass the current state to `getPreview` to see the next draw without advancing anything. Use a state created or restored by the root table you are calling. A state created by another built table is invalid, even if both definitions contain the same rows.

## Reset or persist progress

`pool:resetState(state)` returns fresh progress and leaves the previous snapshot intact. Replace the stored snapshot with the return value to apply the reset. Keep the returned state in memory for session-only rewards, or [serialize it to save it across sessions](./saving-progress.md).
