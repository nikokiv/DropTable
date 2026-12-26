---
sidebar_position: 2
---

# Installation

## Wally and Rojo

Add DropTable to the `[dependencies]` section of your `wally.toml`. If your project doesn't have that file yet, run `wally init` first.

```toml
[dependencies]
DropTable = "nikokiv/droptable@1"
```

Run `wally install`. Under `tree` in your game's `default.project.json`, map the generated directory as shown below. Merge this into any existing `ReplicatedStorage` mapping.

```json
{
  "ReplicatedStorage": {
    "$className": "ReplicatedStorage",
    "Packages": { "$path": "Packages" }
  }
}
```

Sync your game with Rojo. In a Script under `ServerScriptService`, try:

```lua
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local DropTable = require(ReplicatedStorage.Packages.DropTable)

local chest = DropTable.new():add("Coins", 1):build()
print(chest:roll()[1].id) -- Coins
```

### Exported types

For annotations such as `DropTable.RawEntry` in a Wally consumer, install [wally-package-types](https://github.com/JohnnyMorganz/wally-package-types) and run these commands after `wally install`. The tool adds the type exports to Wally's generated modules.

```sh
rojo sourcemap default.project.json --output sourcemap.json
wally-package-types --sourcemap sourcemap.json Packages/
```

## Roblox Studio without Rojo

1. Get `DropTable.rbxm` from the [release assets](https://github.com/nikokiv/DropTable/releases) if available, or [build it from source](#build-from-source).
2. Create a folder called `Packages` under `ReplicatedStorage`.
3. Right-click the folder, choose to insert from file, and select `DropTable.rbxm`.
4. Run the server Script above to check the installation.

## Rojo without Wally

1. Get `DropTable.rbxm` from the [release assets](https://github.com/nikokiv/DropTable/releases) if available, or [build it from source](#build-from-source).
2. Put it in a `vendor` folder in your project.
3. In your Rojo project file, add `DropTable` under `ReplicatedStorage.Packages`:

```json
"ReplicatedStorage": {
  "Packages": {
    "$className": "Folder",
    "DropTable": { "$path": "vendor/DropTable.rbxm" }
  }
}
```

---

## Build from source

This is for contributors, or anyone who wants to build the model themselves. You'll need [Rokit](https://github.com/rojo-rbx/rokit), which installs the Rojo version the project uses.

```sh
git clone https://github.com/nikokiv/DropTable.git
cd DropTable
rokit install
rojo build -o DropTable.rbxm
```

After installing, follow the [pet egg hatching walkthrough](./examples/pet-egg-hatching.md) to build a working shop with saved balances and a hatch UI. Keep live reward rolls and player progress on the server.
