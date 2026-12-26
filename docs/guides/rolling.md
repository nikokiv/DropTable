---
sidebar_position: 1
---

# Build and roll a table

Build a drop table once, then call it whenever your server needs a reward. A table built with `build()` is immutable and can be shared by every player.

## Set the weights

```lua
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local DropTable = require(ReplicatedStorage.Packages.DropTable)

local chest = DropTable.new()
    :add("Coins", 6, { qty = { min = 10, max = 20 } })
    :add("Gem", 2)
    :addNothing(2)
    :build()

for _, reward in chest:roll() do
    print(reward.id, reward.qty)
end
```

Use finite, nonnegative weights with a finite sum. On a plain table, divide a row's weight by the total to get its chance. Here, the total is 10, so Coins are 60%, Gem is 20%, and an empty result is 20%. Multiply every weight by the same positive factor and the odds stay the same. A zero-weight entry has no base chance, but [pity](./pity.md) can make it eligible.

`qty` sets how many units of an item a hit awards. It defaults to one. Set `min` by itself for a fixed quantity, or set both `min` and `max` for a uniformly chosen integer in that inclusive range. Quantity does not change how likely the item is to be selected.

A roll returns an array of `{ id, qty }` results. A plain table gives one result or an empty array. A [subtable](./subtables.md) can give several results from one parent roll. Tables with pity or stock also need [player state](./player-state.md).

## Roll a batch

Use `rollMany()` to perform multiple draws in a single call. This is useful when opening multiple chests, hatching several eggs, or offering a multi-roll feature.

By default, rewards are returned in draw order.

```lua
local rewards = chest:rollMany(5, { rng = DropTable.Prng.new(1) })
for _, reward in rewards do
    print(reward.id, reward.qty)
end

-- Coins 15
-- Coins 20
-- Gem 1
-- Coins 16
```

A miss contributes no reward row, and a subtable may contribute multiple rows. As a result, the number of returned rewards does not necessarily match the number of draws.

### Merge matching rewards

Pass `merge = true` to combine rewards with matching IDs into a single row with their total quantity.

```lua
local rewards = chest:rollMany(5, {
    rng = DropTable.Prng.new(1),
    merge = true,
})
for _, reward in rewards do
    print(reward.id, reward.qty)
end

-- Coins 51
-- Gem 1
```

Both snippets start a fresh stream from seed 1, so they roll the same sequence. One draw is a miss. The merged version totals quantities for each reward ID in order of first appearance. Use merging when granting inventory quantities, or keep the default behavior when displaying individual reward reveals. Use a fresh automatic seed for live gameplay.

## Roll with state

If your table uses stateful features such as pity or limited stock, pass the player's current state and retain the updated state after applying the rewards.

```lua
local rewards, nextState = chest:rollMany(5, {
    state = currentState,
    merge = true,
})
```

Each draw uses the updated progress from the previous draw in the same batch. Pity counters and remaining stock therefore carry forward between draws.

:::note Batch limits

`rollMany()` accepts between 0 and 10,000 root draws, with a maximum of 100,000 expanded draws when subtables are involved. Large pools with pity or stock can be more expensive because eligible weights are recalculated per draw. Measure large batches before running them in a request handler.

If a batch errors, its input progress can still be used. An injected RNG may already have advanced. For a deterministic retry, restore a [checkpoint of the RNG](./seeded-rolls.md#resume-partway-through-a-sequence) as well.

:::

See [Pet egg hatching](../examples/pet-egg-hatching.md) for a practical example of batch rolling with a single-player purchase.
