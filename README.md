<p align="center">
  <img src="https://raw.githubusercontent.com/nikokiv/DropTable/f50572ce69e1551effcb87372fdac07ca568e942/.moonwave/static/logo.png" alt="DropTable" width="400" />
</p>

DropTable is a Luau package for Roblox with weighted rewards, hard and soft pity, per-player stock, nested drop tables, and next-draw odds.

**[Documentation](https://nikokiv.github.io/DropTable/docs/intro/)** · **[Installation](https://nikokiv.github.io/DropTable/docs/installation)** · **[Examples](https://nikokiv.github.io/DropTable/docs/examples)** · **[API Reference](https://nikokiv.github.io/DropTable/api)**

## Features

- **Weighted & nested pools:** Build tables fluently or from data, and nest shared pools across multiple chests or enemies.
- **Hard, soft & shared pity:** Guarantee drops after N misses, ramp odds smoothly during soft pity, or share pity counters across rare groups.
- **Per-player knockout stock:** Track limited-stock pools per player with immutable, serializable state (`createState`, `serializeState`, `restoreState`).
- **Accurate next-draw odds:** `getPreview()` uses the exact same math as `roll()`, ready for Roblox's paid random items UI disclosures.
- **Deterministic replay:** Inject a seeded `Prng` stream to reproduce any roll sequence in tests or bug reports.

## Quick Example

```luau
local DropTable = require(game:GetService("ReplicatedStorage").Packages.DropTable)

local crate = DropTable.new()
    :add("Coins", 75, { qty = { min = 50, max = 150 } })
    :add("Key", 20)
    :add("Jackpot", 5, { pity = { softStart = 10, hardAt = 20 } })
    :build()

local state = crate:createState()
local rewards, nextState = crate:roll({ state = state })
```

See the [Installation guide](https://github.io) for Wally and Rojo/Studio setup.

## Contribute

Found a bug? A small drop table and the roll you expected help us reproduce it. If the issue depends on luck, include the seed and the calls you made. Docs fixes and new examples are welcome too. [Open an issue](https://github.com/nikokiv/DropTable/issues) or [send a pull request](https://github.com/nikokiv/DropTable/pulls).

Clone the repo and use Rokit to install the development tools. Run the checks for the code or docs you changed.
