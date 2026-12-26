---
sidebar_position: 2
---

# Daily reward wheel

A daily wheel gives players a reason to come back tomorrow. They press Spin, watch the wheel land on a prize, and see a countdown to their next free spin.

## Goal

- Allow one free spin per player per UTC calendar day. The next spin opens at midnight UTC.
- Start Star Trail at 2%. After three misses, add 10 percentage points per spin. The seventh spin guarantees it. Winning the trail resets the streak.
- Save the prize, reward inventory, claim day, and pity progress together. On rejoin, show today's prize if already claimed, the time until the next spin, and the player's current odds.

Follow [Set up the examples](./setup.md) first. Create a **RemoteFunction** named `DailyWheel` in `ReplicatedStorage`.

## 1. Define the wheel and the claim

In `ServerScriptService/WheelRewards` (ModuleScript), build the wheel and define what happens when a player claims a spin.

```lua
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local DropTable = require(ReplicatedStorage.Packages.DropTable)

local wheel = DropTable.new()
    :add("Coins", 55, { qty = { min = 100 } })
    :add("Gems", 28, { qty = { min = 5 } })
    :add("Boost Ticket", 15)
    :add("Star Trail", 2, {
        pity = { softStart = 4, softStep = 0.10, hardAt = 7 },
    })
    :build()

local WheelRewards = {}

function WheelRewards.claim(data, day)
    if day <= data.LastSpinDay then
        return false
    end

    local state = wheel:restoreState(data.Progress)
    local prizes, nextState = wheel:roll({ state = state })
    local progress = wheel:serializeState(nextState)
    local prize = prizes[1]

    data.Inventory[prize.id] = (data.Inventory[prize.id] or 0) + prize.qty
    data.Progress = progress
    data.LastSpinDay = day
    data.LastPrize = { id = prize.id, qty = prize.qty }
    return true
end

function WheelRewards.view(data, day)
    local state = wheel:restoreState(data.Progress)
    local odds = {}
    for _, row in wheel:getPreview({ state = state }) do
        table.insert(odds, { id = row.id, chance = row.chance })
    end

    return {
        day = day,
        nextSpinAt = (data.LastSpinDay + 1) * 86400,
        todayPrize = if data.LastSpinDay == day then data.LastPrize else nil,
        odds = odds,
    }
end

return WheelRewards
```

The claim restores the saved counters before rolling. It then stores both the new counters and a small copy of the prize for the UI. `view` only reads the record, so opening the wheel or skipping a day leaves the streak intact. After a claim, the preview shows the odds for the **next** spin.

| Spin after consecutive misses | Star Trail chance |
| ----------------------------- | ----------------- |
| 1–3                           | 2%                |
| 4                             | 12%               |
| 5                             | 22%               |
| 6                             | 32%               |
| 7                             | 100%              |

## 2. Answer view and spin requests

In `ServerScriptService/DailyWheelServer` (Script), connect the remote to the active profile. Compute the day once on the server so the claim and its response use the same UTC boundary.

```lua
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Profiles = require(script.Parent.ExampleProfiles)
local WheelRewards = require(script.Parent.WheelRewards)
local remote = ReplicatedStorage:WaitForChild("DailyWheel")

local lastRequest = {}

Players.PlayerRemoving:Connect(function(player)
    lastRequest[player] = nil
end)

remote.OnServerInvoke = function(player, action)
    if action ~= "View" and action ~= "Spin" then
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

    local day = math.floor(os.time() / 86400)
    local data = record.Wheel
    local spun = action == "Spin" and WheelRewards.claim(data, day)
    local view = WheelRewards.view(data, day)

    return { status = "ok", view = view, spun = spun }
end
```

The client requests an action. The server supplies the day, checks eligibility, and chooses the prize. A repeat spin request returns the current view with `spun = false`, so the player can recover today's displayed result after reopening the UI or losing a reply. [Roblox remote functions](https://create.roblox.com/docs/scripting/events/remote#remote-functions)

## 3. Show the wheel, prize, and countdown

In `StarterGui`, create a **ScreenGui** named `DailyWheelGui` and set `ResetOnSpawn` to false. Add these children.

| Class | Name | Setup |
| ----- | ---- | ----- |
| Frame | `Wheel` | Use a square, about 240 × 240 px. Keep `ClipsDescendants` off. |
| TextLabel | `Pointer` | Put it just above the wheel's top center and set its text to `▼`. |
| TextButton | `Spin` | Put it beside or below the wheel. |
| TextLabel | `Odds` | Make room for four lines. |
| TextLabel | `Result` | Make room for the prize or a loading message. |
| LocalScript | `DailyWheelClient` | Paste the blocks below in order. |

Give each element its own space. In `StarterGui/DailyWheelGui/DailyWheelClient`, start by putting one prize label at each stop. The four stops are evenly spaced for display. The percentages beside the wheel show the actual chances.

```lua
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local remote = ReplicatedStorage:WaitForChild("DailyWheel")
local gui = script.Parent
local wheel = gui.Wheel
local button = gui.Spin

local stops = {
    UDim2.fromScale(0.5, 0.18),
    UDim2.fromScale(0.81, 0.5),
    UDim2.fromScale(0.5, 0.82),
    UDim2.fromScale(0.19, 0.5),
}

local labels = {}
for index, position in stops do
    local label = Instance.new("TextLabel")
    label.AnchorPoint = Vector2.new(0.5, 0.5)
    label.Position = position
    label.Size = UDim2.fromOffset(80, 36)
    label.TextWrapped = true
    label.Text = ""
    label.Parent = wheel
    labels[index] = label
end

local view
local busy = false

local function updateButton()
    local remaining = view and math.max(0, math.ceil(view.nextSpinAt - workspace:GetServerTimeNow()))
    button.Interactable = not busy and remaining == 0
    if busy or remaining == nil then
        button.Text = if busy then "Please wait…" else "Loading…"
    elseif remaining == 0 then
        button.Text = "Spin"
    else
        local hours = math.floor(remaining / 3600)
        local minutes = math.floor(remaining / 60) % 60
        button.Text = string.format("Next spin in %02d:%02d:%02d", hours, minutes, remaining % 60)
    end
end

local function prizeAngle(index)
    return ((1 - index) * 90) % 360
end

local function showView(nextView, animate)
    local lines = {}
    local winningAngle

    for index, row in nextView.odds do
        labels[index].Text = row.id
        lines[index] = string.format("%s  %.1f%%", row.id, row.chance * 100)
        if nextView.todayPrize and nextView.todayPrize.id == row.id then
            winningAngle = prizeAngle(index)
        end
    end

    if animate and winningAngle then
        local distance = (winningAngle - wheel.Rotation) % 360
        local tween = TweenService:Create(wheel, TweenInfo.new(1.5, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {
            Rotation = wheel.Rotation + 1080 + distance,
        })
        tween:Play()
        tween.Completed:Wait()
    end

    wheel.Rotation = winningAngle or 0
    view = nextView
    gui.Odds.Text = "Next-spin odds\n" .. table.concat(lines, "\n")
    local prize = view.todayPrize
    gui.Result.Text = if prize then string.format("Today's prize: %d × %s", prize.qty, prize.id)
        else "Your free spin is ready."
end
```

Append the request handler and countdown. The first view restores today's result without replaying the animation. At midnight, the client asks for a fresh view. If the reply fails, it fetches the saved view again before enabling Spin.

```lua
local function request(action)
    if busy then
        return
    end

    busy = true
    updateButton()
    local ok, response = pcall(function()
        return remote:InvokeServer(action)
    end)

    if ok and response.status == "ok" then
        showView(response.view, response.spun)
    else
        view = nil
        gui.Result.Text = if ok and response.status == "loading" then "Loading your rewards…"
            else "Refreshing your wheel…"
    end

    busy = false
    updateButton()
end

button.Activated:Connect(function()
    if button.Interactable then
        request("Spin")
    end
end)

updateButton()
while gui.Parent do
    local day = math.floor(workspace:GetServerTimeNow() / 86400)
    if not view or view.day < day then
        request("View")
    end
    updateButton()
    task.wait(1)
end
```

## Try it in Studio

1. Press **Play** and spin. Check that the wheel points at the awarded prize, the odds refresh, and the button becomes a countdown.
2. Stop and restart Play with the same saved test profile. The wheel should point at today's prize immediately, and it should still count down to midnight.
3. For a quicker reset test in a separate test place, replace `86400` with `30` in all three scripts and give the ProfileStore a fresh name. Claim over several intervals and rejoin between claims to check that eligibility resets each interval and the pity streak carries over.
