---
sidebar_position: 2
---

# Use subtables

A subtable is a built drop table that appears as one entry in a parent. Use it to put a group of rewards behind a single branch chance or reuse a reward pool across several parents.

## Add a child branch

```lua
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local DropTable = require(ReplicatedStorage.Packages.DropTable)

local gems = DropTable.new()
    :add("Ruby", 1)
    :add("Sapphire", 3)
    :build()

local chest = DropTable.new()
    :add("Coins", 90)
    :addTable("gems", gems, 10)
    :build()

local rewards = chest:roll()
```

Build the child before adding it. `"gems"` is a key that identifies the branch in its parent. It must be unique among the parent's entry keys. The branch weight participates in the parent's roll like an item weight. If selected, it draws from the child and returns the child's rewards in the same result array used for ordinary items.

Here the branch is picked 10% of the time, then a Ruby has a 25% chance inside it. With one child draw, that gives a 2.5% chance of a Ruby from the chest. A child miss can leave the whole parent roll empty.

## Draw more than once

Use the `qty` option to draw from a subtable multiple times whenever its branch is selected.

```lua
local chest = DropTable.new()
    :add("Coins", 90)
    :addTable("gems", gems, 10, { qty = { min = 2, max = 3 } })
    :build()
```

In this example, selecting the `gems` branch performs either two or three draws from the subtable.

Unlike item entries, `qty` on `addTable()` controls the **number of child draws**, not the quantity of a reward. Each child draw can produce its own reward quantity or result in a miss.

Keep in mind that a parent roll selects only one branch. In this example, the player receives either coins or rewards from the `gems` subtable, not both.

To grant guaranteed loot alongside a chance at bonus rewards, perform two separate rolls and combine their results. See [Monster drops](../examples/monster-drops.md) for an example.

## Reuse a child with state

Reuse the same built child object wherever you want the same loot definition. Each branch tracks child progress under its own key in the parent state, so reusing the child keeps its odds definition shared and its pity and stock separate. Pass [state for the root table](./player-state.md) whenever any descendant uses pity or stock.

Pity or stock on the parent branch counts selections of that branch. An exhausted child can still be entered. Selecting that branch uses one unit of parent stock if limited and resets its parent pity counter, even when the child grants nothing. Pity or stock on a child entry counts draws inside the child. With multi-draw branches, this can advance child progress more than once per parent draw. Inspect a branch and its next child draw using [Preview the odds](./previews.md).
