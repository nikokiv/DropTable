<p align="center">
  <img src="https://raw.githubusercontent.com/nikokiv/DropTable/f50572ce69e1551effcb87372fdac07ca568e942/.moonwave/static/logo.png" alt="DropTable" width="400" />
</p>

DropTable is a Luau library for building loot crates, enemy drops and gacha-style rewards in Roblox. Define weighted drops, then add hard or soft pity, per-player stock and shared nested pools as your game needs them. Preview the next draw using the same player progress and odds as a roll.

**[Documentation](https://nikokiv.github.io/DropTable/docs/intro/)** · **[Installation](https://nikokiv.github.io/DropTable/docs/installation)** · **[Examples](https://nikokiv.github.io/DropTable/docs/examples)** · **[API Reference](https://nikokiv.github.io/DropTable/api)**

## Install with Wally

Add this dependency to your game's `wally.toml`, then run `wally install`.

```toml
[dependencies]
DropTable = "nikokiv/droptable@1"
```

Map the generated `Packages` directory to `ReplicatedStorage.Packages` in Rojo, then run the example below in a server Script. See the [installation guide](https://nikokiv.github.io/DropTable/docs/installation) for the Rojo mapping, exported types, and Studio-only setup.

## Features

- **Weighted drops:** Give each reward a weight and an optional quantity range. Entries can also be "nothing", for drops that sometimes come up empty.
- **Nested tables:** Put one table inside another, such as a shared gem pool used by several chests.
- **Pity:** Make an entry or group due after a set number of eligible pulls. Add a soft-pity boost with fixed steps or your own curve.
- **Limited stock:** Cap how many times each player can get an entry or open a nested table.
- **Saveable progress:** Pity and stock live in an immutable state that you can serialize, store and restore.
- **Odds preview:** `getPreview()` returns next-draw row chances. Subtables report conditional first-child odds. See the [preview guide](https://nikokiv.github.io/DropTable/docs/guides/previews) for misses, nested outcomes, and multi-draw branches.
- **Bulk rolls:** `rollMany()` handles multi-pulls, carries progress between draws and can merge duplicate rewards.
- **Flexible setup:** Build tables in code with the builder, or load them from data with `fromData()`.
- **Reproducible rolls:** Pass a seeded random stream to replay results in tests or bug reports.

## Quick Example

```lua
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local DropTable = require(ReplicatedStorage.Packages.DropTable)

local crate = DropTable.new()
    :add("Coins", 75, { qty = { min = 50, max = 150 } })
    :add("Key", 20)
    :addNothing(5)
    :build()

for _, reward in crate:roll() do
    print(reward.id, reward.qty)
end
```

If you add pity or stock, pass the player's current state and store the second return value after applying the rewards. See [Save player progress](https://nikokiv.github.io/DropTable/docs/guides/saving-progress) for an inventory and persistence example.

## Contribute

Found a bug? A small drop table and the roll you expected help us reproduce it. If the issue depends on luck, include the seed and the calls you made. Docs fixes and new examples are welcome too. [Open an issue](https://github.com/nikokiv/DropTable/issues) or [send a pull request](https://github.com/nikokiv/DropTable/pulls).
