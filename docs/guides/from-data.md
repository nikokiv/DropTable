---
sidebar_position: 7
---

# Build from data

Use `DropTable.fromData()` when you'd rather keep your loot in a list of records. Put the list in a ModuleScript so a designer can tune weights without touching the code that grants rewards.

## Make a config

Create a ModuleScript named `TreasureChestConfig` next to your server Script.

```lua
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

```lua
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local DropTable = require(ReplicatedStorage.Packages.DropTable)
local treasureChestConfig = require(script.Parent.TreasureChestConfig)

local gems = DropTable.new()
    :add("Ruby", 1)
    :add("Sapphire", 2)
    :build()

local chest = DropTable.fromData(treasureChestConfig, { gemPool = gems })

local rewards = chest:roll()
for _, reward in rewards do
    print(reward.id, reward.qty)
end
```

For strict Luau, you can annotate your list as `{ DropTable.RawEntry }` to get type checking and autocomplete for the row shapes. If you installed with Wally, follow the [exported types setup](../installation.md#exported-types). Both constructors validate the definition when you build it. A missing registry ID, invalid weight, or backwards quantity range raises an error at that point.

Keep the records in a dense array so declaration order is preserved. The registry contains built tables, so you can compile child configs first and reuse their results across several parent configs. See [Use subtables](./subtables.md) for how keys affect nested progress.

Compile your configs once on server start. If you plan to update definitions over time, keep the same IDs for rewards and keys for progress you want a saved record to retain. [Save player progress](./saving-progress.md)
