---
sidebar_position: 4
---

# Build from data

Use `DropTable.fromData()` when you'd rather keep your loot in a list of records. Put the list in a ModuleScript so a designer can tune weights without touching the code that grants rewards.

## Make a config

Create a ModuleScript named `TreasureChestConfig` next to your server Script.

```luau
return {
    { kind = "item", id = "Gold", weight = 70, options = { qty = { min = 1000, max = 2000 } } },
    { kind = "item", id = "Gold", weight = 15, options = { qty = { min = 5000, max = 10000 } } },
    {
        kind = "table",
        key = "bonus-gems",
        tableId = "gemPool",
        weight = 10,
        options = { qty = { min = 2, max = 3 } },
    },
    { kind = "nothing", weight = 5 },
}
```

- `item` gives the reward named by `id`. With `qty`, the roll picks a whole number between `min` and `max`, inclusive. If you leave out `max`, it awards exactly `min`.
- `table` draws from a child drop table. `key` identifies the row and its saved child progress. `tableId` tells DropTable which child to look up. Here, `qty` controls the number of child draws.
- `nothing` is a deliberate miss. It can still advance pity on other rows.

The `options` fields are the same ones you'd pass to `add` or `addTable`. Rows with the same reward ID can have different weights and quantities. Give each duplicate row with stock or pity a unique `entryId` so it keeps its own progress.

## Build it and roll

Build the child first, then pass it in a registry keyed by `tableId`. A config with only items and misses can leave the registry out.

```luau
local DropTable = require(game:GetService("ReplicatedStorage").Packages.DropTable)
local rows = require(script.Parent.TreasureChestConfig)

local gems = DropTable.new()
    :add("Ruby", 1)
    :add("Sapphire", 2)
    :build()

local chest = DropTable.fromData(rows, { gemPool = gems })

local rewards = chest:roll()
for _, reward in rewards do
    print(reward.id, reward.qty)
end
```

For strict Luau, you can annotate your list as `{ DropTable.RawEntry }` to get type checking and autocomplete for the row shapes. Both constructors validate the definition when you build it. A missing registry ID, invalid weight, or backwards quantity range raises an error at that point.

You can reuse a child in another row or parent. Each subtable key has its own progress within its parent's state.
