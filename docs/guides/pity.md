---
sidebar_position: 3
---

# Configure pity

Pity changes a reward's odds after consecutive eligible draws that miss it. A hit resets its counter. `hardAt` sets the pull at which the guarantee becomes due. For example, `hardAt = 4` makes it due after three misses. Every pity config has a hard threshold, and you can add a boost window before it.

## Hard pity

Set `hardAt` to the pull on which an eligible entry or group becomes due. One due group takes the draw. Competing groups wait their turn, and a group with no stock left cannot take it. A guarantee on a subtable guarantees entry into that branch. The child can return no rewards.

```lua
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local DropTable = require(ReplicatedStorage.Packages.DropTable)

local pool = DropTable.new()
    :add("Common", 90)
    :add("Exclusive", 10, {
        pity = { hardAt = 4 },
    })
    :build()

local state = pool:createState()

for pull = 1, 4 do
    local exclusive = pool:getPreview({ state = state })[2]
    print(pull, string.format("%.0f", exclusive.chance * 100))

    -- Select Common until hard pity takes over.
    local _, nextState = pool:roll({
        state = state,
        rng = function()
            return 0
        end,
    })

    state = nextState
end

--[[ Output:
    1    10
    2    10
    3    10
    4    100
]]
```

The chance remains at its base value of 10% until the fourth consecutive pull without the exclusive reward, when hard pity guarantees it.

## Soft pity

Soft pity gradually increases a reward's chance as the player approaches the hard pity guarantee.

Use `softStart` to specify when the increase begins and `softStep` to control how much the chance increases on each boosted pull.

```lua
local pool = DropTable.new()
    :add("Common", 90)
    :add("Exclusive", 10, {
        pity = {
            hardAt = 4,
            softStart = 2,
            softStep = 0.20,
        },
    })
    :build()

local state = pool:createState()

for pull = 1, 4 do
    local exclusive = pool:getPreview({ state = state })[2]
    print(pull, string.format("%.0f", exclusive.chance * 100))

    -- Select Common until hard pity takes over.
    local _, nextState = pool:roll({
        state = state,
        rng = function()
            return 0
        end,
    })

    state = nextState
end

--[[ Output:
    1    10
    2    30
    3    50
    4    100
]]
```

In this example, `softStart = 2` applies the first boost on the second pull, while `softStep = 0.20` adds 20 percentage points on each boosted pull. Hard pity still guarantees the reward on the fourth pull.

Omit `softStep` to distribute the increase evenly from the base chance to the hard pity guarantee.

For more control, provide a custom `curve(pull, baseChance)` function that returns a target chance from 0 to 1. `baseChance` is the eligible entry or group's share of the total weight after filtering out sold-out rows. The curve overrides the step-based increase and can lower a chance. Keep it free of side effects, as `getPreview()` also evaluates it.

:::note

Both hard and soft pity rely on [player state](./player-state.md) to track each player's progress. A completed roll can advance pity even when it returns no rewards.

The custom RNG used in these examples makes the results reproducible for demonstration purposes. Use the default RNG in live gameplay.

:::

## Share a counter across rewards

Give related entries the same `pityGroup`. Set the policy on one member, or supply matching policies on all members.

```lua
local rares = DropTable.new()
    :add("Common", 90)
    :add("Amethyst", 7, { pityGroup = "rare", pity = { hardAt = 3 } })
    :add("Moonstone", 3, { pityGroup = "rare" })
    :build()
```

The group starts with a combined 10% chance. After two misses, the third roll selects the group and splits the award 70% Amethyst, 30% Moonstone. Either hit resets the shared counter. For a guarantee on a whole subtable, put the policy on the parent branch.

## Combine pity with other rules

- If several guarantees are due at once, the one that has been due the longest takes the draw. Equal waits favor the group with the lowest available member weight, then the earlier row in declaration order.
- During soft pity, entries outside pity groups share any leftover chance by weight. If the targets exceed 100%, or there are no positive-weight entries outside the pity groups, positive targets are normalized in proportion to one another. For example, in a table with just two pity entries, targets of 30% and 20% resolve to 60% and 40%.
- If every resolved weight is zero, the draw is an implicit miss. For example, if those two curves both return zero, the roll returns an empty reward list and both eligible counters advance. A due hard guarantee still takes precedence over soft pity.
- A sold-out entry cannot be selected by pity. A group with other available members can still award one of them.
- A zero-weight entry can be useful for a milestone that should never drop early. Give it hard pity with no soft boost, and roll it separately when the usual drop should still happen. [Monster drops](../examples/monster-drops.md)

For a reward that builds pity across daily claims, see [Daily reward wheel](../examples/daily-reward-wheel.md).
