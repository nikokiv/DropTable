# Using DropTable

Build each loot table once and share it across players. Keep player progress and any seeded random stream separate for each player and loot table.

## Weighted rolls

```luau
local DropTable = require(path.To.Packages.DropTable)
local rng = DropTable.newRandom(42)

local chest = DropTable.new({
    { id = "Gold", weight = 95, value = 100 },
    { id = "Gem", weight = 5, value = 1 },
})

local reward = chest:roll(rng)
local batch = chest:rollBatch(10, rng)
```

Weights are relative. In this table, a roll has a 5% chance of giving a Gem. A weight of zero disables that reward. Omit the RNG for an automatically seeded roll, or reuse a seeded stream across rolls for replay.

## Hard and soft pity

```luau
local eggs = DropTable.new({
    { id = "Cat", weight = 90 },
    { id = "Dragon", weight = 10, pityEligible = true },
}, {
    id = "dragon-eggs",
    pity = DropTable.Pity.soft({ softStart = 3, hardLimit = 5 }),
})

local state = eggs:createState()
local preview = eggs:preview(state)
local reward = eggs:roll(state)
print(reward.pity.hit, reward.pity.wasHardPity)
```

After consecutive misses, the next-pull chances for this table are **10%, 10%, 40%, 70%, 100%**. The first boost applies on pull 3. Pull 5 is the hard guarantee. If several rewards are marked eligible, their relative weights decide which eligible reward is awarded.

Use `Pity.hard({ hardLimit = 5 })` for a flat chance before the guarantee. Set `baseChance = 0` on a hard policy when eligible rewards should only appear at the guarantee. The default resets progress on any eligible hit. Use `resetOnGuarantee = true` to keep progress after early hits, or `resetOnHit = false` to leave the guarantee active until you call `table:resetState(state)`.

A soft policy accepts a fixed `softStep` or a custom `curve(pull, baseChance)`. A step of `0.05` adds five percentage points per soft pull. A curve takes precedence over a step and may raise or lower the chance. Keep curves synchronous and free of side effects. Rolls, previews, and odds calculations can all evaluate them.

## Knockout

```luau
local bag = DropTable.new({
    { id = "Gold", tickets = 4 },
    { id = "Gem", tickets = 1 },
}, {
    id = "daily-bag",
    pity = DropTable.Pity.knockout({ pool = "Entries", autoRefill = false }),
})

local state = bag:createState()
local rewards, failure = bag:rollBatch(5, state)
if failure then
    print("Tickets available", failure.available)
end
```

Each draw removes one ticket. With `pool = "Entries"`, a reward without a `tickets` field gets one ticket. You can also pass an ordered array of IDs as `pool` and repeat an ID for multiple tickets. By default, the next draw from an empty pool refills it. With refill disabled, an oversized batch fails before removing any tickets. `preview(state)` reports current tickets, refill behavior, and whether a draw is available.

## Odds for a UI

- `getRates(state?)` returns the chance of each reward on the next pull. A chance of `0.05` means 5%.
- `getBatchRates(count, state?)` returns the chance that each reward appears at least once in the batch. These events can overlap, so the rows can sum to more than 100%.
- `preview(state?)` reports pity progress or knockout availability. Omit state from any of these calls for a fresh-player view.

Roll batches accept up to 10,000 draws. Pity batch odds accept up to 256 draws. A finite knockout batch that cannot proceed returns the available ticket count for both rolls and batch odds.

## Save progress and replay

Give the table a stable `id` in its options. Save a snapshot through your game's persistence layer, and keep each player's state on the server.

```luau
local rng = DropTable.newRandom(42)
local playerState = eggs:restoreState(savedSnapshot, rng)
local reward = eggs:roll(playerState, rng)
local nextSnapshot = eggs:snapshotState(playerState, rng)
```

Passing the RNG saves or restores the stream along with progress. The snapshot includes a schema version and table ID. Use the configured table to restore it before rolling. You can still import a legacy record containing `pulls` and optionally `remainingPool`; save a new snapshot after importing it. A live state created by another table instance must be transferred through a compatible snapshot.

When you change a knockout pool, restore keeps the order of surviving tickets, removes excess or deleted tickets, and appends new tickets. Consumed copies of an existing reward remain consumed for the current cycle. Use a new table ID for incompatible changes, such as replacing the pity mode, and migrate those saves in your application.

To replay a sequence, keep the same table configuration, entry and ticket order, RNG state, and package version. Configuration and sampler changes can change future seeded outcomes.
