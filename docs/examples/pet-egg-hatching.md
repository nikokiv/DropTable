---
sidebar_position: 1
---

# Pet egg hatching

A pet egg shop lets players spend coins to collect pets. They can hatch a single egg or buy a batch, then watch each pet appear in the order it hatched.

## Goal

- Charge 100 coins for one Meadow Egg or 500 coins for five. Each egg yields one pet. Duplicates stack by pet ID.
- Give a fresh profile 1,000 coins and room for 50 pets, counting duplicates toward capacity. Check the balance and capacity before rolling.
- Show the price, per-egg odds, saved balance, and inventory. Reveal the results in hatch order after the server accepts the purchase.

Follow [Set up the examples](./setup.md) first. Create a **RemoteFunction** named `MeadowEgg` in `ReplicatedStorage`.

## 1. Define the egg and validate a purchase

In `ServerScriptService/EggRewards` (ModuleScript), build the egg once. The weights sum to 100, so Tiny Dragon has a 1% chance on each hatch. Each egg in a batch uses the same odds.

```lua
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local DropTable = require(ReplicatedStorage.Packages.DropTable)

local PRICE = 100
local CAPACITY = 50

local egg = DropTable.new()
    :add("Bunny", 45)
    :add("Puppy", 30)
    :add("Kitten", 20)
    :add("Moon Moth", 4)
    :add("Tiny Dragon", 1)
    :build()

local odds = {}
for _, row in egg:getPreview() do
    table.insert(odds, { id = row.id, chance = row.chance })
end

local EggRewards = {}

function EggRewards.hatch(data, count)
    if count ~= 1 and count ~= 5 then
        return nil, "invalid-count"
    end

    local cost = count * PRICE
    if data.Coins < cost then
        return nil, "not-enough-coins"
    end

    local owned = 0
    for _, quantity in data.Pets do
        owned += quantity
    end
    if owned + count > CAPACITY then
        return nil, "inventory-full"
    end

    local pets = egg:rollMany(count)
    for _, pet in pets do
        data.Pets[pet.id] = (data.Pets[pet.id] or 0) + pet.qty
    end
    data.Coins -= cost
    return pets, "ok"
end

function EggRewards.view(data)
    return {
        coins = data.Coins,
        pets = table.clone(data.Pets),
        price = PRICE,
        capacity = CAPACITY,
        odds = odds,
    }
end

return EggRewards
```

`rollMany(count)` keeps one row per egg in the order rolled. The server uses those rows to update the stacked inventory and sends the same rows for individual reveals. The balance and pet updates happen together in the active profile. This egg has fixed odds, so there is no DropTable progress field to save.

## 2. Connect the shop to the profile

In `ServerScriptService/MeadowEggServer` (Script), accept a view request or a hatch count. This shop is available from anywhere. An active profile, sufficient coins, and inventory room are the purchase requirements.

```lua
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Profiles = require(script.Parent.ExampleProfiles)
local EggRewards = require(script.Parent.EggRewards)
local remote = ReplicatedStorage:WaitForChild("MeadowEgg")

local lastRequest = {}

Players.PlayerRemoving:Connect(function(player)
    lastRequest[player] = nil
end)

remote.OnServerInvoke = function(player, action, count)
    if action ~= "View" and action ~= "Hatch" then
        return { status = "invalid-request" }
    end

    local now = os.clock()
    if now - (lastRequest[player] or -math.huge) < 0.25 then
        return { status = "slow-down" }
    end
    lastRequest[player] = now

    local record = Profiles.get(player)
    if not record then
        return { status = "loading" }
    end

    local data = record.Egg
    if action == "View" then
        return { status = "ok", view = EggRewards.view(data) }
    end

    local pets, status = EggRewards.hatch(data, count)
    return { status = status, view = EggRewards.view(data), results = pets }
end
```

The client supplies only the action and count. The server chooses the price and outcomes, then sends the authoritative balance and inventory on both successful and rejected purchases. [Roblox client-server validation](https://create.roblox.com/docs/scripting/security/client-server-boundary)

## 3. Build the shop and reveal the pets

In `StarterGui`, create a **ScreenGui** named `MeadowEggGui` with `ResetOnSpawn` set to false. Add these children and position them so they each have their own space.

| Class | Name | Setup |
| ----- | ---- | ----- |
| TextButton | `HatchOne` | Button for a single egg |
| TextButton | `HatchFive` | Button for a batch |
| TextLabel | `Balance` | One line for coins and capacity |
| TextLabel | `Odds` | Space for six lines |
| TextLabel | `Inventory` | Space for five lines |
| TextLabel | `Result` | One line for reveals and errors |
| LocalScript | `MeadowEggClient` | Paste the blocks below in order |

In `StarterGui/MeadowEggGui/MeadowEggClient`, start with the function that draws the shop from the latest server view. Use the same order in the inventory and the odds list.

```lua
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local remote = ReplicatedStorage:WaitForChild("MeadowEgg")
local gui = script.Parent

local view
local busy = false
local messages = {
    ["not-enough-coins"] = "You need more coins.",
    ["inventory-full"] = "There isn't enough room for this batch.",
    ["slow-down"] = "Please wait a moment and try again.",
}

local function updateButtons()
    gui.HatchOne.Interactable = view ~= nil and not busy
    gui.HatchFive.Interactable = view ~= nil and not busy
end

local function render(snapshot)
    view = snapshot
    local owned = 0
    local inventoryLines = {}
    local oddsLines = { "Per-egg odds" }

    for _, pet in snapshot.odds do
        local quantity = snapshot.pets[pet.id] or 0
        owned += quantity
        table.insert(inventoryLines, string.format("%s × %d", pet.id, quantity))
        table.insert(oddsLines, string.format("%s  %.0f%%", pet.id, pet.chance * 100))
    end

    gui.Balance.Text = string.format("%d coins  |  %d/%d pets", snapshot.coins, owned, snapshot.capacity)
    gui.Inventory.Text = table.concat(inventoryLines, "\n")
    gui.Odds.Text = table.concat(oddsLines, "\n")
    gui.HatchOne.Text = string.format("Hatch 1 · %d coins", snapshot.price)
    gui.HatchFive.Text = string.format("Hatch 5 · %d coins", snapshot.price * 5)
end
```

Append the request and reveal logic. Disable both buttons while a request or reveal is in progress. If a purchase reply is lost, reload the shop view. A second hatch request would be a new purchase.

```lua
local function request(action, count)
    if busy then
        return
    end

    busy = true
    updateButtons()
    local ok, response = pcall(function()
        return remote:InvokeServer(action, count)
    end)

    if ok and response.view then
        render(response.view)
        if response.results then
            local names = {}
            for index, pet in response.results do
                names[index] = pet.id
                gui.Result.Text = string.format("%d/%d · %s", index, #response.results, pet.id)
                task.wait(0.45)
            end
            gui.Result.Text = table.concat(names, ", ")
        elseif response.status == "ok" then
            gui.Result.Text = "Choose how many eggs to hatch."
        else
            gui.Result.Text = messages[response.status] or "That hatch request was rejected."
        end
    else
        view = nil
        gui.Result.Text = "Loading your hatchery…"
    end

    busy = false
    updateButtons()
end

gui.HatchOne.Activated:Connect(function()
    request("Hatch", 1)
end)

gui.HatchFive.Activated:Connect(function()
    request("Hatch", 5)
end)

updateButtons()
while gui.Parent do
    if not view then
        request("View")
    end
    task.wait(1)
end
```

## Try it in Studio

1. In a fresh profile, hatch five. Check for five reveals, 500 remaining coins, and five pets total. If a pet repeats, it should reveal twice and occupy one inventory row.
2. Hatch one, then try to hatch five again. The server should reject the batch and keep the remaining 400 coins and six pets.
3. Rejoin with the same test profile and check the saved inventory and balance. To test capacity, temporarily set `CAPACITY = 3` and try to hatch five on a fresh test profile.
