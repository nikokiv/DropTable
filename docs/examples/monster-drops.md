---
sidebar_position: 3
---

# Monster drops

## Goal

Give Cave Rats and Stone Wardens different everyday loot, with a chance to enter the same rare gem pool. On a player's 500th credited Stone Warden kill, award a one-time Warden Crest in addition to their usual loot.

## Build the shared loot pool and trophy

Put this in a server Script using the package path from [Installation](../installation.md). Build the gem pool once and reference it from both monster tables. Give the trophy its own table so it can award a bonus without replacing the main drop.

```lua
local DropTable = require(game:GetService("ReplicatedStorage").Packages.DropTable)

local gems = DropTable.new()
    :add("Sapphire", 80)
    :add("Ruby", 20)
    :build()

local lootByMonster = {
    CaveRat = DropTable.new()
        :add("Coins", 70, { qty = { min = 4, max = 12 } })
        :add("Cave Moss", 28)
        :addTable("gems", gems, 2)
        :build(),

    StoneWarden = DropTable.new()
        :add("Coins", 60, { qty = { min = 30, max = 70 } })
        :add("Stone Shard", 32)
        :addTable("gems", gems, 8)
        :build(),
}

local trophy = DropTable.new()
    :add("Warden Crest", 0, { pity = { hardAt = 500 }, stock = 1 })
    :build()

local function awardKill(data, monsterId)
    local loot = lootByMonster[monsterId]
    if not loot then
        return nil, "unknown-monster"
    end

    local rewards = loot:roll()
    local trophyProgress = data.wardenTrophy
    if monsterId == "StoneWarden" then
        local state = trophy:restoreState(trophyProgress)
        local bonus, nextState = trophy:roll({ state = state })
        trophyProgress = trophy:serializeState(nextState)
        for _, reward in bonus do
            table.insert(rewards, reward)
        end
    end

    for _, reward in rewards do
        data.inventory[reward.id] = (data.inventory[reward.id] or 0) + reward.qty
    end
    data.wardenTrophy = trophyProgress
    return rewards
end

local demo = { inventory = {} }
for _, reward in assert(awardKill(demo, "StoneWarden")) do
    print(reward.id, reward.qty)
end
```

The Warden enters the gem pool 8% of the time. Ruby is 20% inside the pool, so a Warden drops a Ruby on 1.6% of kills. The Rat enters the same pool 2% of the time, giving it a 0.4% Ruby chance. Entering the pool uses up the main roll, so the gem replaces the ordinary reward. [Use subtables](../guides/subtables.md)

The trophy has zero weight, so it can only be selected when hard pity forces it. The first 499 trophy rolls award nothing and advance progress. The 500th awards the crest, and its stock then blocks future awards. Call the trophy roll only for Warden kills to keep the milestone tied to the right monster.

## Connect it to your game

- Call `awardKill` once per player credited by your server's combat system. Resolve kill credit and deduplicate death events before rolling. Both loot and milestone progress advance on every call for a valid Warden.
- Keep the trophy's returned progress even when only ordinary loot was awarded. Save it with the inventory so a rejoin preserves the streak and a player who has already earned the crest cannot earn it again. [Save player progress](../guides/saving-progress.md)
- To test the boundary, temporarily set `hardAt = 3` and use fresh demo data. Four credited Warden kills should produce one main drop each and a crest on the third kill only.
