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

## Why DropTable?

Pet eggs, daily spins, class rerolls, and monster drops can all use the same rolling system. Give each feature its own rewards and rules, then use the same API to roll, preview the odds, and save player progress.

**Show players the odds they'll actually roll with.** Soft pity raises the chance as misses build up, hard pity can guarantee a reward, and knockout pools remove rewards as their stock runs out. `getPreview()` uses the same odds calculation as the roll, so it can show the chances for that player's next draw. [Preview guide](https://nikokiv.github.io/DropTable/docs/previews)

For paid random items, Roblox requires the actual numerical odds of all final outcomes before purchase, including when players spend currency they can buy with Robux. Use the preview to show current odds and account for any nested or repeated draws in the purchase. Your game also needs to enforce player eligibility through `PolicyService`. [Roblox's paid random items guidelines](https://create.roblox.com/docs/production/monetization/paid-random-items)

- **Reuse reward pools.** A cave rat and a boss can share a rare gem pool while keeping their own everyday loot.
- **Keep each player's progress separate.** Share one drop table across players and commit a player's new pity and stock after granting their reward.
- **Replay a roll when debugging.** A seeded random stream lets you reproduce a sequence with the same table and starting state.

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
