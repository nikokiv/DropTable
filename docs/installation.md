---
sidebar_position: 2
---

# Installation

## Install from source

Clone the repository and build a Roblox model. Rokit installs the version of Rojo used by the project. If you already have Rojo, you can go straight to the build command. [Roblox guide to Rojo and Rokit](https://create.roblox.com/docs/projects/rojo)

```sh
git clone https://github.com/nikokiv/DropTable.git
cd DropTable
rokit install
rojo build -o DropTable.rbxm
```

In Studio, create a folder called `Packages` under `ReplicatedStorage`. Import `DropTable.rbxm` into that folder. Explorer should show a `DropTable` ModuleScript with its helper modules as children. Keep them together.

If your game already syncs with Rojo, you can instead copy the repo's `src` directory into your game as `vendor/DropTable`. Map `ReplicatedStorage.Packages.DropTable` to `{ "$path": "vendor/DropTable" }` in your Rojo project file. Rojo turns `init.luau` into the root ModuleScript.

## Install with Wally once published

The package name is `nikokiv/droptable`. Use the source install while the package is awaiting its public Wally release.

Once it's available, add this line to your game's existing `[dependencies]` section in `wally.toml`. Run `wally init` in your game project first if you need a manifest.

```toml
[dependencies]
DropTable = "nikokiv/droptable@1.0.0"
```

Run `wally install`, then map the generated `Packages` folder to `ReplicatedStorage.Packages` in your Rojo project. [Roblox guide to package managers](https://create.roblox.com/docs/projects/external-tools#package-managers)

## Try a roll

Put this in a server Script or run it from the Studio command bar in a test session.

```luau
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local DropTable = require(ReplicatedStorage.Packages.DropTable)

local chest = DropTable.new()
    :add("Gold", 90, { qty = { min = 100 } })
    :add("Gem", 10)
    :build()

for _, reward in chest:roll() do
    print(reward.id, reward.qty)
end
```

You should see either `Gold 100` or `Gem 1` in Output. Ready for something fluffier? Try the [pet egg](./examples.md#weighted-drops-and-batch-rolls).
