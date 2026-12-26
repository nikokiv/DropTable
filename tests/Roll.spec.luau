--!strict

local DropTable = require("@src")
local Test = require("./Test")

return function(test: Test.Case)
	test("stateful rolls need state and consume stock only in the returned state", function()
		local loot = DropTable.new():add("Gold", 1, { qty = { min = 1000 }, stock = 1 }):build()
		local state: DropTable.DropTableState = loot:createState()
		Test.expectError("State is required", function()
			loot:roll()
		end)
		local results, nextState = loot:roll({ state = state })
		Test.equal(results[1].id, "Gold")
		Test.equal(results[1].qty, 1000)
		Test.equal(state.spent.Gold, nil)
		Test.equal(nextState.spent.Gold, 1)
		assert(table.isfrozen(nextState.spent), "expected immutable progress")
		local depleted, unchanged = loot:rollMany(2, { state = nextState })
		Test.equal(#depleted, 0)
		Test.equal(unchanged, nextState)
		local retry = loot:roll({ state = state })
		Test.equal(retry[1].qty, 1000)
		local reset = loot:resetState(nextState)
		Test.equal(reset.spent.Gold, nil)
		Test.equal(nextState.spent.Gold, 1)
	end)

	test("pending hard pities get their turns and stock takes precedence", function()
		local loot = DropTable.new()
			:add("Rare", 1, { pity = { hardAt = 1 } })
			:add("Common", 2, { pity = { hardAt = 1 } })
			:add("Rare2", 1, { pity = { hardAt = 1 } })
			:add("Depleted", 0, { pity = { hardAt = 1 }, stock = 0 })
			:build()
		local results = loot:rollMany(4, { state = loot:createState() })
		Test.equalArray(
			{ results[1].id, results[2].id, results[3].id, results[4].id },
			{ "Rare", "Rare2", "Common", "Rare" }
		)
	end)

	test("hard pity can select an exhausted child and spend parent stock", function()
		local child = DropTable.new():add("Gem", 1, { stock = 1 }):build()
		local loot =
			DropTable.new():add("Coins", 1):addTable("gems", child, 1, { stock = 2, pity = { hardAt = 2 } }):build()
		local first, depleted = loot:roll({
			state = loot:createState(),
			rng = function()
				return 0.75
			end,
		})
		Test.equal(first[1].id, "Gem")
		local _, due = loot:roll({
			state = depleted,
			rng = function()
				return 0
			end,
		})
		Test.equal(due.pity["entry:gems"], 1)
		local branch = loot:getPreview({ state = due })[2]
		assert(branch.kind == "table", "expected to preview the gems branch")
		Test.equal(branch.chance, 1)
		Test.equal(branch.children[1].chance, 0)
		local rewards, progress = loot:roll({ state = due })
		Test.equal(#rewards, 0)
		Test.equal(progress.spent.gems, 2)
		Test.equal(progress.pity["entry:gems"], nil)
		Test.equal(loot:getPreview({ state = progress })[2].chance, 0)
	end)

	test("any natural member hit resets shared pity", function()
		local loot = DropTable.new()
			:addNothing(2)
			:add("A", 1, { pityGroup = "rare", pity = { hardAt = 3 } })
			:add("B", 1, { pityGroup = "rare" })
			:build()
		local misses, missed = loot:roll({
			state = loot:createState(),
			rng = function()
				return 0
			end,
		})
		Test.equal(#misses, 0)
		Test.equal(missed.pity["group:rare"], 1)
		local hits, hit = loot:roll({
			state = missed,
			rng = function()
				return 0.4
			end,
		})
		Test.equal(hits[1].id, "A")
		Test.equal(hit.pity["group:rare"], nil)
	end)

	test(
		"nested quantities run sequential child rolls and repeated child definitions have independent state",
		function()
			local child = DropTable.new():add("Gold", 1, { stock = 2, qty = { min = 50 } }):build()
			local loot = DropTable.new()
				:addTable("first", child, 1, { qty = { min = 3 }, stock = 1, pity = { hardAt = 1 } })
				:addTable("second", child, 1, { qty = { min = 2 }, stock = 1, pity = { hardAt = 1 } })
				:build()
			local state = loot:createState()
			local items, nextState = loot:rollMany(3, { state = state, merge = true })
			Test.equal(#items, 1)
			Test.equal(items[1].qty, 200)
			Test.equal(nextState.nested.first.spent.Gold, 2)
			Test.equal(nextState.nested.second.spent.Gold, 2)
			Test.equal(state.nested.first, nil)
			local reordered = DropTable.new()
				:addTable("second", child, 1, { stock = 2 })
				:addTable("first", child, 1, { stock = 1 })
				:build()
			local restored = reordered:restoreState(loot:serializeState(nextState))
			Test.equal(restored.nested.first.spent.Gold, 2)
			Test.equal(restored.nested.second.spent.Gold, 2)
			Test.equal(restored.spent.second, 1)
			Test.expectError("State is required", function()
				DropTable.new():addTable("child", child, 1):build():roll()
			end)
		end
	)

	test("data saves follow duplicate entry IDs across order changes and ignore removed rows", function()
		local loot = DropTable.new()
			:add("Gold", 1, { stock = 1, entryId = "small", qty = { min = 1000 } })
			:add("Gold", 1, { stock = 1, entryId = "big", qty = { min = 5000 } })
			:build()
		local _, spent = loot:roll({
			state = loot:createState(),
			rng = function()
				return 0
			end,
		})
		local save = loot:serializeState(spent)
		local reordered = DropTable.new()
			:add("Gold", 1, { stock = 1, entryId = "big", qty = { min = 5000 } })
			:add("Gold", 1, { stock = 1, entryId = "small", qty = { min = 1000 } })
			:build()
		local results = reordered:rollMany(3, { state = reordered:restoreState(save) })
		Test.equal(#results, 1)
		Test.equal(results[1].qty, 5000)
		save.state.spent.small = 99
		Test.equal(spent.spent.small, 1)
		local replaced = DropTable.new():add("Silver", 1, { stock = 1 }):build()
		Test.equal(replaced:restoreState(save).spent.small, nil)
		Test.expectError("State belongs to another", function()
			reordered:roll({ state = spent })
		end)
	end)

	test("restore accepts missing and malformed progress and rejects unknown schema versions", function()
		local loot = DropTable.new():add("Gold", 1, { stock = 2, pity = { hardAt = 2 } }):build()
		local fresh = loot:restoreState(false)
		local bad = loot:restoreState({ schemaVersion = 1, state = { pity = false, spent = { Gold = math.huge } } })
		Test.equal(bad.spent.Gold, fresh.spent.Gold)
		Test.equal(bad.pity["entry:Gold"], fresh.pity["entry:Gold"])
		Test.expectError("Unsupported DropTable state schema version", function()
			loot:restoreState({ schemaVersion = 999 })
		end)
	end)

	test("nested pity survives a save and restore into rebuilt and reordered tables", function()
		local child =
			DropTable.new():addNothing(3):add("Gem", 1, { pity = { hardAt = 2 }, stock = 1, entryId = "rare" }):build()
		local loot = DropTable.new():addTable("gems", child, 1):addNothing(0):build()
		local first, progress = loot:roll({
			state = loot:createState(),
			rng = function()
				return 0
			end,
		})
		Test.equal(#first, 0)

		local rebuiltChild = DropTable.new()
			:add("RenamedGem", 1, { pity = { hardAt = 2 }, stock = 1, entryId = "rare" })
			:addNothing(3)
			:build()
		local rebuilt = DropTable.new():addNothing(0):addTable("gems", rebuiltChild, 1):build()
		local restored = rebuilt:restoreState(loot:serializeState(progress))
		local rewards, nextState = rebuilt:roll({
			state = restored,
			rng = function()
				error("restored hard pity should force the only reward")
			end,
		})
		Test.equal(rewards[1].id, "RenamedGem")
		Test.equal(nextState.nested.gems.spent.rare, 1)
		Test.equal(nextState.nested.gems.pity["entry:rare"], nil)
	end)

	test("batch merging combines duplicate IDs and preserves first-hit order", function()
		local loot = DropTable.new()
			:add("Gold", 1, { qty = { min = 1000 } })
			:add("Gem", 1)
			:add("Gold", 1, { qty = { min = 5000 } })
			:build()
		local draws = { 0.9, 0.4, 0 }
		local i = 0
		local items = loot:rollMany(3, {
			merge = true,
			rng = function()
				i += 1
				return draws[i]
			end,
		})
		Test.equal(#items, 2)
		Test.equal(items[1].id, "Gold")
		Test.equal(items[1].qty, 6000)
		Test.equal(items[2].id, "Gem")
	end)

	test("a seeded batch matches sequential draws through nested pity and stock", function()
		local child = DropTable.new()
			:addNothing(3)
			:add("Gem", 1, {
				qty = { min = 1, max = 3 },
				stock = 2,
				pity = { hardAt = 3, softStart = 2 },
			})
			:build()
		local loot = DropTable.new()
			:add("Coins", 3, { qty = { min = 5, max = 10 } })
			:addTable("gems", child, 1, { qty = { min = 2 }, stock = 3, pity = { hardAt = 2 } })
			:build()
		local batchRng = DropTable.Prng.new(42)
		local sequentialRng = DropTable.Prng.new(42)
		local state = loot:createState()
		local batch, batchState = loot:rollMany(8, { state = state, rng = batchRng })
		local index = 0
		for _ = 1, 8 do
			local rewards, nextState = loot:roll({ state = state, rng = sequentialRng })
			state = nextState
			for _, reward in rewards do
				index += 1
				Test.equal(batch[index].id, reward.id)
				Test.equal(batch[index].qty, reward.qty)
			end
		end
		Test.equal(index, #batch)
		Test.equal(batchState.spent.gems, 3)
		Test.equal(batchState.spent.gems, state.spent.gems)
		Test.equal(batchState.nested.gems.spent.Gem, 2)
		Test.equal(batchState.nested.gems.spent.Gem, state.nested.gems.spent.Gem)
		Test.equalArray(batchRng:getState(), sequentialRng:getState())
	end)

	test("failed expanded and merged batches preserve progress but may advance the RNG", function()
		local child = DropTable.new():add("Gold", 1, { qty = { min = 1, max = 2 } }):build()
		local branch = DropTable.new():addTable("gold", child, 1, { qty = { min = 10000 }, stock = 10 }):build()
		local large = DropTable.new():add("Gold", 1, { qty = { min = 2 ^ 52, max = 2 ^ 52 + 1 }, stock = 2 }):build()
		for _, fixture in
			{
				{ pool = branch, count = 10, message = "expanded draws" },
				{ pool = large, count = 2, message = "safe integer limit" },
			}
		do
			local state = fixture.pool:createState()
			local rng = DropTable.Prng.new(42)
			local checkpoint = rng:getState()
			Test.expectError(fixture.message, function()
				fixture.pool:rollMany(fixture.count, { state = state, rng = rng, merge = true })
			end)
			Test.equal(state.spent.Gold, nil)
			Test.equal(state.spent.gold, nil)
			Test.equal(state.nested.gold, nil)
			assert(rng:getState()[1] ~= checkpoint[1], "expected the injected RNG to advance")
			rng:setState(checkpoint)
			Test.equal(fixture.pool:roll({ state = state, rng = rng })[1].id, "Gold")
		end
	end)

	test("a failed batch leaves the input state valid for a retry", function()
		local loot = DropTable.new():add("Gold", 1, { qty = { min = 1, max = 2 }, stock = 2 }):build()
		local state = loot:createState()
		local calls = 0
		Test.expectError("RNG callback must return", function()
			loot:rollMany(2, {
				state = state,
				rng = function()
					calls += 1
					return if calls == 1 then 0 else 1
				end,
			})
		end)
		Test.equal(calls, 2)
		Test.equal(state.spent.Gold, nil)
		local results, spent = loot:rollMany(2, {
			state = state,
			merge = true,
			rng = function()
				return 0
			end,
		})
		Test.equal(results[1].qty, 2)
		Test.equal(spent.spent.Gold, 2)
	end)

	test("a zero-weight entry can be awarded by hard pity after an implicit miss", function()
		local loot = DropTable.new():add("Rare", 0, { pity = { hardAt = 2 }, stock = 1 }):build()
		local results, nextState = loot:rollMany(3, {
			state = loot:createState(),
			rng = function()
				error("deterministic draws should not advance the RNG")
			end,
		})
		Test.equal(#results, 1)
		Test.equal(results[1].id, "Rare")
		Test.equal(nextState.spent.Rare, 1)
	end)

	test("both RNG modes sample inclusive quantities and reject invalid callbacks", function()
		local loot = DropTable.new():add("Gold", 1, { qty = { min = 1000, max = 2000 } }):build()
		local low = loot:roll({
			rng = function()
				return 0
			end,
		})
		local high = loot:roll({
			rng = function()
				return 1 - 2 ^ -53
			end,
		})
		Test.equal(low[1].qty, 1000)
		Test.equal(high[1].qty, 2000)
		local first = loot:roll({ rng = DropTable.Prng.new(42) })
		local replay = loot:roll({ rng = DropTable.Prng.new(42) })
		Test.equal(first[1].qty, replay[1].qty)
		Test.expectError("RNG callback must return", function()
			loot:roll({
				rng = function()
					return 0 / 0
				end,
			})
		end)
		Test.expectError("batch count", function()
			loot:rollMany(1.5)
		end)
	end)
end
