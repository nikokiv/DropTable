# DropTable

DropTable is a Luau loot-table package for Roblox. It supports weighted rewards, hard and soft pity, knockout pools, and odds for a single roll or a batch.

```luau
local DropTable = require(path.To.Packages.DropTable)

local chest = DropTable.new({
    { id = "Gold", weight = 95, value = 100 },
    { id = "Gem", weight = 5, value = 1 },
})

local reward = chest:roll()
print(reward.id, reward.value)
```

The Wally package is `nikokiv/droptable`. See the [usage guide](https://nikokiv.github.io/DropTable/docs/intro) for pity, knockout, saved progress, and odds.

### Development

```sh
rokit install
lune run tests/run.luau
lune run tests/package.luau
```
