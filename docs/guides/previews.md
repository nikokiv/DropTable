---
sidebar_position: 8
---

# Preview the odds

Use `getPreview()` to inspect the chances of the next draw without rolling. Without state, it reports fresh-player odds. Pass `{ state = currentState }` to account for the player's pity, remaining stock, and child progress.

## Read the result rows

```lua
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local DropTable = require(ReplicatedStorage.Packages.DropTable)

local pool = DropTable.new()
    :add("Potion", 3)
    :add("Banner", 1, { stock = 1 })
    :addNothing(1)
    :build()

local state = pool:createState()
for _, row in pool:getPreview({ state = state }) do
    local label = if row.kind == "item" then row.id else "No reward"
    print(string.format("%s has a %.0f%% chance", label, row.chance * 100))
end
```

Rows follow declaration order. Each has a `kind` and a `chance` from 0 to 1. The fresh chances above are 60% Potion, 20% Banner, and 20% no reward. After the player receives the Banner, its row remains with 0% and `remainingStock = 0`. The next roll is 75% Potion and 25% no reward.

| Kind      | Other fields                                                                                          |
| --------- | ----------------------------------------------------------------------------------------------------- |
| `item`    | `id`, optional `entryId`, `qty` bounds, and `remainingStock` for limited stock                        |
| `table`   | `key`, `children`, `qty` bounds for the number of child draws, and `remainingStock` for limited stock |
| `nothing` | Explicit miss with no reward fields                                                                   |

An unavailable row can have a zero chance, and a fully exhausted pool can have zero chance on every row. A preview changes when the player state changes. For example, a hard pity guarantee can give one item or group all of the chance on the next draw. [Configure pity](./pity.md)

## Read a nested preview

```lua
local gems = DropTable.new()
    :add("Ruby", 3)
    :add("Sapphire", 7)
    :build()

local chest = DropTable.new()
    :add("Coins", 90)
    :addTable("gems", gems, 10)
    :build()

for _, branch in chest:getPreview() do
    if branch.kind == "table" then
        for _, child in branch.children do
            if child.kind == "item" then
                local chance = branch.chance * child.chance
                print(string.format("%s has a %.0f%% chance", child.id, chance * 100))
            end
        end
    end
end
```

The parent preview shows the chance of selecting the branch. Child chances are conditional on entering it. Here Ruby is 30% within the gem pool and 3% per chest roll. If the same reward appears along several mutually exclusive paths with one draw each, add those path chances to get its overall chance.

A branch with multiple child draws still previews only the next child draw. Pity and stock can change before later draws. Likewise, the preview of one draw is not the chance of getting a reward at least once in a batch.

## Show odds in your UI

Compute stateful odds on the server from the same progress you will use for the roll. Display percentages with enough precision for rare rewards and refresh after the player's state changes. A preview has a 100,000-row limit across the full tree, including child rows.
