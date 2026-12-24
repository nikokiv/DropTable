---
sidebar_position: 5
---

# Save player progress

A drop table is the recipe. Its state is one player's pity, stock, and progress inside subtables. Keep the recipe in code and save the player's state as a record.

## Create, resume, and reset

```luau
local DropTable = require(game:GetService("ReplicatedStorage").Packages.DropTable)

local wheel = DropTable.new()
    :add("Coins", 98, { qty = { min = 100 } })
    :add("Star Trail", 2, { pity = { hardAt = 7 } })
    :build()

local fresh = wheel:createState()
local rewards, nextState = wheel:roll({ state = fresh })

-- After granting the rewards, put this record in your save.
local saved = wheel:serializeState(nextState)

local resumed = wheel:restoreState(saved)
local reset = wheel:resetState(resumed)
local resetSave = wheel:serializeState(reset)
```

- **New player:** Call `createState()`. Calling `restoreState(nil)` also gives you fresh progress.
- **Returning player:** Pass the saved record to `restoreState()` on the matching drop table.
- **Reset:** Call `resetState(state)`, then save the returned state if the reset should survive a rejoin.

The state you pass to a roll stays intact. Commit the returned state after granting the rewards. If the grant fails, keep the old state. If a roll succeeds and yields an empty reward list, keep the new state so the miss still counts toward pity.

Use stable entry IDs, group names, and subtable keys for progress you want to keep. Restore ignores removed keys and starts new ones fresh. Missing or invalid counters start fresh. An unsupported save schema raises an error, so handle it before the player can roll or overwrite their save.

## Roblox DataStore

Put this code on the server, after the `wheel` definition above. This version keeps the prize inventory, last spin day, and wheel progress in one record. `UpdateAsync` can run its callback again when another server writes the same key, so the callback builds the saved inventory and uses the same random seed on each attempt. Award tools, play effects, or send UI updates after the write. [Roblox DataStore guide](https://create.roblox.com/docs/cloud-services/data-stores), [`UpdateAsync` reference](https://create.roblox.com/docs/reference/engine/classes/GlobalDataStore#UpdateAsync)

```luau
local DataStoreService = game:GetService("DataStoreService")
local store = DataStoreService:GetDataStore("DailyWheel_v1")

local function updatePlayer(userId, transform)
    return pcall(function()
        return store:UpdateAsync("player:" .. userId, transform)
    end)
end

local function claimDailySpin(userId)
    local day = math.floor(os.time() / 86400)
    local seed = DropTable.Prng.new():nextUint32()

    return updatePlayer(userId, function(saved)
        local record = saved or { inventory = {}, lastSpinDay = -1 }
        if day <= record.lastSpinDay then
            return nil -- Cancel this write. Today's spin is already claimed.
        end

        local state = wheel:restoreState(record.wheelProgress)
        local rewards, nextState = wheel:roll({
            state = state,
            rng = DropTable.Prng.new(seed),
        })

        local inventory = table.clone(record.inventory)
        for _, reward in rewards do
            inventory[reward.id] = (inventory[reward.id] or 0) + reward.qty
        end

        return {
            inventory = inventory,
            lastSpinDay = day,
            wheelProgress = wheel:serializeState(nextState),
        }
    end)
end

local function resetWheel(userId)
    return updatePlayer(userId, function(saved)
        if saved == nil then
            return nil
        end

        local record = table.clone(saved)
        local current = wheel:restoreState(record.wheelProgress)
        record.wheelProgress = wheel:serializeState(wheel:resetState(current))
        return record
    end)
end
```

Check the two returns from `claimDailySpin(player.UserId)`. If the first is `false`, the request raised an error. Tell the player to retry and keep their current UI state. The next claim still checks the saved day before writing. If it's `true` and the second is `nil`, the spin was already claimed. If it's `true` and the second is a record, use that saved inventory to update the game. The reset clears wheel progress and keeps the inventory and daily limit.

## ProfileStore

If your game already uses ProfileStore, put the serialized state in `profile.Data` with the player's inventory. The code below uses an active profile. Set up session start and end, including `profile:EndSession()` when the player leaves, in your profile manager. ProfileStore autosaves `profile.Data` during the session. [ProfileStore tutorial](https://madstudioroblox.github.io/ProfileStore/tutorial/), [ProfileStore API](https://madstudioroblox.github.io/ProfileStore/api/)

Add `Inventory = {}` and `LastWheelDay = -1` to your profile template and reconcile it when a session opens. `WheelProgress` can start missing. Add the following functions after the same `wheel` definition.

```luau
local function spinWithProfile(profile)
    if not profile:IsActive() then
        return nil
    end

    local data = profile.Data
    local day = math.floor(os.time() / 86400)
    if day <= data.LastWheelDay then
        return nil
    end

    local state = wheel:restoreState(data.WheelProgress)
    local rewards, nextState = wheel:roll({ state = state })
    local saved = wheel:serializeState(nextState)

    for _, reward in rewards do
        data.Inventory[reward.id] = (data.Inventory[reward.id] or 0) + reward.qty
    end
    data.WheelProgress = saved
    data.LastWheelDay = day
    return rewards
end

local function resetWithProfile(profile)
    if profile:IsActive() then
        local current = wheel:restoreState(profile.Data.WheelProgress)
        profile.Data.WheelProgress = wheel:serializeState(wheel:resetState(current))
    end
end
```

The first spin creates progress from the missing field. The next spin resumes it, including after a rejoin. These functions update inventory and progress together without yielding between them. Once the profile session ends, stop handling spin requests for that profile.
