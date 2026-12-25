<p align="center">
  <img src="https://raw.githubusercontent.com/nikokiv/DropTable/f50572ce69e1551effcb87372fdac07ca568e942/.moonwave/static/logo.png" alt="DropTable" width="400" />
</p>

DropTable is a Luau library for building loot crates, enemy drops and gacha-style rewards in Roblox. Define weighted drops, then add hard or soft pity, per-player stock and shared nested pools as your game needs them. The odds you preview use the same math as the roll, so what you show players matches what they get.

**[Documentation](https://nikokiv.github.io/DropTable/docs/intro/)** · **[Installation](https://nikokiv.github.io/DropTable/docs/installation)** · **[Examples](https://nikokiv.github.io/DropTable/docs/examples)** · **[API Reference](https://nikokiv.github.io/DropTable/api)**

## Features

- **Weighted drops:** Give each reward a weight and an optional quantity range. Entries can also be "nothing", for drops that sometimes come up empty.
- **Nested tables:** Put one table inside another, such as a shared gem pool used by several chests.
- **Pity:** Guarantee a reward by a set pull. Optionally raise its odds on the way there, with fixed steps or your own curve, or share one counter across several entries.
- **Limited stock:** Cap how many times each player can get an entry or open a nested table.
- **Saveable progress:** Pity and stock live in an immutable state that you can serialize, store and restore.
- **Odds preview:** `getPreview()` returns the next-draw chances for a new or existing player, ready to display in your UI.
- **Bulk rolls:** `rollMany()` handles multi-pulls, carries progress between draws and can merge duplicate rewards.
- **Flexible setup:** Build tables in code with the builder, or load them from data with `fromData()`.
- **Reproducible rolls:** Pass a seeded random stream to replay results in tests or bug reports.

Ready to try it? See the [examples](https://nikokiv.github.io/DropTable/docs/examples) for ways to use DropTable in your game.

## Quick Example

```lua
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local DropTable = require(ReplicatedStorage.Packages.DropTable)

local crate = DropTable.new()
    :add("Coins", 75, { qty = { min = 50, max = 150 } })
    :add("Key", 20)
    :add("Jackpot", 5, { pity = { softStart = 10, hardAt = 20 } })
    :build()

local state = crate:createState()
local rewards, nextState = crate:roll({ state = state })
```

## Contribute

Found a bug? A small drop table and the roll you expected help us reproduce it. If the issue depends on luck, include the seed and the calls you made. Docs fixes and new examples are welcome too. [Open an issue](https://github.com/nikokiv/DropTable/issues) or [send a pull request](https://github.com/nikokiv/DropTable/pulls).
