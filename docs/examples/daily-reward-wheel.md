---
sidebar_position: 2
---

# Daily reward wheel

## Goal

Give each player one free spin per UTC calendar day. The exclusive Star Trail starts at 2%. If the player keeps missing it, the odds rise starting on spin four and the seventh spin guarantees it. Winning the trail starts a fresh streak.

## Build and claim a spin

Put this in a server Script using the package path from [Installation](../installation.md). The player record has an inventory, the last day claimed, and serialized wheel progress. An absent `wheelProgress` field starts fresh.

```lua
local DropTable = require(game:GetService("ReplicatedStorage").Packages.DropTable)

local wheel = DropTable.new()
    :add("Coins", 55, { qty = { min = 100 } })
    :add("Gems", 28, { qty = { min = 5 } })
    :add("Boost Ticket", 15)
    :add("Star Trail", 2, {
        pity = { softStart = 4, softStep = 0.10, hardAt = 7 },
    })
    :build()

local function claimSpin(data, day)
    if day <= data.lastSpinDay then
        return nil, "already-claimed"
    end

    local state = wheel:restoreState(data.wheelProgress)
    local prizes, nextState = wheel:roll({ state = state })
    local progress = wheel:serializeState(nextState)

    for _, prize in prizes do
        data.inventory[prize.id] = (data.inventory[prize.id] or 0) + prize.qty
    end
    data.wheelProgress = progress
    data.lastSpinDay = day
    return prizes
end

local demo = { inventory = {}, lastSpinDay = -1 }
local today = math.floor(os.time() / 86400)
local prizes = assert(claimSpin(demo, today))
print("Today's prize:", prizes[1].id)
local _, reason = claimSpin(demo, today)
assert(reason == "already-claimed")
```

If every prior spin in the streak missed the Star Trail, the next-spin odds are:

| Spin in streak | Star Trail chance |
| -------------- | ----------------- |
| 1–3            | 2%                |
| 4              | 12%               |
| 5              | 22%               |
| 6              | 32%               |
| 7              | 100%              |

Skipping a day leaves the streak intact. Only a completed spin changes the saved wheel progress. For the meaning of each setting, see [Configure pity](../guides/pity.md).

## Connect it to your game

- Compute the day on the server. This design resets at UTC midnight. A 24-hour cooldown would instead store a timestamp and check the time elapsed since the last claim.
- Run the check, inventory update, and wheel update against the same player record. With a session-locked profile, call `claimSpin` only while the profile is active. If you operate directly on DataStore, use the [atomic update pattern](../guides/saving-progress.md#roblox-datastore) so a second server cannot award the same day's spin.
- Play the animation from the prize the server accepted. For the odds before spinning, call `wheel:getPreview({ state = wheel:restoreState(data.wheelProgress) })` and send the percentages to the client. Refresh after a successful claim.
- To offer the exclusive only once, add `stock = 1` to its entry. Subsequent spins can still award the other prizes. [Limit rewards with stock](../guides/stock.md)
