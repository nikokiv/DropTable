---
sidebar_position: 6
---

# Save player progress

Persist the serialized state alongside the player's inventory. This keeps the counters and the rewards they produced in the same saved record. Build the table from your game configuration each time the server starts.

## Serialize and restore

```lua
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local DropTable = require(ReplicatedStorage.Packages.DropTable)

local pool = DropTable.new()
    :add("Coins", 9, { qty = { min = 25 } })
    :add("Star Badge", 1, { stock = 1 })
    :build()

local state = pool:restoreState(nil)
local rewards, nextState = pool:roll({ state = state })
local savedProgress = pool:serializeState(nextState)

local resumed = pool:restoreState(savedProgress)
```

`restoreState(nil)` gives fresh progress. Save the result of `serializeState()` instead of writing the in-memory snapshot directly. On load, call `restoreState()` before using the progress in a roll. To persist a reset, serialize the result of `resetState()`.

Use stable entry IDs, pity group names, and subtable keys to carry progress across definition changes. When restoring, removed keys are ignored and new keys start fresh. Rename keys only if you also migrate the old records or intend to start those counters over. An unsupported schema version raises an error. Handle that load failure before allowing a claim or writing a replacement record.

Give each root pool its own field or key within the player's record. For a seasonal reset, include the season in that field or key. Serialized progress contains the save format version and counters, so any pool can restore keys that happen to match. Reusing a key for a different reward can carry the old stock or pity to the new reward. Distinguish a successful load with no saved progress from a failed load. Only the first case should start fresh.

## Roblox DataStore

Use one `UpdateAsync` to record both the inventory change and the new progress. The following server-side function also stores a claim number, so it can reject a retry of a claim already recorded. For a daily reward, use the UTC day number as the claim number. For other scheduled rewards, use a monotonically increasing number from your server's claim rules. [Roblox DataStore guide](https://create.roblox.com/docs/cloud-services/data-stores)

Place this after the `pool` definition above.

```lua
local DataStoreService = game:GetService("DataStoreService")
local store = DataStoreService:GetDataStore("ClaimRewards_v1")

local function claimReward(userId, claimNumber)
    local seed = DropTable.Prng.new():nextUint32()

    return pcall(function()
        return store:UpdateAsync("player:" .. userId, function(saved)
            local record = saved or { inventory = {}, lastClaim = -1 }
            if claimNumber <= record.lastClaim then
                return nil
            end

            local state = pool:restoreState(record.progress)
            local rewards, nextState = pool:roll({
                state = state,
                rng = DropTable.Prng.new(seed),
            })

            local inventory = table.clone(record.inventory)
            for _, reward in rewards do
                inventory[reward.id] = (inventory[reward.id] or 0) + reward.qty
            end

            local updated = table.clone(record)
            updated.inventory = inventory
            updated.progress = pool:serializeState(nextState)
            updated.lastClaim = claimNumber
            return updated
        end)
    end)
end
```

The callback can run again if another server updates the same key. It recomputes from the latest saved progress and restarts the same seed on each attempt. Keep the callback free of yields and external grants. Use the committed record to update the game after the write. [UpdateAsync reference](https://create.roblox.com/docs/reference/engine/classes/GlobalDataStore#UpdateAsync)

The first return tells you whether the request succeeded. On an error, retry with the same claim number. If the call succeeds with a nil record, the callback canceled the write because the claim was already recorded or a newer one took precedence. If it succeeds with a record, use the committed inventory. If the UI needs the actual prize rows, store them with that claim in the same record.

For the [daily wheel](../examples/daily-reward-wheel.md), use its wheel definition here, pass `math.floor(os.time() / 86400)` as the claim number, and route each claim through this update.

## ProfileStore

With a session-locked profile, store the serialized progress and inventory on `profile.Data`. Add `Inventory = {}` to the profile template and reconcile it when loading. Leave `RewardProgress` absent until the first roll. This code assumes your server already starts profile sessions and ends them when players leave. [ProfileStore tutorial](https://madstudioroblox.github.io/ProfileStore/tutorial/)

```lua
local function awardWithProfile(profile)
    if not profile:IsActive() then
        return nil
    end

    local data = profile.Data
    local state = pool:restoreState(data.RewardProgress)
    local rewards, nextState = pool:roll({ state = state })
    local progress = pool:serializeState(nextState)

    for _, reward in rewards do
        data.Inventory[reward.id] = (data.Inventory[reward.id] or 0) + reward.qty
    end
    data.RewardProgress = progress
    return rewards
end
```

Update the fields together without yielding and let ProfileStore save the record. Keep handling reward requests only while the session is active. [ProfileStore API](https://madstudioroblox.github.io/ProfileStore/api/)
