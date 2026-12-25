---
sidebar_position: 1
---

# Getting started

DropTable picks loot for Roblox games. Use it for a pet egg, a daily wheel, or anything that needs to hand out a random reward.

## Your first drop table

A drop table is a list of possible rewards, each with a weight. Build it once and share it across players.

```lua
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local DropTable = require(ReplicatedStorage.Packages.DropTable)

local chest = DropTable.new()
    :add("Coins", 20, { qty = { min = 10, max = 50 } })
    :add("Gem", 10)
    :addNothing(10)
    :build()

for _, reward in chest:roll() do
    print(reward.id, reward.qty)
end
```

The weights add up to 40, so there's a 50% chance of Coins, 25% of a Gem and 25% of nothing. A roll returns an array of rewards, which is empty if it lands on nothing.

Make sure to run rolls on the server, so players can't control their own rewards.

You can also [build tables from data](./guides/from-data.md) if you'd rather keep loot values in a config.

## Next steps

1. [Install DropTable](./installation.md).
2. [Pick an example](./examples/daily-reward-wheel.md) close to what you're building.
3. [Save player progress](./guides/saving-progress.md) when you add pity or stock.
