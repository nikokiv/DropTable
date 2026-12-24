---
sidebar_position: 7
---

# Preview the odds

Call `getPreview()` to see fresh-player odds. Pass `{ state = state }` to see the odds for a returning player. A preview reads progress without rolling or spending anything.

Each row has a `kind` and a `chance` from 0 to 1. Multiply by 100 for a percentage. An item row has an `id`, a `qty` range, and `remainingStock` when limited. A table row has a `key`, a `qty` range for the number of child draws, and `children`. A nothing row represents an explicit miss.

## Hard and soft pity

For a hard pity, the preview jumps to 100% when the next roll is guaranteed. For a soft pity, it rises during the boost window. This demo uses a callback that lands on the first ordinary row until hard pity takes over. It lets you see both curves without waiting for lucky or unlucky rolls.

```luau
local DropTable = require(game:GetService("ReplicatedStorage").Packages.DropTable)

local hard = DropTable.new()
    :add("Common", 90)
    :add("Exclusive", 10, { pity = { hardAt = 4 } })
    :build()

local soft = DropTable.new()
    :add("Common", 90)
    :add("Exclusive", 10, { pity = { softStart = 2, softStep = 0.20, hardAt = 4 } })
    :build()

for _, loot in { hard, soft } do
    local state = loot:createState()
    for pull = 1, 4 do
        local rows = loot:getPreview({ state = state })
        print(string.format("Pull %d: %.0f%% Exclusive", pull, rows[2].chance * 100))
        local _, nextState = loot:roll({ state = state, rng = function()
            return 0
        end })
        state = nextState
    end
end
```

You'll see 10%, 10%, 10%, 100% for hard pity and 10%, 30%, 50%, 100% for soft pity. When multiple rewards share pity, the preview shows each member's share of the group's chance.

## Knockout stock

In a stock-limited pool, sold-out rows stay in the preview with a zero chance. You can leave them on a reward screen and mark them as collected.

```luau
local DropTable = require(game:GetService("ReplicatedStorage").Packages.DropTable)

local sack = DropTable.new()
    :add("Snowman Hat", 1, { stock = 1 })
    :add("Gingerbread Sled", 1, { stock = 1 })
    :build()

local _, afterOne = sack:roll({ state = sack:createState(), rng = function()
    return 0
end })

for _, row in sack:getPreview({ state = afterOne }) do
    if row.kind == "item" then
        print(row.id, row.remainingStock, row.chance * 100)
    end
end
```

The hat shows zero stock and 0%. The sled is the only item left, so it shows 100%. Once the whole sack is empty, every chance is zero.

## Subtables

The parent preview shows your chance to enter the branch. A child row shows the chance of that outcome once you're inside. Multiply the two for the chance on the first child draw.

```luau
local DropTable = require(game:GetService("ReplicatedStorage").Packages.DropTable)

local rareGems = DropTable.new()
    :add("Ruby", 3)
    :add("Sapphire", 7)
    :build()

local monster = DropTable.new()
    :add("Coins", 90)
    :addTable("rare gems", rareGems, 10)
    :build()

for _, branch in monster:getPreview() do
    if branch.kind == "table" then
        for _, row in branch.children do
            if row.kind == "item" then
                local chance = branch.chance * row.chance
                print(string.format("%s: %.0f%% per monster roll", row.id, chance * 100))
            end
        end
    end
end
```

The rare branch opens 10% of the time. Once you're in, Ruby has a 30% chance, so a monster roll has a 3% Ruby chance. If a branch draws several times, its preview still describes the next child draw. Stock and pity can change before later draws.
