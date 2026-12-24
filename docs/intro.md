# Using DropTable

Build each drop table once and share it across players. Keep one state per player and drop table when you use pity or stock.

## Weighted rewards and duplicate IDs

```luau
local DropTable = require(path.To.Packages.DropTable)

local chest = DropTable.new()
    :add("Gold", 70, { qty = { min = 1000, max = 2000 } })
    :add("Gold", 20, { qty = { min = 5000, max = 10000 } })
    :add("Gem", 5)
    :addNothing(5)
    :build()

local rewards = chest:roll()
local merged = chest:rollMany(10, { merge = true })
```

Weights are relative. This chest has a 70% chance of selecting the small Gold drop and a 20% chance of selecting the large Gold drop. The 5% miss yields an empty array. Each reward has an `id` and a `qty`. Quantities are sampled uniformly from the inclusive bounds. Omit `max` for a fixed quantity or omit `qty` for one unit.

Each row with the same reward ID is rolled independently. `merge = true` combines rewards with the same ID in first-hit order. If a duplicated reward has any rows with pity or stock, give each of those rows a unique `entryId` so its progress can be restored after reordering.

## Build from data and nest drop tables

```luau
local gemPool = DropTable.new():add("Ruby", 1):add("Sapphire", 2):build()

local chest = DropTable.fromData({
    { kind = "item", id = "Gold", weight = 70, options = { qty = { min = 1000 } } },
    {
        kind = "table",
        key = "bonus-gems",
        tableId = "gems",
        weight = 25,
        options = { qty = { min = 2, max = 3 } },
    },
    { kind = "nothing", weight = 5 },
}, { gems = gemPool })
```

For `kind = "table"`, `tableId` looks up a built drop table in the registry. `key` identifies the entry and any saved child progress within this parent. In the builder, the same row is `builder:addTable("bonus-gems", gemPool, 25, { qty = { min = 2, max = 3 } })`.

When the bonus is selected, the parent rolls the child two or three times and returns the child rewards in draw order. Each call sees the progress from the previous child draw. Two parent entries can use the same child definition with independent progress under their respective keys.

## Pity and stock

```luau
local eggs = DropTable.new()
    :add("Cat", 90)
    :add("Dragon", 7, {
        pityGroup = "rare",
        pity = { softStart = 3, softStep = 0.15, hardAt = 5 },
    })
    :add("Phoenix", 3, { pityGroup = "rare", stock = 2 })
    :build()
```

The rare group starts at 10% while both members are available. The first soft boost is on pull 3. A step of `0.15` adds 15 percentage points per soft pull. With `softStart` and no `softStep`, the chance ramps in equal steps toward `hardAt`. For hard pity alone, supply just `hardAt`. A custom `curve(pull, baseChance)` takes precedence over the step and its result is clamped to the range 0 through 1. Use a synchronous, side-effect-free curve so previews and rolls agree.

A group has one counter and one config. Supply the config on any member, or repeat the same config on its members. A hit on any member resets the shared counter. Without a group, pity belongs to one row. When a group hits, its eligible members are weighted relative to each other. Ordinary rows share the probability left over after soft pity targets. If several targets exceed the available probability, the targets are normalized together.

On the hard pull, the package chooses the due entry or group with the lowest available base entry weight. Ties follow declaration order. A guarantee waiting from a previous pull takes priority over one that just became due. A depleted row is ineligible even on a hard pull. An available zero-weight pity row can still be selected through pity. If there is no weighted outcome and pity is still eligible, the empty roll counts as a miss for those counters.

Stock is per player state. Selecting a row consumes one unit of stock, regardless of the reward quantity or number of child draws. When all rows are exhausted, the roll returns no rewards and the same state.

## Commit and save player progress

Store the serialized record for the matching player and drop table in your game's persistence layer.

```luau
local function openEggs(player, savedProgress, grantRewards)
    local state = eggs:restoreState(savedProgress)
    local rewards, nextState = eggs:roll({ state = state })

    if #rewards == 0 or grantRewards(player, rewards) then
        return eggs:serializeState(nextState)
    end

    -- Keep the previous progress if the grant fails.
    return savedProgress
end
```

Call `createState()` if you want to start fresh. A roll or batch requires state if any entry or nested entry uses stock or pity. Keep the returned state when the roll succeeds, including an ordinary miss that advances pity. Use `resetState(state)` to get a fresh state for the same drop table.

The save has a schema version. Restore keeps counters for matching entry, pity group, and subtable keys. It drops progress for removed keys and starts new keys fresh. The reward ID is the default key for a stateful item. If you change an ID with an explicit `entryId`, that entry keeps its progress. Missing data and invalid counter values start fresh. An unsupported schema version raises an error.

## Random streams and previews

```luau
local rng = DropTable.Prng.new(42)
local state = eggs:createState()
local rows = eggs:getPreview({ state = state })
local rewards, nextState = eggs:roll({ state = state, rng = rng })
```

Omit `rng` to use an automatically seeded stream. You can also pass a callback returning a number in `[0, 1)`, such as `function() return random:NextNumber() end` with a Roblox `Random` instance. Discarding the returned drop table state leaves the supplied random stream advanced. Use `Prng:getState()` and `Prng:setState()` separately when replaying a seeded stream.

Preview rows appear in declaration order and `chance` is a fraction from 0 to 1. Omit state for fresh-player odds. A subtable's `chance` describes selecting that branch. Its `children` describe the next child draw conditional on entering the branch. For example, a 25% branch with a 40% child gives that child a 10% chance on the branch's first draw. Repeated child draws can change the odds as progress advances. An exhausted drop table reports zero chance on every row.

A batch accepts 0 through 10,000 root draws. One call can expand to at most 100,000 draws with subtables. A definition can be at most 64 levels deep and a preview can contain at most 100,000 rows.
