---
sidebar_position: 1
---

# Pet egg hatching

## Goal

Let a player spend 100 coins to hatch one Meadow Egg, or 500 coins to hatch five. Every egg yields one pet. The animation reveals the results in hatch order, and the inventory stacks duplicate pets by ID.

## Build the egg and hatch it

Put this in a server Script using the package path from [Installation](../installation.md). Build the egg once. Since every entry is an ordinary weighted reward, all players can roll the same table without keeping any DropTable state.

```lua
local DropTable = require(game:GetService("ReplicatedStorage").Packages.DropTable)

local meadowEgg = DropTable.new()
    :add("Bunny", 45)
    :add("Puppy", 30)
    :add("Kitten", 20)
    :add("Moon Moth", 4)
    :add("Tiny Dragon", 1)
    :build()

local function hatch(data, count)
    if count ~= 1 and count ~= 5 then
        return nil, "invalid-count"
    end

    local cost = count * 100
    if data.coins < cost then
        return nil, "not-enough-coins"
    end

    local pets
    if count == 5 then
        pets = meadowEgg:rollMany(5)
    else
        pets = meadowEgg:roll()
    end

    for _, pet in pets do
        data.pets[pet.id] = (data.pets[pet.id] or 0) + pet.qty
    end
    data.coins -= cost
    return pets
end

local demo = { coins = 500, pets = {} }
local hatched = assert(hatch(demo, 5))
for index, pet in hatched do
    print(index, pet.id)
end
```

The weights total 100, so Tiny Dragon has a 1% chance on each egg. The five draws use the same odds and can repeat a pet. With these entries, `rollMany(5)` returns five rows in order, and the server updates the inventory before handing those rows to the animation.

## Connect it to your game

- Pass the player's loaded data record as `data`. Give it a coin balance and a `pets` inventory. Keep the balance deduction and pet grants together in that record so they save together.
- Let the client request a hatch count. Check the count, player eligibility, balance, and any inventory capacity on the server. Send the resulting pet IDs back for display. [Roblox client-server validation](https://create.roblox.com/docs/scripting/security/client-server-boundary)
- Keep the unmerged results for individual reveals. If your UI only needs total quantities, the [batch rolls guide](../guides/rolling.md#roll-a-batch) shows how to merge duplicates.
- An odds panel can use `meadowEgg:getPreview()`. Label the percentages as per-egg odds. For example, the chance of at least one Tiny Dragon in five independent hatches is `1 − 0.99^5`, about 4.9%. [Preview the odds](../guides/previews.md)
