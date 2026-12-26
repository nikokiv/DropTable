---
sidebar_position: 3
---

# Monster drops

In a monster farming game, players fight a familiar enemy for everyday materials and keep coming back for rare drops. Here, two monsters share a gem pool, and Stone Wardens also award a trophy for a kill milestone.

## Goal

- Give Cave Rats and Stone Wardens one main drop per kill. Each has its own common rewards and a different chance of rolling from the shared gem pool.
- Award a Warden Crest alongside the main loot on a player's 500th credited Stone Warden kill. Award it once per player and carry progress across sessions.
- Credit the finishing hit on the server, grant loot once per monster defeat, and show the credited player what they received.

Follow [Set up the examples](./setup.md) first. Create a **RemoteEvent** named `MonsterLoot` in `ReplicatedStorage`.

## 1. Define the monster loot and the milestone

In `ServerScriptService/MonsterRewards` (ModuleScript), build the gem pool once and reference it from each monster table. Use a separate roll for the crest so the normal loot still drops on the milestone kill.

```lua
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local DropTable = require(ReplicatedStorage.Packages.DropTable)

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

local MonsterRewards = {}

function MonsterRewards.award(data, monsterId)
    local loot = lootByMonster[monsterId]
    if not loot then
        return nil
    end

    local rewards = loot:roll()
    if monsterId == "StoneWarden" then
        local state = trophy:restoreState(data.WardenProgress)
        local bonus, nextState = trophy:roll({ state = state })
        data.WardenProgress = trophy:serializeState(nextState)

        for _, reward in bonus do
            table.insert(rewards, reward)
        end
    end

    for _, reward in rewards do
        data.Inventory[reward.id] = (data.Inventory[reward.id] or 0) + reward.qty
    end

    return rewards
end

return MonsterRewards
```

A Warden enters the gem pool 8% of the time. Ruby is 20% inside that pool, so a Warden drops a Ruby on 1.6% of kills. A Rat enters it 2% of the time and drops a Ruby on 0.4% of kills. The gem uses the main drop slot. [Use subtables](../guides/subtables.md)

The trophy's zero weight means that the first 499 trophy rolls advance pity without granting an item. On roll 500, hard pity selects the crest and its stock reaches zero. Save the serialized state on every credited Warden kill, even when the bonus list is empty. The profile then carries both pre-crest progress and post-crest stock across rejoins.

## 2. Credit the finishing hit and grant the rewards

Create a **Folder** named `Monsters` in `Workspace`. Add two anchored **Parts** named `CaveRat` and `StoneWarden` and place them near the spawn with some space between them. These parts act as test monsters. The server adds an Attack prompt, tracks hits, and respawns each monster after a short delay.

In `ServerScriptService/MonsterCombat` (Script), wire the test monsters to the rewards module.

```lua
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Profiles = require(script.Parent.ExampleProfiles)
local MonsterRewards = require(script.Parent.MonsterRewards)
local lootEvent = ReplicatedStorage:WaitForChild("MonsterLoot")
local monsters = workspace:WaitForChild("Monsters")

local function registerMonster(part, monsterId, displayName, maxHealth)
    local health = maxHealth
    local nextHitAt = 0
    local originalTransparency = part.Transparency
    local originalCollision = part.CanCollide

    local prompt = Instance.new("ProximityPrompt")
    prompt.ActionText = "Attack"
    prompt.MaxActivationDistance = 10
    prompt.Parent = part

    local function showHealth()
        prompt.ObjectText = string.format("%s (%d/%d)", displayName, health, maxHealth)
    end

    showHealth()

    prompt.Triggered:Connect(function(player)
        local now = os.clock()
        if health <= 0 or now < nextHitAt then
            return
        end

        local character = player.Character
        local root = character and character:FindFirstChild("HumanoidRootPart")
        local humanoid = character and character:FindFirstChildOfClass("Humanoid")
        if not root or not humanoid or humanoid.Health <= 0 then
            return
        end
        if (root.Position - part.Position).Magnitude > prompt.MaxActivationDistance then
            return
        end

        local record = Profiles.get(player)
        if not record then
            return
        end

        nextHitAt = now + 0.35
        health -= 1
        showHealth()
        if health > 0 then
            return
        end

        prompt.Enabled = false
        part.Transparency = 1
        part.CanCollide = false

        task.delay(3, function()
            health = maxHealth
            part.Transparency = originalTransparency
            part.CanCollide = originalCollision
            showHealth()
            prompt.Enabled = true
        end)

        local rewards = MonsterRewards.award(record.Monster, monsterId)
        if rewards then
            lootEvent:FireClient(player, displayName, rewards)
        end
    end)
end

registerMonster(monsters:WaitForChild("CaveRat"), "CaveRat", "Cave Rat", 2)
registerMonster(monsters:WaitForChild("StoneWarden"), "StoneWarden", "Stone Warden", 3)
```

The prompt supplies a player. The server checks their character, distance, hit cooldown, and profile before accepting the hit. The server chooses the monster ID and grants loot when health transitions from one to zero. It sets health to zero before processing loot, so another prompt trigger during that defeat cannot award it twice. In a game with an existing combat system, call `MonsterRewards.award(record.Monster, monsterId)` at the same point in its server-side defeat handler, after it resolves which player earned credit. [Roblox client-server validation for prompts](https://create.roblox.com/docs/scripting/security/client-server-boundary#proximityprompt)

## 3. Show the loot to the credited player

In `StarterGui`, create a **ScreenGui** named `MonsterLootGui` with `ResetOnSpawn` set to false. Add a **TextLabel** named `Result` with `TextWrapped` enabled and enough room for the monster name and two reward lines.

In `StarterGui/MonsterLootGui/MonsterLootClient` (LocalScript), display the most recent grant. The server sends this event only to the player who landed the finishing hit.

```lua
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local lootEvent = ReplicatedStorage:WaitForChild("MonsterLoot")
local result = script.Parent.Result

result.Text = "Approach a monster and use its Attack prompt."

lootEvent.OnClientEvent:Connect(function(monsterName, rewards)
    local lines = { monsterName .. " dropped:" }
    for _, reward in rewards do
        table.insert(lines, string.format("%d × %s", reward.qty, reward.id))
    end
    result.Text = table.concat(lines, "\n")
end)
```

## Try it in Studio

1. Defeat each monster and check that it yields one main reward. Try a two-player test and have a different player land the last hit. Only that player should see the drop.
2. In a fresh test store, temporarily set `hardAt = 3`. Defeat two Wardens, defeat a Rat, and rejoin. The next Warden should award the crest alongside its main reward. The Rat should have left Warden progress alone.
3. Rejoin once more and defeat additional Wardens. Each should still drop its normal reward, with no second crest.
