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

An explicit `nothing` row reports its own chance. When all rows at a level have zero chance, the draw is an implicit miss and produces no rewards. For example, if a pool contains only a sold-out item, its preview has one row at 0% and the actual chance of getting nothing is 100%. A preview changes when the player state changes. [Configure pity](./pity.md)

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

A branch can be selected even when its child is exhausted. For example, a 10% branch with one child draw and all child rows at 0% contributes 10 percentage points to the chest's chance of awarding nothing. A hard guarantee on that branch can make the chance of an empty result 100%.

A branch with multiple child draws still previews only the next child draw. Pity and stock can change before later draws. Likewise, the preview of one draw is not the chance of getting a reward at least once in a batch.

## Show odds in your UI

Compute stateful odds on the server from the same progress you will use for the roll. Display percentages with enough precision for rare rewards and refresh after the player's state changes. A preview has a 100,000-row limit across the full tree, including child rows.

For paid random items, Roblox requires actual numerical odds for the final outcomes, including current odds when paid modifiers apply. A nested or multi-draw purchase can require additional calculation beyond the preview rows. See the [Roblox paid random items guidelines](https://create.roblox.com/docs/production/monetization/paid-random-items).
