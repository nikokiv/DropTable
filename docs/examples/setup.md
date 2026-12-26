---
sidebar_position: 0
---

# Set up the examples

Use this setup once in a Roblox test place, then follow any of the three walkthroughs. Each example has its own section of the same player record, so you can run them together and test their inventories independently.

## 1. Install the two modules

1. Install DropTable at `ReplicatedStorage/Packages/DropTable`. [DropTable installation](../installation.md)
2. Install the ProfileStore ModuleScript at `ServerScriptService/ProfileStore`. [ProfileStore installation](https://madstudioroblox.github.io/ProfileStore/tutorial/#getting-profilestore)
3. To test saving across joins, publish a separate test place and enable **Game Settings → Security → Enable Studio Access to API Services** in that place. Use **Play** to start a server and client. [Roblox DataStore Studio access](https://create.roblox.com/docs/cloud-services/data-stores#enable-studio-access)

The walkthroughs use Explorer paths. Create a **ModuleScript** for each module, a **Script** for the server entry points, and a **LocalScript** for each UI. If you sync with Rojo, use `.luau`, `.server.luau`, and `.client.luau` for those files respectively.

## 2. Load and save the player record

In `ServerScriptService/ExampleProfiles` (ModuleScript), define the record and hold one ProfileStore session per connected player.

```lua
local Players = game:GetService("Players")
local ProfileStore = require(script.Parent.ProfileStore)

local store = ProfileStore.New("DropTableExamples_v1", {
    Wheel = { LastSpinDay = -1, Inventory = {} },
    Egg = { Coins = 1000, Pets = {} },
    Monster = { Inventory = {} },
})

local profiles = {}
local ExampleProfiles = {}

function ExampleProfiles.get(player)
    local profile = profiles[player]
    if profile and profile:IsActive() then
        return profile.Data
    end
    return nil
end

local function load(player)
    local profile = store:StartSessionAsync(tostring(player.UserId), {
        Cancel = function()
            return player.Parent ~= Players
        end,
    })

    if not profile then
        if player.Parent == Players then
            player:Kick("Could not load your rewards. Please rejoin.")
        end
        return
    end

    profile:AddUserId(player.UserId)
    profile:Reconcile()
    profile.OnSessionEnd:Connect(function()
        profiles[player] = nil
        if player.Parent == Players then
            player:Kick("Your reward session ended. Please rejoin.")
        end
    end)

    if player.Parent == Players and profile:IsActive() then
        profiles[player] = profile
    else
        profile:EndSession()
    end
end

Players.PlayerRemoving:Connect(function(player)
    local profile = profiles[player]
    if profile then
        profiles[player] = nil
        profile:EndSession()
    end
end)

Players.PlayerAdded:Connect(load)
for _, player in Players:GetPlayers() do
    task.spawn(load, player)
end

return ExampleProfiles
```

Requiring the module starts the session loader. `get(player)` returns the live record once the session is active. Each example checks it before processing a reward. The roll and record updates run without yielding, so the grant and its progress or cost are in the same record when ProfileStore next saves. ProfileStore autosaves during play and saves when the session ends. A reply to the UI acknowledges an in-memory update during the active session. [ProfileStore API](https://madstudioroblox.github.io/ProfileStore/api/)

The template leaves `Wheel.Progress`, `Wheel.LastPrize`, and `Monster.WardenProgress` absent on a new profile. The walkthroughs explain when each field first gets written.

- [Pet egg hatching](./pet-egg-hatching.md)
- [Daily reward wheel](./daily-reward-wheel.md)
- [Monster drops](./monster-drops.md)
