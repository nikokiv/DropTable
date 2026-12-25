---
sidebar_position: 2
---

# Installation

There are three ways to install DropTable.

## 1. Roblox Studio

1. Download `DropTable.rbxm` from the [latest release](https://github.com/nikokiv/DropTable/releases/latest).
2. In Studio, create a folder called `Packages` under `ReplicatedStorage`.
3. Right-click the folder, choose to insert from file, and select `DropTable.rbxm`.

## 2. Wally

Add DropTable to the `[dependencies]` section of your `wally.toml`. If your project doesn't have that file yet, run `wally init` first.

```toml
[dependencies]
DropTable = "nikokiv/droptable@1"
```

Run `wally install`, then make sure your Rojo project file maps the generated `Packages` folder to `ReplicatedStorage.Packages`.

## 3. Rojo without Wally

1. Download `DropTable.rbxm` from the [latest release](https://github.com/nikokiv/DropTable/releases/latest).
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

After installing, try [pet egg hatching](./examples/pet-egg-hatching.md) in a server Script.
