--!strict

local DropTable = require("@src")
local Test = require("./Test")

local Pity = DropTable.Pity
local equal = Test.equal

return function(test: Test.Case)
	test("policy constructors use named fields and preserve their defaults", function()
		local hard: DropTable.HardConfig = { hardLimit = 4 }
		local soft: DropTable.SoftConfig = { softStart = 2, hardLimit = 4, resetOnHit = false }
		local knockout: DropTable.KnockoutConfig = { pool = { "Gem" } }
		equal(Pity.hard(hard).resetOnHit, true)
		equal(Pity.soft(soft).resetOnHit, false)
		equal(Pity.knockout(knockout).autoRefill, true)

		Test.expectError("resetOnHit must be a boolean", function()
			Pity.hard({ hardLimit = 4, resetOnHit = "false" } :: any)
		end)
		Test.expectError("resetOnHit must be a boolean", function()
			Pity.soft({ softStart = 2, hardLimit = 4, resetOnHit = "false" } :: any)
		end)
		Test.expectError("autoRefill must be a boolean", function()
			(Pity.knockout :: any)({ pool = { "Gem" }, autoRefill = "false" })
		end)
	end)

	test("weighted rolls accept RNG directly and give a reward and batch without failure checks", function()
		local rng: DropTable.Prng = DropTable.newRandom(42)
		local weighted = DropTable.new({ { id = "Gem", weight = 1, value = 7 } }, {})
		local reward: DropTable.WeightedRollResult<number> = weighted:roll(rng)
		local batch: { DropTable.WeightedRollResult<number> } = weighted:rollBatch(2, rng)
		equal(weighted.kind, "Weighted")
		equal(reward.value, 7)
		equal(batch[2].id, "Gem")
		equal(DropTable.new({ { id = "Gold", weight = 1 } }, nil):roll().id, "Gold")
	end)

	test("hard and soft rolls return nonoptional pity metadata and require state", function()
		for _, policy in { Pity.hard({ hardLimit = 2 }), Pity.soft({ softStart = 1, hardLimit = 2 }) } do
			local loot = DropTable.new({
				{ id = "Gold", weight = 1 },
				{ id = "Gem", weight = 1, pityEligible = true },
			}, { pity = policy })
			local state: DropTable.PityState = loot:restoreState({ pulls = 1 })
			local result = loot:roll(state)
			equal(loot.kind, "Pity")
			equal(result.id, "Gem")
			equal(result.pity.wasHardPity, true)
			state.pulls = 1
			equal(loot:rollBatch(1, state)[1].pity.wasHardPity, true)
			Test.expectError("require state", function()
				loot:rollBatch(0, nil :: any)
			end)
		end
	end)

	test("only finite knockout rolls can return a failure", function()
		local entries = { { id = "Gem", value = 7 } }
		local refilling = DropTable.new(entries, { pity = Pity.knockout({ pool = { "Gem" } }) })
		local state = refilling:createState()
		local reward, failure = refilling:roll(state)
		local noFailure: nil = failure
		equal(refilling.kind, "Knockout")
		equal(refilling.autoRefill, true)
		equal(reward.knockout.remaining, 0)
		equal(noFailure, nil)
		equal(refilling:rollBatch(2, state)[2].knockout.refilled, true)

		local finite = DropTable.new(entries, { pity = Pity.knockout({ pool = { "Gem" }, autoRefill = false }) })
		local finiteState = finite:createState()
		local batch, insufficient = finite:rollBatch(2, finiteState)
		equal(finite.autoRefill, false)
		equal(batch, nil)
		equal(assert(insufficient, "expected a batch failure").available, 1)
		equal(assert(finite:roll(finiteState), "expected one reward").knockout.item, "Gem")
		local exhausted, details = finite:roll(finiteState)
		equal(exhausted, nil)
		equal(assert(details, "expected a single-roll failure").reason, "InsufficientKnockoutEntries")
	end)

	test("a runtime refill setting narrows knockout results through autoRefill", function()
		local function makeLoot(autoRefill: boolean): DropTable.KnockoutTable<nil>
			return DropTable.new({ { id = "Gem" } }, {
				pity = Pity.knockout({ pool = { "Gem" }, autoRefill = autoRefill }),
			})
		end

		for _, autoRefill in { false, true } do
			local loot = makeLoot(autoRefill)
			local state = loot:restoreState({ pulls = 1, remainingPool = {} })
			if loot.autoRefill then
				equal(loot:roll(state).knockout.refilled, true)
			else
				local reward, failure = loot:roll(state)
				equal(reward, nil)
				equal(assert(failure, "expected an exhausted pool").available, 0)
			end
		end
	end)
end
