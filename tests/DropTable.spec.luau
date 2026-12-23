--!strict

local DropTable = require("@src")
local Prng = require("@src/Prng")
local Test = require("./Test")

local Pity = DropTable.Pity
local equal = Test.equal
local equalArray = Test.equalArray
local expectError = Test.expectError

local function scriptedRandom(words: { number }): Prng.Prng
	local rng = DropTable.newRandom(42)
	local index = 0
	rng.nextUint32 = function()
		index += 1
		return assert(words[index], "unexpected random draw")
	end
	return rng
end

return function(test: Test.Case)
	test("weighted table returns a typed reward value and supports omitted state and RNG", function()
		local entries = table.freeze({ table.freeze({ id = "Gem", weight = 2, value = { amount = 5 } }) })
		local loot: DropTable.WeightedTable<{ amount: number }> = DropTable.new(entries)
		local reward = loot:roll()
		local amount: number = assert(reward.value, "expected reward value").amount
		equal(amount, 5)
		equal(reward.id, "Gem")
		equal(reward.pity, nil)
		equal(reward.knockout, nil)
		equal(loot:preview(loot:createState()), nil)
	end)

	test("configured weighted table copies entry fields and preserves optional value references", function()
		local value = { amount = 5 }
		local gem = { id = "Gem", weight = 2, value = value }
		local pet = { id = "Pet", weight = 0 }
		local loot = DropTable.new({ gem, pet })
		gem.id = "Changed"
		gem.weight = 0
		gem.value = { amount = 99 }
		pet.weight = 100
		local reward = assert(loot:roll(), "expected reward")
		equal(reward.id, "Gem")
		equal(reward.value, value)
	end)

	test("reward values can be absent or use different Luau types in the same table", function()
		local loot = DropTable.new({
			{ id = "Gold", value = 5 },
			{ id = "Gem", value = "rare" },
			{ id = "Pet" },
		}, { pity = Pity.knockout({ pool = { "Gold", "Gem", "Pet" }, autoRefill = false }) })
		local rewards = assert(loot:rollBatch(3, loot:createState()), "expected all three tickets")
		local expected: { [string]: number | string } = { Gold = 5, Gem = "rare" }
		for _, reward in rewards do
			local value: number | string | nil = reward.value
			equal(value, expected[reward.id])
		end
	end)

	test("weighted batch matches repeated rolls with the RNG in the first optional argument", function()
		local loot =
			DropTable.new({ { id = "Gold", weight = 3 }, { id = "Gem", weight = 1 }, { id = "Pet", weight = 0 } })
		local batchRng = DropTable.newRandom(42)
		local singleRng = DropTable.newRandom(42)
		local batch = loot:rollBatch(100, batchRng)
		equal(#batch, 100)
		local gemCount = 0
		for _, reward in batch do
			equal(reward.id, loot:roll(singleRng).id)
			equal(reward.value, nil)
			assert(reward.id ~= "Pet", "selected a zero-weight reward")
			if reward.id == "Gem" then
				gemCount += 1
			end
		end
		assert(gemCount > 0 and gemCount < #batch, "expected both positive-weight rewards")
		equalArray(batchRng:getState(), singleRng:getState())
	end)

	test("hard pity at 97 guarantees the third batch roll after two misses", function()
		local loot = DropTable.new({
			{ id = "Gold", weight = 1e12 },
			{ id = "Gem", weight = 1, pityEligible = true },
		}, { pity = Pity.hard({ hardLimit = 100 }) })
		local state = loot:restoreState({ pulls = 97 })
		local untouched = loot:createState()
		local batch = assert(loot:rollBatch(10, state, DropTable.newRandom(42)), "expected batch")
		equal(#batch, 10)
		for index, reward in batch do
			local pity = assert(reward.pity, "expected hard-pity result")
			equal(pity.wasHardPity, index == 3)
			equal(pity.hit, index == 3)
			equal(reward.id, if index == 3 then "Gem" else "Gold")
			equal(pity.pullsBeforeReset, if index <= 3 then index + 97 else index - 3)
		end
		equal(state.pulls, 7)
		equal(untouched.pulls, 0)
	end)

	test("early eligible hit resets hard pity before the next batch roll", function()
		local loot = DropTable.new({
			{ id = "Gold", weight = 1 },
			{ id = "Gem", weight = 3, pityEligible = true },
		}, { pity = Pity.hard({ hardLimit = 100 }) })
		local state = loot:restoreState({ pulls = 97 })
		local batch = assert(loot:rollBatch(3, state, DropTable.newRandom(42)), "expected batch")
		local first = assert(batch[1].pity, "expected pity")
		equal(batch[1].id, "Gem")
		equal(first.hit, true)
		equal(first.wasHardPity, false)
		equal(first.pullsBeforeReset, 98)
		equal(assert(batch[2].pity, "expected pity").pullsBeforeReset, 1)
		equal(assert(batch[3].pity, "expected pity").wasHardPity, false)
	end)

	test("hard pity with resets disabled stays guaranteed throughout subsequent batch rolls", function()
		local loot = DropTable.new({
			{ id = "Gold", weight = 1 },
			{ id = "Gem", weight = 1, pityEligible = true },
		}, { pity = Pity.hard({ hardLimit = 4, resetOnHit = false }) })
		local state = loot:restoreState({ pulls = 3 })
		local batch = assert(loot:rollBatch(3, state), "expected guaranteed batch")
		for index, reward in batch do
			equal(reward.id, "Gem")
			local pity = assert(reward.pity, "expected pity")
			equal(pity.wasHardPity, true)
			equal(pity.pullsBeforeReset, 3 + index)
		end
		equal(state.pulls, 6)
	end)

	test("hard pity uses Alias to pick between eligible rewards using their relative weights", function()
		local loot = DropTable.new({
			{ id = "Gold", weight = 100 },
			{ id = "Gem", weight = 1, pityEligible = true },
			{ id = "Pet", weight = 3, pityEligible = true },
			{ id = "Egg", weight = 0, pityEligible = true },
		}, { pity = Pity.hard({ hardLimit = 1 }) })
		local batch =
			assert(loot:rollBatch(10_000, loot:createState(), DropTable.newRandom(2026)), "expected guaranteed batch")
		local gemCount = 0
		for _, reward in batch do
			assert(reward.id == "Gem" or reward.id == "Pet", "expected a positive-weight eligible reward")
			if reward.id == "Gem" then
				gemCount += 1
			end
		end
		assert(math.abs(gemCount - 2_500) < 200, "eligible rewards did not follow their relative weights")
	end)

	test("soft pity derives its base chance from the group weights and applies the configured curve", function()
		local loot = DropTable.new({
			{ id = "Gold", weight = 6 },
			{ id = "Coin", weight = 2 },
			{ id = "Gem", weight = 2, pityEligible = true },
		}, {
			pity = Pity.soft({
				softStart = 2,
				hardLimit = 4,
				curve = function(pull, baseChance)
					equal(pull, 2)
					equal(baseChance, 0.2)
					return 0
				end,
			}),
		})
		local state = loot:createState()
		local first = assert(loot:preview(state), "expected preview")
		assert(first.kind == "Soft", "expected soft pity preview")
		equal(first.nextChance, 0.2)
		local secondState = loot:restoreState({ pulls = 1 })
		local second = assert(loot:preview(secondState), "expected preview")
		assert(second.kind == "Soft", "expected soft pity preview")
		equal(second.nextChance, 0)
		local reward = assert(loot:roll(secondState, DropTable.newRandom(42)), "expected ordinary reward")
		assert(reward.id == "Coin" or reward.id == "Gold", "expected ordinary reward from curve miss")
		equal(assert(reward.pity, "expected pity").hit, false)
		equal(secondState.pulls, 2)
	end)

	test("soft pity batches and single rolls replay the same results and progress", function()
		local loot = DropTable.new({
			{ id = "Gold", weight = 8 },
			{ id = "Coin", weight = 2 },
			{ id = "Gem", weight = 1, pityEligible = true },
			{ id = "Pet", weight = 2, pityEligible = true },
		}, { pity = Pity.soft({ softStart = 3, hardLimit = 7 }) })
		local batchState = loot:createState()
		local singleState = loot:createState()
		local batchRng = DropTable.newRandom(42)
		local singleRng = DropTable.newRandom(42)
		local batch = assert(loot:rollBatch(100, batchState, batchRng), "expected batch")
		for _, reward in batch do
			local single = assert(loot:roll(singleState, singleRng), "expected single roll")
			equal(reward.id, single.id)
			local a, b = assert(reward.pity, "expected batch pity"), assert(single.pity, "expected single pity")
			equal(a.hit, b.hit)
			equal(a.wasHardPity, b.wasHardPity)
			equal(a.pullsBeforeReset, b.pullsBeforeReset)
		end
		equal(batchState.pulls, singleState.pulls)
		equalArray(batchRng:getState(), singleRng:getState())
	end)

	test("batch curve errors leave progress and the seeded stream available for retry", function()
		local fail = true
		local loot = DropTable.new({
			{ id = "Gold", weight = 1 },
			{ id = "Gem", weight = 1, pityEligible = true },
		}, {
			pity = Pity.soft({
				softStart = 1,
				hardLimit = 10,
				curve = function(pull)
					if pull == 2 and fail then
						error("curve error")
					end
					return 0
				end,
			}),
		})
		local state = loot:createState()
		local rng = DropTable.newRandom(42)
		local before = rng:getState()
		expectError("curve error", function()
			loot:rollBatch(3, state, rng)
		end)
		equal(state.pulls, 0)
		equalArray(rng:getState(), before)
		fail = false
		equal(#assert(loot:rollBatch(3, state, rng), "expected retry batch"), 3)
		equal(state.pulls, 3)
	end)

	test("knockout batch refuses 10 rolls with 2 tickets left and allows a smaller retry", function()
		local loot = DropTable.new({
			{ id = "Gold", value = 10 },
			{ id = "Gem", value = 20 },
			{ id = "Pet", value = 30 },
		}, { pity = Pity.knockout({ pool = { "Gold", "Gem", "Pet" }, autoRefill = false }) })
		local saved = { pulls = 1, remainingPool = { "Gem", "Pet" } }
		local state = loot:restoreState(saved)
		local rng = DropTable.newRandom(42)
		local before = rng:getState()
		local rewards, failure = loot:rollBatch(10, state, rng)
		equal(rewards, nil)
		local details = assert(failure, "expected knockout failure")
		equal(details.reason, "InsufficientKnockoutEntries")
		equal(details.available, 2)
		equal(state.pulls, 1)
		equalArray(assert(state.remainingPool, "expected pool"), saved.remainingPool)
		equalArray(rng:getState(), before)

		local retry = assert(loot:rollBatch(2, state, rng), "expected exact-sized retry batch")
		local values = { Gem = 20, Pet = 30 } :: { [string]: number }
		for index, reward in retry do
			local value: number = assert(reward.value, "expected numeric reward value")
			equal(value, values[reward.id])
			local result = assert(reward.knockout, "expected knockout result")
			equal(result.refilled, false)
			equal(result.remaining, 2 - index)
		end
		assert(retry[1].id ~= retry[2].id, "expected both remaining tickets")
		equal(state.pulls, 3)
		equalArray(saved.remainingPool, { "Gem", "Pet" })
		local last, exhausted = loot:roll(state, rng)
		equal(last, nil)
		equal(assert(exhausted, "expected exhausted pool").available, 0)
	end)

	test("knockout batch of 10 refills in draw order after the 2 remaining tickets", function()
		local loot = DropTable.new({ { id = "Gold" }, { id = "Gem" }, { id = "Pet" } }, {
			pity = Pity.knockout({ pool = { "Gold", "Gem", "Pet" } }),
		})
		local snapshot = { pulls = 1, remainingPool = { "Gem", "Pet" } }
		local state = loot:restoreState(snapshot)
		local singleState = loot:restoreState(snapshot)
		local rng = DropTable.newRandom(42)
		local singleRng = DropTable.newRandom(42)
		local batch = assert(loot:rollBatch(10, state, rng), "expected refilling batch")
		equal(#batch, 10)
		for index, reward in batch do
			local result = assert(reward.knockout, "expected knockout result")
			local single = assert(loot:roll(singleState, singleRng), "expected single draw")
			equal(reward.id, single.id)
			equal(result.remaining, assert(single.knockout, "expected single knockout result").remaining)
			equal(result.refilled, index == 3 or index == 6 or index == 9)
			equal(reward.pity, nil)
		end
		equal(state.pulls, 11)
		equalArray(
			assert(state.remainingPool, "expected pool"),
			assert(singleState.remainingPool, "expected replay pool")
		)
		equalArray(rng:getState(), singleRng:getState())
	end)

	test("knockout entries are unweighted and repeated tickets share the typed value", function()
		local loot = DropTable.new({ { id = "Gold", value = 5 }, { id = "Gem", value = 8 } }, {
			pity = Pity.knockout({ pool = { "Gold", "Gold", "Gem" }, autoRefill = false }),
		})
		local state = loot:createState()
		local info = assert(loot:preview(state), "expected knockout preview")
		assert(info.kind == "Knockout", "expected knockout kind")
		equal(info.remaining, 3)
		local rewards = assert(loot:rollBatch(3, state, DropTable.newRandom(42)), "expected full pool")
		local gold = 0
		for _, reward in rewards do
			local value: number = assert(reward.value, "expected numeric reward value")
			equal(value, if reward.id == "Gold" then 5 else 8)
			if reward.id == "Gold" then
				gold += 1
			end
		end
		equal(gold, 2)
	end)

	test("zero-sized batch returns empty and invalid counts consume no state or RNG", function()
		local loot = DropTable.new(
			{ { id = "Gem" } },
			{ pity = Pity.knockout({ pool = { "Gem" }, autoRefill = false }) }
		)
		local state = loot:createState()
		local rng = DropTable.newRandom(42)
		local before = rng:getState()
		equalArray(assert(loot:rollBatch(0, state), "expected empty batch"), {})
		for _, count in { -1, 1.5, math.huge, 0 / 0, 2 ^ 53 } do
			expectError("batch count must be a nonnegative safe integer", function()
				loot:rollBatch(count, state, rng)
			end)
		end
		equal(state.pulls, 0)
		equalArray(assert(state.remainingPool, "expected pool"), { "Gem" })
		equalArray(rng:getState(), before)
	end)

	test("stateful draws require writable caller-owned progress", function()
		local loot = DropTable.new(
			{ { id = "Gem" } },
			{ pity = Pity.knockout({ pool = { "Gem" }, autoRefill = false }) }
		)
		expectError("require state", function()
			loot:roll(nil :: any)
		end)
		expectError("require state", function()
			loot:rollBatch(1, nil :: any)
		end)
		expectError("roll state must be writable", function()
			loot:roll(table.freeze(loot:createState()) :: any)
		end)
		local state = loot:createState()
		expectError("RNG must be writable", function()
			loot:rollBatch(1, state, table.freeze(DropTable.newRandom(42)) :: any)
		end)
		equal(state.pulls, 0)
	end)

	test("a failed single roll leaves a hard guarantee available for retry", function()
		local loot = DropTable.new({
			{ id = "Gold", weight = 1 },
			{ id = "Gem", weight = 1, pityEligible = true },
			{ id = "Pet", weight = 1, pityEligible = true },
		}, { pity = Pity.hard({ hardLimit = 5 }) })
		local state = loot:restoreState({ pulls = 4 })
		local rng = DropTable.newRandom(42)
		local frozen = table.freeze(DropTable.newRandom(42))
		expectError("RNG must be writable", function()
			loot:roll(state, frozen :: any)
		end)
		-- Fail after determining that the guarantee applies, during reward selection.
		rng.nextUint32 = function(_self): number
			error("draw failed")
		end
		local before = rng:getState()
		expectError("draw failed", function()
			loot:roll(state, rng)
		end)
		equal(state.pulls, 4)
		equalArray(rng:getState(), before)

		local rejectingRng = DropTable.newRandom(42)
		rejectingRng.setState = function(_self, _state): ()
			error("RNG commit failed")
		end
		expectError("RNG commit failed", function()
			loot:roll(state, rejectingRng)
		end)
		equal(state.pulls, 4)
		local retry = assert(loot:roll(state, DropTable.newRandom(42)), "expected retry to succeed")
		equal(assert(retry.pity).wasHardPity, true)
		equal(state.pulls, 0)
	end)

	test("unknown knockout tickets leave progress and the RNG unchanged in single and batch rolls", function()
		local loot = DropTable.new(
			{ { id = "Gem" } },
			{ pity = Pity.knockout({ pool = { "Gem" }, autoRefill = false }) }
		)
		local state = loot:createState()
		state.pulls = 7
		local pool = { "Gem", "Foreign" }
		state.remainingPool = pool
		local rng = DropTable.newRandom(42)
		rng:setState({ 1, 0, 0, 0 }) -- The first draw selects Gem, then only Foreign is left.
		local before = rng:getState()
		expectError("Knockout ticket has no DropTable entry: Foreign", function()
			loot:rollBatch(2, state, rng)
		end)
		equal(state.pulls, 7)
		assert(state.remainingPool == pool, "failed batch replaced the pool")
		equalArray(pool, { "Gem", "Foreign" })
		equalArray(rng:getState(), before)

		pool[1] = "Foreign"
		expectError("Knockout ticket has no DropTable entry: Foreign", function()
			loot:roll(state, rng)
		end)
		equal(state.pulls, 7)
		equalArray(pool, { "Foreign", "Foreign" })
		equalArray(rng:getState(), before)
	end)

	test("table rejects malformed entries, duplicate IDs, and unsupported weights", function()
		expectError("entries cannot be empty", function()
			DropTable.new({})
		end)
		expectError("entries must be a dense array", function()
			DropTable.new({ [1] = { id = "Gem", weight = 1 }, [3] = { id = "Pet", weight = 1 } })
		end)
		expectError("entry id must be a nonempty string", function()
			DropTable.new({ { id = "", weight = 1 } })
		end)
		expectError("Duplicate DropTable entry id", function()
			DropTable.new({ { id = "Gem", weight = 1 }, { id = "Gem", weight = 1 } })
		end)
		expectError("pityEligible must be a boolean", function()
			DropTable.new({ { id = "Gem", weight = 1, pityEligible = "yes" } })
		end)
		for _, weight in { -1, math.huge, 0 / 0, "5" } do
			expectError("entry weight must be a finite number", function()
				DropTable.new({ { id = "Gem", weight = weight :: any } })
			end)
		end
		expectError("entry weight must be a finite number", function()
			DropTable.new({ { id = "Gem" } } :: any)
		end)
		expectError("Total weight must be greater than 0", function()
			DropTable.new({ { id = "Gem", weight = 0 } })
		end)
	end)

	test("hard or soft pity requires positive-weight ordinary and eligible groups", function()
		local options = { pity = Pity.hard({ hardLimit = 5 }) } :: DropTable.Options
		expectError("Pity requires ordinary and eligible rewards", function()
			DropTable.new({ { id = "Gold", weight = 1 } }, options)
		end)
		expectError("Pity requires ordinary and eligible rewards", function()
			DropTable.new({ { id = "Gem", weight = 1, pityEligible = true } }, options)
		end)
		expectError("Total weight must be greater than 0", function()
			DropTable.new({ { id = "Gold", weight = 1 }, { id = "Gem", weight = 0, pityEligible = true } }, options)
		end)
		expectError("Total weight must be finite", function()
			DropTable.new(
				{ { id = "Gold", weight = 1e308 }, { id = "Gem", weight = 1e308, pityEligible = true } },
				options
			)
		end)
	end)

	test("knockout configuration requires matching ticket IDs and rejects weights or pity flags", function()
		local options = { pity = Pity.knockout({ pool = { "Gem" } }) } :: DropTable.Options
		expectError("Knockout entries only use id and value", function()
			DropTable.new({ { id = "Gem", weight = 1 } }, options)
		end)
		expectError("Knockout entries only use id and value", function()
			DropTable.new({ { id = "Gem", pityEligible = true } }, options)
		end)
		expectError("ticket has no DropTable entry", function()
			DropTable.new({ { id = "Gold" } }, options)
		end)
		expectError("entry has no knockout ticket", function()
			DropTable.new({ { id = "Gem" }, { id = "Gold" } }, options)
		end)
	end)

	test("weighted rates preserve entry order, typed values, and zero-weight rewards", function()
		local loot = DropTable.new({
			{ id = "Gold", weight = 3, value = 5 },
			{ id = "Pet", weight = 0 },
			{ id = "Gem", weight = 1, value = 8 },
		})
		local rates: { DropTable.RewardRate<number | nil> } = loot:getRates()
		equal(#rates, 3)
		equal(rates[1].id, "Gold")
		equal(rates[1].value, 5)
		equal(rates[1].chance, 0.75)
		equal(rates[2].id, "Pet")
		equal(rates[2].value, nil)
		equal(rates[2].chance, 0)
		equal(rates[3].id, "Gem")
		equal(rates[3].chance, 0.25)
		rates[1].chance = 0
		equal(loot:getRates()[1].chance, 0.75)
	end)

	test("a reported tiny weighted chance can hit or miss in every entry position", function()
		local tinyWeight = 2 ^ -40
		for position = 1, 3 do
			local entries = { { id = "Gold", weight = 1 }, { id = "Gem", weight = 1 }, { id = "Pet", weight = 1 } }
			local rare = entries[position]
			rare.weight = tinyWeight
			local loot = DropTable.new(entries)
			local chance = loot:getRates()[position].chance
			assert(math.abs(chance / (tinyWeight / (2 + tinyWeight)) - 1) < 1e-12, "incorrect rare reward rate")

			-- Choose the rare column, then land below or above its threshold within the first 32-bit bucket.
			local hit = loot:roll(scriptedRandom({ position - 1, 0, 0 }))
			local miss = loot:roll(scriptedRandom({ position - 1, 0, 0xFFFFFFFF }))
			equal(hit.id, rare.id)
			assert(miss.id ~= rare.id, "expected to miss the rare reward")
		end
	end)

	test("tiny pity odds refine a zero draw before deciding whether the roll hits", function()
		local tinyWeight = 2 ^ -40
		local loot = DropTable.new({
			{ id = "Gold", weight = 1 },
			{ id = "Gem", weight = tinyWeight, pityEligible = true },
		}, { pity = Pity.hard({ hardLimit = 5 }) })
		equal(loot:getRates()[2].chance, tinyWeight / (1 + tinyWeight))

		local state = loot:createState()
		local miss = assert(loot:roll(state, scriptedRandom({ 0, 0xFFFFFFFF })), "expected a reward")
		equal(miss.id, "Gold")
		equal(state.pulls, 1)
		local hit = assert(loot:roll(state, scriptedRandom({ 0, 0 })), "expected a reward")
		equal(hit.id, "Gem")
		equal(state.pulls, 0)
	end)

	test("hard pity rates assign the entire guaranteed pull to eligible rewards by weight", function()
		local loot = DropTable.new({
			{ id = "Gem", weight = 1, pityEligible = true },
			{ id = "Gold", weight = 4 },
			{ id = "Pet", weight = 3, pityEligible = true },
		}, { pity = Pity.hard({ hardLimit = 4 }) })
		local fresh = loot:getRates()
		equalArray({ fresh[1].chance, fresh[2].chance, fresh[3].chance }, { 0.125, 0.5, 0.375 })

		local state = loot:restoreState({ pulls = 3 })
		local guaranteed = loot:getRates(state)
		equalArray({ guaranteed[1].id, guaranteed[2].id, guaranteed[3].id }, { "Gem", "Gold", "Pet" })
		equalArray({ guaranteed[1].chance, guaranteed[2].chance, guaranteed[3].chance }, { 0.25, 0, 0.75 })
		equal(state.pulls, 3)
	end)

	test("soft pity rates follow the next chance and preserve weights within each group", function()
		local loot = DropTable.new({
			{ id = "Gold", weight = 4 },
			{ id = "Gem", weight = 1, pityEligible = true },
			{ id = "Coin", weight = 2 },
			{ id = "Pet", weight = 1, pityEligible = true },
		}, { pity = Pity.soft({ softStart = 1, hardLimit = 4 }) })
		local state = loot:restoreState({ pulls = 1 })
		local preview = assert(loot:preview(state), "expected preview")
		assert(preview.kind == "Soft", "expected soft pity")
		local rates = loot:getRates(state)
		equal(rates[2].chance, preview.nextChance / 2)
		equal(rates[4].chance, preview.nextChance / 2)
		equal(rates[1].chance, (1 - preview.nextChance) * (4 / 6))
		equal(rates[3].chance, (1 - preview.nextChance) * (2 / 6))
		equal(state.pulls, 1)
	end)

	test("knockout rates reflect remaining duplicate tickets and the refill policy", function()
		for _, autoRefill in { true, false } do
			local policy = Pity.knockout({ pool = { "Gold", "Gold", "Gem", "Pet" }, autoRefill = autoRefill })
			local loot = DropTable.new({ { id = "Gem" }, { id = "Gold" }, { id = "Pet" } }, {
				pity = policy,
			})
			local fresh = loot:getRates()
			equalArray({ fresh[1].chance, fresh[2].chance, fresh[3].chance }, { 0.25, 0.5, 0.25 })

			local state = loot:restoreState({ pulls = 2, remainingPool = { "Gold", "Gold" } })
			local rates = loot:getRates(state)
			equalArray({ rates[1].chance, rates[2].chance, rates[3].chance }, { 0, 1, 0 })
			equalArray(assert(state.remainingPool, "expected pool"), { "Gold", "Gold" })
			equal(state.pulls, 2)

			local exhausted = loot:restoreState({ pulls = 4, remainingPool = {} })
			local nextRates = loot:getRates(exhausted)
			equalArray(
				{ nextRates[1].chance, nextRates[2].chance, nextRates[3].chance },
				if autoRefill then { 0.25, 0.5, 0.25 } else { 0, 0, 0 }
			)
			equalArray(assert(exhausted.remainingPool, "expected exhausted pool"), {})
			equal(exhausted.pulls, 4)
		end
	end)
end
