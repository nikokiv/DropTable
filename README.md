# DropTable

DropTable is a Luau package for Roblox with weighted rewards, hard and soft pity, per-player stock, nested drop tables, and next-draw odds.

```luau
local DropTable = require(path.To.Packages.DropTable)

local chest = DropTable.new()
    :add("Gold", 70, { qty = { min = 1000, max = 2000 } })
    :add("Gold", 20, { qty = { min = 5000, max = 10000 } })
    :add("Gem", 5)
    :addNothing(5)
    :build()

for _, reward in chest:roll() do
    print(reward.id, reward.qty)
end
```

The Wally package is `nikokiv/droptable`. The usage guide covers building drop tables from data, keeping player state, and showing odds. [Usage guide](https://nikokiv.github.io/DropTable/docs/intro)

### Development

```sh
rokit install
lune run tests/run.luau
lune run tests/package.luau
npx --yes moonwave@1.4.2 build --out-dir build
```
