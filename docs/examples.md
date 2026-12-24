---
sidebar_position: 3
---

# Examples

Each example uses the install path from the [installation guide](./installation.md). Run the examples separately in a server Script. The printed rewards are where your game would grant items, hatch pets, or update the UI.

## Weighted drops and batch rolls

The Meadow Egg has seven pets and no pity. The weights add up to 100, so you can read them as percentages. Every egg gives one pet, including the tenth egg in a batch.

```luau
local DropTable = require(game:GetService("ReplicatedStorage").Packages.DropTable)

local meadowEgg = DropTable.new()
    :add("Bunny", 30)
    :add("Puppy", 25)
    :add("Kitten", 20)
    :add("Duckling", 12)
    :add("Red Panda", 8)
    :add("Moon Moth", 4)
    :add("Tiny Dragon", 1)
    :build()

local single = meadowEgg:roll()
print("One egg:", single[1].id)

local hatched = meadowEgg:rollMany(10)
for eggNumber, pet in hatched do
    print(eggNumber, pet.id)
end

local stacks = meadowEgg:rollMany(10, { merge = true })
for _, pet in stacks do
    print(pet.id, "x" .. pet.qty)
end
```

Use the unmerged batch for a hatch animation. Use the merged batch to add pets to a stackable inventory. The two calls above demonstrate separate batches. In your game, pick the output you need for that hatch or combine an already-rolled batch in your inventory code.

## Hard pity

The Star Trail has a 2% base chance and is guaranteed on spin 7 after six misses. Winning it early resets the counter. The daily limit and the pity counter live side by side, so coming back tomorrow gives the player another spin and keeps their progress.

```luau
local DropTable = require(game:GetService("ReplicatedStorage").Packages.DropTable)

local wheel = DropTable.new()
    :add("Coins", 55, { qty = { min = 100 } })
    :add("Gems", 28, { qty = { min = 5 } })
    :add("Boost Ticket", 15)
    :add("Star Trail", 2, { pity = { hardAt = 7 } })
    :build()

local lastSpinDay = -1
local state = wheel:createState()

local function trySpin(utcDay)
    if utcDay <= lastSpinDay then
        return
    end

    local prizes, nextState = wheel:roll({ state = state })
    print("Wheel landed on:", prizes[1].id)
    -- Grant the prize here, then commit the spin.
    state = nextState
    lastSpinDay = utcDay
end

local today = math.floor(os.time() / 86400)
trySpin(today)
trySpin(today) -- Already spun today.
trySpin(today + 1) -- Simulate coming back tomorrow.
```

Keep the day check on the server. The wheel animation can use the result the server already picked. For a wheel that survives a rejoin, [save the day and the drop table state together](./saving-progress.md).

## Knockout stock

Santa's Sack holds five tickets. Two award Candy Canes and the other three award one cosmetic each. Every opening knocks one ticket out of that player's sack. Open all five and you'll get every cosmetic.

```luau
local DropTable = require(game:GetService("ReplicatedStorage").Packages.DropTable)

local sack = DropTable.new()
    :add("Candy Canes", 1, { entryId = "candy-1", stock = 1, qty = { min = 10 } })
    :add("Candy Canes", 1, { entryId = "candy-2", stock = 1, qty = { min = 10 } })
    :add("Snowman Hat", 1, { stock = 1 })
    :add("Reindeer Antlers", 1, { stock = 1 })
    :add("Gingerbread Sled", 1, { stock = 1 })
    :build()

local state = sack:createState()
for box = 1, 5 do
    local gifts, nextState = sack:roll({ state = state })
    print("Box", box, gifts[1].id, gifts[1].qty)
    state = nextState
end

local gifts = sack:roll({ state = state })
print("The sack is empty:", #gifts == 0)

local nextSeason = sack:resetState(state)
print("First ticket's chance in a fresh sack:", sack:getPreview({ state = nextSeason })[1].chance)
```

Each ticket has the same weight and one unit of stock, so you draw uniformly from the tickets still in the sack. The two Candy Cane tickets share a reward ID and have different `entryId` values so their stock is tracked separately. Each consumes one ticket and awards ten Candy Canes.

For a five-box opening screen, you can use `sack:rollMany(5, { state = sack:createState(), merge = true })`. The two Candy Cane tickets combine into one reward of 20. Keep a separate sack state per player and reset it when the next event starts.

## Soft and hard pity

The Rift Mage starts at 2%. After four misses, the fifth reroll gets a 10 percentage point boost. Each miss after that adds another 10 points, until the tenth reroll guarantees the Rift Mage.

```luau
local DropTable = require(game:GetService("ReplicatedStorage").Packages.DropTable)

local classes = DropTable.new()
    :add("Guardian", 42)
    :add("Ranger", 30)
    :add("Alchemist", 18)
    :add("Spellblade", 8)
    :add("Rift Mage", 2, {
        pity = { softStart = 5, softStep = 0.10, hardAt = 10 },
    })
    :build()

local state = classes:createState()

for pull = 1, 10 do
    for _, entry in classes:getPreview({ state = state }) do
        if entry.kind == "item" and entry.id == "Rift Mage" then
            print(string.format("Pull %d: %.0f%% Rift Mage", pull, entry.chance * 100))
        end
    end

    local rewards, nextState = classes:roll({ state = state })
    local chosenClass = rewards[1].id
    print("Rolled:", chosenClass)
    state = nextState

    if chosenClass == "Rift Mage" then
        break
    end
end
```

If the player keeps missing, the Rift Mage is at 12% on pull 5, 22% on pull 6, and 100% on pull 10. Omit `softStep` if you'd like the package to space out the increases up to the guarantee.

### Pity rules

- A custom `curve(pull, baseChance)` overrides `softStep`. Return a chance from 0 to 1 and keep the function free of side effects. When multiple soft pity targets exceed the available probability, DropTable scales them together.
- When multiple guarantees become due on the same roll, the one with the lowest available base entry weight goes first, with ties in declaration order. A waiting guarantee goes before one that just became due. A row with zero stock stays out of the draw.

## Shared pity

The Ember Egg has two rare pets, Flame Pup and Moon Fox. They both belong to the `rarePets` pity group, so they share one counter. Hatching either pet resets it, even on an early hit. Set `hardAt` on one member to give the whole group a guarantee.

```luau
local DropTable = require(game:GetService("ReplicatedStorage").Packages.DropTable)

local emberEgg = DropTable.new()
    :add("Bunny", 90)
    :add("Flame Pup", 7, { pityGroup = "rarePets", pity = { hardAt = 3 } })
    :add("Moon Fox", 3, { pityGroup = "rarePets" })
    :build()

local function rareChance(state)
    local preview = emberEgg:getPreview({ state = state })
    return preview[2].chance + preview[3].chance
end

-- Force two common hatches so we can see the guarantee.
local _, twoMisses = emberEgg:rollMany(2, {
    state = emberEgg:createState(),
    rng = function() return 0 end,
})
print(string.format("Before the third hatch: %.0f%% rare", rareChance(twoMisses) * 100))

-- Try both possible rare hatches from the same starting state.
for _, draw in { 0, 0.75 } do
    local rewards, nextState = emberEgg:roll({
        state = twoMisses,
        rng = function() return draw end,
    })
    print(string.format("After hatching %s: %.0f%% rare", rewards[1].id, rareChance(nextState) * 100))
end
```

The rare chance starts at 10%. After two Bunny hatches, the third hatch is guaranteed to give a rare pet. On that guaranteed hatch, the two pets keep their relative weights, so Flame Pup has a 70% chance and Moon Fox has 30%. The demo tries each outcome separately and shows the next hatch returning to 10% in both cases. In your game, use your usual random stream and carry forward the state from the hatch you actually grant.

## Guaranteed drops at a milestone

Every zombie rolls its usual loot. On a player's 5,000th zombie kill, they also get a Zombie Head trophy. The trophy has weight `0`, so it can only drop when hard pity kicks in. `stock = 1` makes it a one-time reward.

```luau
local DropTable = require(game:GetService("ReplicatedStorage").Packages.DropTable)

local zombieLoot = DropTable.new()
    :add("Coins", 70, { qty = { min = 5, max = 15 } })
    :add("Rotten Cloth", 25)
    :add("Old Key", 5)
    :build()

local zombieTrophy = DropTable.new()
    :add("Zombie Head", 0, { pity = { hardAt = 5000 }, stock = 1 })
    :build()

local function rollZombieKill(trophyState)
    local rewards = zombieLoot:roll()
    local trophies, nextState = zombieTrophy:roll({ state = trophyState })
    for _, trophy in trophies do
        table.insert(rewards, trophy)
    end
    return rewards, nextState
end

-- Simulate kills for one player.
local state = zombieTrophy:createState()
for kill = 1, 5001 do
    local rewards, nextState = rollZombieKill(state)
    if kill >= 4999 then
        for _, reward in rewards do
            print(kill, reward.id, reward.qty)
        end
    end
    state = nextState
end
```

On kill 4,999, the player gets normal loot. On kill 5,000, they get normal loot **and** the Zombie Head. On kill 5,001, they're back to normal loot because the trophy's stock is spent. The two rolls keep the trophy independent of the zombie's everyday drop odds.

In your game's server kill handler, call `rollZombieKill` once for each credited zombie kill. Commit the returned trophy state after granting the rewards, including on kills that only grant normal loot. [Save that state per player](./saving-progress.md) so the milestone survives a rejoin.

## Nested drop tables

Old School RuneScape uses shared pools that many monsters can roll into. This example borrows that idea with its own monsters and odds. The Cave Rat and the Stone Warden have their own everyday loot, and either can send the player to the same gem pool. [Old School RuneScape Wiki's gem drop table](https://oldschool.runescape.wiki/w/Gem_drop_table)

```luau
local DropTable = require(game:GetService("ReplicatedStorage").Packages.DropTable)

local rareDrops = DropTable.new()
    :add("Uncut Sapphire", 40)
    :add("Uncut Emerald", 25)
    :add("Uncut Ruby", 15)
    :add("Uncut Diamond", 5)
    :addNothing(15)
    :build()

local caveRat = DropTable.new()
    :add("Coins", 65, { qty = { min = 4, max = 12 } })
    :add("Cave Moss", 33)
    :addTable("rare", rareDrops, 2)
    :build()

local stoneWarden = DropTable.new()
    :add("Coins", 60, { qty = { min = 30, max = 70 } })
    :add("Stone Shard", 32)
    :addTable("rare", rareDrops, 8)
    :build()

for monster, loot in { ["Cave Rat"] = caveRat, ["Stone Warden"] = stoneWarden } do
    local rewards = loot:roll()
    for _, reward in rewards do
        print(monster, "dropped", reward.qty, reward.id)
    end
end
```

The Stone Warden reaches the shared pool 8% of the time. The pool gives an Uncut Ruby 15% of the time, so the overall Ruby chance is `0.08 × 0.15 = 1.2%`. If the rare pool lands on its miss, the monster drops nothing on that roll. For a design with guaranteed normal loot plus a bonus, make the bonus a separate roll.
