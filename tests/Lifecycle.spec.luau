--!strict

local DropTable = require("@src")
local Test = require("./Test")
local serde = require("@lune/serde")

local Pity = DropTable.Pity
local equal = Test.equal
local equalArray = Test.equalArray
local expectError = Test.expectError

return function(test: Test.Case)
	test("snapshots resume a seeded knockout stream across refills", function()
		local entries = { { id = "A", tickets = 2 }, { id = "B" } }
		local options = { id = "chest", pity = Pity.knockout({ pool = "Entries", autoRefill = true }) }
		local first = DropTable.new(entries, options)
		local second = DropTable.new(entries, options)
		local progress = first:createState()
		local rng = DropTable.newRandom(84)
		local prefix = first:rollBatch(2, progress, rng)
		equal(#prefix, 2)
		local saved = first:snapshotState(progress, rng)
		local nextRng = DropTable.newRandom(0)
		local restored = second:restoreState(serde.decode("json", serde.encode("json", saved)), nextRng)
		local expected = first:rollBatch(8, progress, rng)
		local actual = second:rollBatch(8, restored, nextRng)
		for i, reward in actual do
			equal(reward.id, expected[i].id)
			equal(reward.knockout.refilled, expected[i].knockout.refilled)
		end
		equalArray(nextRng:getState(), rng:getState())
		equal(saved.state.pulls, 2)
		equal(#assert(saved.state.remainingPool, "expected saved tickets"), 1)
	end)

	test("snapshot migration preserves consumed copies and applies added and removed tickets", function()
		local previous = DropTable.new(
			{ { id = "A", tickets = 3 }, { id = "Removed" }, { id = "B", tickets = 2 } },
			{ id = "shop", pity = Pity.knockout({ pool = "Entries", autoRefill = false }) }
		)
		local state = previous:restoreState({ pulls = 2, remainingPool = { "B", "Removed", "A", "A" } })
		local saved = previous:snapshotState(state)
		local current = DropTable.new(
			{ { id = "A", tickets = 2 }, { id = "B", tickets = 3 }, { id = "New" } },
			{ id = "shop", pity = Pity.knockout({ pool = "Entries", autoRefill = false }) }
		)
		local restored = current:restoreState(saved)
		equal(restored.pulls, 2)
		equalArray(assert(restored.remainingPool, "expected migrated tickets"), { "B", "A", "B", "New" })
		local pool = assert(restored.remainingPool, "expected pool")
		assert(current:rollBatch(1, restored), "expected one reward")
		equal(restored.remainingPool, pool)
		equal(#pool, 3)
		assert(current:rollBatch(2, restored), "expected two rewards")
		equal(restored.remainingPool, pool)
		equal(#pool, 1)
		current:resetState(restored)
		equal(restored.pulls, 0)
		equalArray(assert(restored.remainingPool, "expected reset pool"), { "A", "A", "B", "B", "B", "New" })
	end)

	test("table identity protects shared IDs and versioned saves", function()
		local entries = { { id = "Gem" } }
		local policy = Pity.knockout({ pool = "Entries", autoRefill = true })
		local one = DropTable.new(entries, { id = "one", pity = policy })
		local two = DropTable.new(entries, { id = "two", pity = policy })
		local state = one:createState()
		expectError("State belongs to another DropTable", function()
			two:roll(state)
		end)
		expectError("State belongs to another DropTable", function()
			two:getRates(state)
		end)
		local snapshot = one:snapshotState(state)
		expectError("Snapshot belongs to another DropTable", function()
			two:restoreState(snapshot)
		end)
		snapshot.schemaVersion = 100
		expectError("Unsupported DropTable snapshot version", function()
			one:restoreState(snapshot)
		end)
		local fresh = assert(one:preview(), "expected fresh preview")
		assert(fresh.kind == "Knockout", "expected knockout")
		equal(fresh.remaining, 1)
	end)

	test("pull counters saturate and oversized batches fail before consuming progress", function()
		local loot = DropTable.new({
			{ id = "Gold", weight = 1 },
			{ id = "Gem", weight = 1, pityEligible = true },
		}, { id = "pity", pity = Pity.hard({ hardLimit = 3, resetOnHit = false }) })
		local max = 2 ^ 53 - 1
		local state = loot:restoreState({ pulls = max })
		local rng = DropTable.newRandom(42)
		local before = rng:getState()
		expectError("cannot exceed 10000", function()
			loot:rollBatch(10001, state, rng)
		end)
		equalArray(rng:getState(), before)
		equal(loot:roll(state, rng).pity.pullsBeforeReset, max)
		equal(loot:restoreState(loot:snapshotState(state)).pulls, max)
	end)

	test("hard guarantees can award an otherwise unreachable group and reset only on the limit", function()
		local entries = { { id = "Gold", weight = 1 }, { id = "Gem", weight = 1, pityEligible = true } }
		local guaranteed = DropTable.new(entries, { pity = Pity.hard({ hardLimit = 3, baseChance = 0 }) })
		local progress = guaranteed:createState()
		equal(guaranteed:getRates()[2].chance, 0)
		equal(guaranteed:rollBatch(3, progress)[3].id, "Gem")
		equal(progress.pulls, 0)
		local noEarlyReset = DropTable.new(entries, {
			pity = Pity.hard({ hardLimit = 3, baseChance = 1, resetOnGuarantee = true }),
		})
		local counter = noEarlyReset:createState()
		equal(noEarlyReset:roll(counter).pity.wasHardPity, false)
		equal(counter.pulls, 1)
		local last = noEarlyReset:rollBatch(2, counter)[2]
		equal(last.pity.wasHardPity, true)
		equal(counter.pulls, 0)
	end)

	test("batch rates account for independent weights, guarantees, and knockout refill", function()
		local weighted = DropTable.new({ { id = "Gold", weight = 3 }, { id = "Gem", weight = 1 } })
		equal(assert(weighted:getBatchRates(2), "expected weighted odds")[2].chance, 0.4375)
		local entries = { { id = "Gold", weight = 3 }, { id = "Gem", weight = 1, pityEligible = true } }
		local pity = DropTable.new(entries, { pity = Pity.hard({ hardLimit = 2 }) })
		local rates = assert(pity:getBatchRates(2), "expected pity odds")
		equal(rates[2].chance, 1)
		equal(rates[1].chance, 0.9375)
		local bag = DropTable.new({ { id = "Gold" }, { id = "Gem" } }, { pity = Pity.knockout({ pool = "Entries" }) })
		local state = bag:restoreState({ pulls = 1, remainingPool = { "Gold" } })
		local bagRates = assert(bag:getBatchRates(2, state), "expected knockout odds")
		equal(bagRates[1].chance, 1)
		equal(bagRates[2].chance, 0.5)
		equal(state.pulls, 1)
		local finite = DropTable.new(
			{ { id = "Gem" } },
			{ pity = Pity.knockout({ pool = "Entries", autoRefill = false }) }
		)
		local impossible, failure = finite:getBatchRates(2)
		equal(impossible, nil)
		equal(assert(failure, "expected unavailable batch").available, 1)
	end)

	test("soft batch rates distinguish an early eligible hit from a miss", function()
		local loot = DropTable.new({
			{ id = "Gold", weight = 3 },
			{ id = "Gem", weight = 0.5, pityEligible = true },
			{ id = "Pet", weight = 0.5, pityEligible = true },
		}, { pity = Pity.soft({ softStart = 2, hardLimit = 3 }) })
		local state = loot:createState()
		local rates = assert(loot:getBatchRates(2, state), "expected soft pity odds")
		equal(rates[1].chance, 0.9375)
		equal(rates[2].chance, 0.375)
		equal(rates[3].chance, 0.375)
		equal(state.pulls, 0)
		expectError("cannot exceed 256", function()
			loot:getBatchRates(257, state)
		end)
	end)

	test("invalid entries and policies report the configuration problem", function()
		expectError("at index 2", function()
			(DropTable.new :: any)({ { id = "Gold", weight = 1 }, 7 })
		end)
		expectError(">= 0 for Gem", function()
			(DropTable.new :: any)({ { id = "Gem", weigth = 1 } }, { id = "shop" })
		end)
		expectError("Use a DropTable.Pity constructor", function()
			(DropTable.new :: any)({ { id = "Gem", weight = 1 } }, {
				pity = { kind = "Hard", hardLimit = 0 },
			})
		end)
		expectError("Invalid knockout ticket count for Gem", function()
			DropTable.new({ { id = "Gem", tickets = 0 } }, { pity = Pity.knockout({ pool = "Entries" }) })
		end)
	end)
end
