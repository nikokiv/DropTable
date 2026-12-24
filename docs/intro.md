---
sidebar_position: 1
---

# Getting started

DropTable picks loot for Roblox games. Use it for a pet egg, a daily wheel, or anything that needs to hand out a random reward.

1. [Install DropTable](./installation.md) and run your first roll.
2. [Pick an example](./examples.md) close to what you're building.
3. [Save player progress](./saving-progress.md) when you add pity or stock.

## The basics

Build a drop table once and share it across players. Give each entry a weight. A reward with weight 20 is twice as likely as one with weight 10, all else being equal. Weights can add up to any positive total. A roll returns an array of rewards with an `id` and a `qty`. An explicit miss from `addNothing` returns an empty array.

Use the builder when the list lives in code. Use [`DropTable.fromData()`](./from-data.md) when the list lives in a config. Both create the same kind of drop table.

## When to keep state

A plain weighted table can roll on its own. Pity and stock need one state per player and drop table, including when those settings live in a subtable. Pass in the current state, then keep the new state after granting the rewards. A successful miss can still advance pity.

[Preview the next roll](./previews.md) with the player's current state to show their odds. Use a [seeded random stream](./seeded-rolls.md) when you want repeatable tests.

## Limits

A batch takes up to 10,000 root rolls. A call can expand to 100,000 rolls with subtables. Drop tables support up to 64 levels of nesting and previews support up to 100,000 rows.
