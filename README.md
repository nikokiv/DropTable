# DropTable

DropTable is a Luau package for Roblox with weighted rewards, hard and soft pity, per-player stock, nested drop tables, and next-draw odds.

```luau
local DropTable = require(game:GetService("ReplicatedStorage").Packages.DropTable)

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

[Installation](https://nikokiv.github.io/DropTable/docs/installation) · [Examples](https://nikokiv.github.io/DropTable/docs/examples) · [API reference](https://nikokiv.github.io/DropTable/api/DropTable)

## Contribute

Found a bug? A small drop table and the roll you expected help us reproduce it. If the issue depends on luck, include the seed and the calls you made. Docs fixes and new examples are welcome too. [Open an issue](https://github.com/nikokiv/DropTable/issues) or [send a pull request](https://github.com/nikokiv/DropTable/pulls).

Clone the repo and use Rokit to install the development tools. Run the checks for the code or docs you changed.

```sh
rokit install
lune run tests/run.luau
lune run tests/package.luau
stylua --check src tests
selene src tests
npx --yes moonwave@1.4.2 build --out-dir build
```
