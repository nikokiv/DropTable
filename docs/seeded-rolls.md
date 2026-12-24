---
sidebar_position: 6
---

# Seeded rolls

A seed makes a run repeatable. It's handy when you're tuning a chest or trying to reproduce a bug. Start two streams with the same seed, then make the same calls on both.

```luau
local DropTable = require(game:GetService("ReplicatedStorage").Packages.DropTable)

local chest = DropTable.new()
    :add("Gold", 3)
    :add("Gem", 1)
    :build()

local first = chest:rollMany(5, { rng = DropTable.Prng.new(42) })
local replay = chest:rollMany(5, { rng = DropTable.Prng.new(42) })

for index, reward in first do
    assert(reward.id == replay[index].id)
    print(index, reward.id)
end
```

Create the stream once if you want a sequence that continues across separate calls. Creating a new stream with the same seed restarts it. For live rewards, leave out the seed or let DropTable choose its own random stream.

## Resume partway through a sequence

```luau
local rng = DropTable.Prng.new(42)
chest:rollMany(3, { rng = rng })

local checkpoint = rng:getState()
local expected = chest:roll({ rng = rng })

local resumed = DropTable.Prng.new(0)
resumed:setState(checkpoint)
local actual = chest:roll({ rng = resumed })
assert(actual[1].id == expected[1].id)
```

For a stateful drop table, also save its serialized state at the checkpoint. Replay uses the same definitions, entry order, package version, RNG state, and roll sequence. A roll can advance the RNG even if you discard the returned drop table state. You can save the RNG state before the roll and restore it if you need to replay that exact draw.

Already using Roblox's `Random`? Pass a callback to `rng`, such as `function() return random:NextNumber() end`. The callback must return a number in `[0, 1)`.
