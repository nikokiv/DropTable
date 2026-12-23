--!strict

local Pity = require("@src/Pity")
local Prng = require("@src/Prng")
local Test = require("./Test")

local equal = Test.equal
local equalArray = Test.equalArray
local expectError = Test.expectError

return function(test: Test.Case)
	test("hard pity guarantees exactly the configured pull and resets by default", function()
		local policy = Pity.hard({ hardLimit = 3 })
		local state = Pity.createState(policy)
		local rng = Prng.new(42)
		for pull = 1, 2 do
			equal(Pity.getNextChance(policy, state, 0), 0)
			local result = Pity.roll(policy, state, 0, rng)
			equal(result.hit, false)
			equal(result.wasHardPity, false)
			equal(result.pullsBeforeReset, pull)
			equal(state.pulls, pull)
			equal(Pity.getRemaining(policy, state), 3 - pull)
		end

		local previousRngState = rng:getState()
		equal(Pity.getNextChance(policy, state, 0), 1)
		local result = Pity.roll(policy, state, 0, rng)
		equal(result.hit, true)
		equal(result.wasHardPity, true)
		equal(result.pullsBeforeReset, 3)
		equal(state.pulls, 0)
		equal(Pity.getRemaining(policy, state), 3)
		equalArray(rng:getState(), previousRngState)
	end)

	test("a hard limit of one guarantees the first pull", function()
		local policy = Pity.hard({ hardLimit = 1 })
		local result = Pity.roll(policy, Pity.createState(policy), 0)
		equal(result.hit, true)
		equal(result.wasHardPity, true)
		equal(result.pullsBeforeReset, 1)
	end)

	test("ordinary hard-policy hits respect resetOnHit and report the original pull", function()
		for _, resetOnHit in { true, false } do
			local policy = Pity.hard({ hardLimit = 5, resetOnHit = resetOnHit })
			local state: Pity.PityState = { pulls = 2 }
			local rng = Prng.new(42)
			rng:setState({ 1, 0, 0, 0 }) -- The next float is zero.
			local result = Pity.roll(policy, state, 0.25, rng)
			equal(result.hit, true)
			equal(result.wasHardPity, false)
			equal(result.pullsBeforeReset, 3)
			equal(state.pulls, if resetOnHit then 0 else 3)
		end
	end)

	test("hard pity remains active at and beyond the limit when resetOnHit is false", function()
		local policy = Pity.hard({ hardLimit = 2, resetOnHit = false })
		local state: Pity.PityState = { pulls = 1 }
		for pull = 2, 4 do
			local result = Pity.roll(policy, state, 0)
			equal(result.hit, true)
			equal(result.wasHardPity, true)
			equal(result.pullsBeforeReset, pull)
			equal(state.pulls, pull)
			equal(Pity.getRemaining(policy, state), 0)
		end
	end)

	test("a draw equal to the chance misses", function()
		local rng = Prng.new(42)
		local chance = Prng.new(42):nextFloat()
		local state = Pity.createState()
		local result = Pity.roll(Pity.hard({ hardLimit = 4 }), state, chance, rng)
		equal(result.hit, false)
		equal(state.pulls, 1)
	end)

	test("default soft ramp boosts at softStart and first reaches one at hardLimit", function()
		local policy = Pity.soft({ softStart = 3, hardLimit = 6 })
		local state = Pity.createState(policy)
		for pull, expected in { 0.25, 0.25, 0.4375, 0.625, 0.8125, 1 } do
			state.pulls = pull - 1
			equal(Pity.getNextChance(policy, state, 0.25), expected)
			equal(Pity.getRemaining(policy, state), 7 - pull)
			equal(state.pulls, pull - 1)
		end
	end)

	test("an adjacent soft window boosts its only pre-limit pull", function()
		local policy = Pity.soft({ softStart = 1, hardLimit = 2 })
		equal(Pity.getNextChance(policy, { pulls = 0 }, 0), 0.5)
		equal(Pity.getNextChance(policy, { pulls = 0 }, 0.25), 0.625)
		equal(Pity.getNextChance(policy, { pulls = 0 }, 1), 1)
		equal(Pity.getNextChance(policy, { pulls = 1 }, 0.25), 1)
	end)

	test("default soft chance stays below one for a base chance just below one", function()
		local policy = Pity.soft({ softStart = 1, hardLimit = 4 })
		local baseChance = 1 - 2 ^ -53
		equal(Pity.getNextChance(policy, { pulls = 2 }, baseChance), baseChance)
		equal(Pity.getNextChance(policy, { pulls = 3 }, baseChance), 1)
	end)

	test("default soft rolls just below one can hit or miss before the hard limit", function()
		local policy = Pity.soft({ softStart = 1, hardLimit = 4 })
		local rng = Prng.new(42)
		local baseChance = 1 - 2 ^ -53
		local state: Pity.PityState = { pulls = 2 }
		rng:setState({ 0, 0x831C71C7, 0, 0 }) -- Two maximum draws.
		local miss = Pity.roll(policy, state, baseChance, rng)
		equal(miss.hit, false)
		equal(miss.wasHardPity, false)
		equal(state.pulls, 3)

		-- A maximum draw followed by zero exercises the hit side of the same bucket.
		rng:setState({ 0, 0x831C71C7, 0x831C71C7, 0 })
		state.pulls = 2
		local hit = Pity.roll(policy, state, baseChance, rng)
		equal(hit.hit, true)
		equal(hit.wasHardPity, false)
		equal(state.pulls, 0)
	end)

	test("the default soft roll can miss on hardLimit - 1 and guarantees the following pull", function()
		local policy = Pity.soft({ softStart = 2, hardLimit = 4 })
		local state: Pity.PityState = { pulls = 2 }
		local rng = Prng.new(0) -- The first draw is above the 2/3 chance.
		local miss = Pity.roll(policy, state, 0, rng)
		equal(miss.hit, false)
		equal(miss.wasHardPity, false)
		equal(miss.pullsBeforeReset, 3)
		equal(state.pulls, 3)

		local hit = Pity.roll(policy, state, 0, rng)
		equal(hit.hit, true)
		equal(hit.wasHardPity, true)
		equal(hit.pullsBeforeReset, 4)
		equal(state.pulls, 0)
	end)

	test("an early soft hit resets by default and can keep progress", function()
		for _, resetOnHit in { true, false } do
			local policy = Pity.soft({ softStart = 2, hardLimit = 4, resetOnHit = resetOnHit })
			local rng = Prng.new(42)
			rng:setState({ 1, 0, 0, 0 })
			local state: Pity.PityState = { pulls = 1 }
			local result = Pity.roll(policy, state, 0, rng)
			equal(result.hit, true)
			equal(result.wasHardPity, false)
			equal(result.pullsBeforeReset, 2)
			equal(state.pulls, if resetOnHit then 0 else 2)
		end
	end)

	test("explicit soft steps apply starting at softStart and clamp to one", function()
		local policy = Pity.soft({ softStart = 2, hardLimit = 6, softStep = 0.25 })
		for pull, expected in { 0.25, 0.5, 0.75, 1, 1, 1 } do
			equal(Pity.getNextChance(policy, { pulls = pull - 1 }, 0.25), expected)
		end

		local result = Pity.roll(policy, { pulls = 3 }, 0.25, Prng.new(42))
		equal(result.hit, true)
		equal(result.wasHardPity, false)
	end)

	test("a zero soft step keeps the base chance until the hard limit", function()
		local policy = Pity.soft({ softStart = 2, hardLimit = 4, softStep = 0 })
		equal(Pity.getNextChance(policy, { pulls = 1 }, 0.25), 0.25)
		equal(Pity.getNextChance(policy, { pulls = 2 }, 0.25), 0.25)
		equal(Pity.getNextChance(policy, { pulls = 3 }, 0.25), 1)
	end)

	test("a custom soft curve receives the next pull and base chance only inside the soft window", function()
		local calls: { number } = {}
		local policy = Pity.soft({
			softStart = 2,
			hardLimit = 5,
			softStep = 0,
			curve = function(pull, baseChance)
				table.insert(calls, pull)
				equal(baseChance, 0.25)
				return ({ [2] = -0.5, [3] = 0.75, [4] = 1.5 })[pull]
			end,
		})
		for pull, expected in { 0.25, 0, 0.75, 1, 1, 1 } do
			equal(Pity.getNextChance(policy, { pulls = pull - 1 }, 0.25), expected)
		end
		equalArray(calls, { 2, 3, 4 })
	end)

	test("a NaN custom curve fails without mutating pity progress", function()
		local policy = Pity.soft({
			softStart = 1,
			hardLimit = 3,
			curve = function()
				return 0 / 0
			end,
		})
		local state = Pity.createState(policy)
		local rng = Prng.new(42)
		local previousRngState = rng:getState()
		expectError("pity curve must return a number other than NaN", function()
			Pity.roll(policy, state, 0, rng)
		end)
		equal(state.pulls, 0)
		equalArray(rng:getState(), previousRngState)
	end)

	test("pity policies reject invalid and unsafe pull limits", function()
		for _, invalid in { -1, 0, 1.5, 0 / 0, math.huge, 2 ^ 53 } do
			expectError("hardLimit", function()
				Pity.hard({ hardLimit = invalid })
			end)
			expectError("hardLimit", function()
				Pity.soft({ softStart = 1, hardLimit = invalid })
			end)
			expectError("softStart", function()
				Pity.soft({ softStart = invalid, hardLimit = 5 })
			end)
		end
		for _, invalid in { 2, 3 } do
			expectError("strictly greater", function()
				Pity.soft({ softStart = 3, hardLimit = invalid })
			end)
		end

		local largestSafeLimit = 2 ^ 53 - 1
		equal(Pity.hard({ hardLimit = largestSafeLimit }).hardLimit, largestSafeLimit)
	end)

	test("soft step validation enforces the probability bounds", function()
		for _, invalid in { -0.01, 1.01, 0 / 0, math.huge, -math.huge } do
			expectError("softStep must be between 0 and 1", function()
				Pity.soft({ softStart = 1, hardLimit = 3, softStep = invalid })
			end)
		end
		equal(Pity.soft({ softStart = 1, hardLimit = 3, softStep = 1 }).softStep, 1)
	end)

	test("invalid base chance is rejected even at the hard limit", function()
		local policy = Pity.hard({ hardLimit = 3 })
		local rng = Prng.new(42)
		local previousRngState = rng:getState()
		for _, invalid in { -0.01, 1.01, 0 / 0, math.huge, -math.huge } do
			local state: Pity.PityState = { pulls = 2 }
			expectError("baseChance must be between 0 and 1", function()
				Pity.roll(policy, state, invalid, rng)
			end)
			equal(state.pulls, 2)
			equalArray(rng:getState(), previousRngState)
		end
	end)

	test("policies are frozen and knockout templates are copied", function()
		local input = { "Gold", "Gem" }
		local policy = Pity.knockout({ pool = input })
		assert(table.isfrozen(Pity.hard({ hardLimit = 2 })), "expected a frozen hard policy")
		assert(table.isfrozen(Pity.soft({ softStart = 1, hardLimit = 2 })), "expected a frozen soft policy")
		assert(table.isfrozen(policy), "expected a frozen knockout policy")
		assert(table.isfrozen(policy.pool), "expected a frozen knockout template")
		input[1] = "Coin"
		equalArray(policy.pool, { "Gold", "Gem" })
		expectError("knockout pool cannot be empty", function()
			Pity.knockout({ pool = {} })
		end)
	end)

	test("knockout rejects pools with missing slots or invalid items", function()
		expectError("knockout pool must be a dense array of strings", function()
			Pity.knockout({ pool = { [1] = "Gold", [3] = "Gem" } })
		end)
		expectError("knockout pool must be a dense array of strings", function()
			(Pity.knockout :: any)({ pool = { "Gold", 42 } })
		end)
	end)

	test("state creation and reset use independent knockout pools", function()
		local policy = Pity.knockout({ pool = { "Gold", "Gem" } })
		local first = Pity.createState(policy)
		local second = Pity.createState(policy)
		local modifiedPool = assert(first.remainingPool, "expected a knockout pool")
		Pity.rollKnockout(policy, first, Prng.new(42))
		equal(#modifiedPool, 1)
		equalArray(assert(second.remainingPool, "expected a second knockout pool"), { "Gold", "Gem" })
		equal(second.pulls, 0)

		Pity.resetState(policy, first)
		equal(first.pulls, 0)
		equalArray(assert(first.remainingPool, "expected a reset knockout pool"), { "Gold", "Gem" })
		equal(#modifiedPool, 1)
		Pity.resetState(Pity.hard({ hardLimit = 5 }), first)
		equal(first.pulls, 0)
		equal(first.remainingPool, nil)
		equal(Pity.createState().remainingPool, nil)
	end)

	test("knockout draws each entry once per cycle and refills only on the next draw", function()
		local policy = Pity.knockout({ pool = { "Gold", "Gem", "Pet" } })
		local state = Pity.createState(policy)
		local rng = Prng.new(42)
		for cycle = 1, 2 do
			local seen = {}
			for pull = 1, 3 do
				local result = Pity.rollKnockout(policy, state, rng)
				assert(not seen[result.item], "drew an item twice in the same cycle")
				seen[result.item] = true
				equal(result.remaining, 3 - pull)
				equal(result.refilled, cycle == 2 and pull == 1)
				equal(Pity.getRemaining(policy, state), 3 - pull)
				equal(state.pulls, (cycle - 1) * 3 + pull)
			end
			for _, item in policy.pool do
				equal(seen[item], true)
			end
		end
	end)

	test("knockout counts duplicate tickets individually", function()
		local policy = Pity.knockout({ pool = { "Gold", "Gem", "Gold" } })
		local state = Pity.createState(policy)
		local rng = Prng.new(42)
		local counts = { Gold = 0, Gem = 0 } :: { [string]: number }
		for _ = 1, 3 do
			local item = Pity.rollKnockout(policy, state, rng).item
			counts[item] += 1
		end
		equal(counts.Gold, 2)
		equal(counts.Gem, 1)
	end)

	test("a restored knockout state starts from its saved pool", function()
		local policy = Pity.knockout({ pool = { "Gold", "Gem", "Pet" }, autoRefill = false })
		local state: Pity.PityState = { pulls = 2, remainingPool = { "Gem" } }
		local rng = Prng.new(42)
		local previousRngState = rng:getState()
		equal(Pity.getRemaining(policy, state), 1)
		local draw = Pity.rollKnockout(policy, state, rng)
		equal(draw.item, "Gem")
		equal(draw.remaining, 0)
		equal(draw.refilled, false)
		equal(state.pulls, 3)
		equalArray(rng:getState(), previousRngState)

		expectError("autoRefill is disabled", function()
			Pity.rollKnockout(policy, state, rng)
		end)
		equal(Pity.getRemaining(policy, state), 0)
		equal(state.pulls, 3)
		equalArray(rng:getState(), previousRngState)
	end)

	test("a missing knockout state pool initializes on the first draw", function()
		local policy = Pity.knockout({ pool = { "Pet" }, autoRefill = false })
		local state = Pity.createState()
		equal(Pity.getRemaining(policy, state), 1)
		equal(state.remainingPool, nil)
		local draw = Pity.rollKnockout(policy, state)
		equal(draw.item, "Pet")
		equal(draw.remaining, 0)
		equal(draw.refilled, false)
		equal(state.pulls, 1)
	end)

	test("hard preview reports base chance and the next guarantee at the right pulls", function()
		local policy = Pity.hard({ hardLimit = 4 })
		local state = Pity.createState(policy)
		for index, pulls in { 0, 2, 3, 4, 8 } do
			state.pulls = pulls
			local info = Pity.preview(policy, state, 0.25)
			assert(info.kind == "Hard", "expected hard pity preview")
			equal(info.nextChance, if pulls >= 3 then 1 else 0.25)
			equal(info.pullsUntilHardPity, ({ 4, 2, 1, 0, 0 })[index])
			equal(info.nextIsHardPity, pulls >= 3)
			equal(state.pulls, pulls)
		end
	end)

	test("soft preview reports the effective chance and distinguishes early guaranteed custom odds", function()
		local policy = Pity.soft({
			softStart = 2,
			hardLimit = 5,
			curve = function(pull)
				return if pull == 3 then 1 else 0.75
			end,
		})
		local state = Pity.createState(policy)
		for pull, chance in { 0.25, 0.75, 1, 0.75, 1 } do
			state.pulls = pull - 1
			local info = Pity.preview(policy, state, 0.25)
			assert(info.kind == "Soft", "expected soft pity preview")
			equal(info.nextChance, chance)
			equal(info.pullsUntilHardPity, 6 - pull)
			equal(info.nextIsHardPity, pull == 5)
			equal(state.pulls, pull - 1)
		end
	end)

	test("chance previews require a valid base chance and accept zero", function()
		local state = Pity.createState()
		for _, policy in { Pity.hard({ hardLimit = 3 }), Pity.soft({ softStart = 1, hardLimit = 3 }) } do
			expectError("baseChance is required", function()
				Pity.preview(policy, state)
			end)
			expectError("baseChance must be between 0 and 1", function()
				Pity.preview(policy, state, 2)
			end)
			local info = Pity.preview(policy, state, 0)
			assert(info.kind ~= "Knockout", "expected chance preview")
			equal(info.nextChance, Pity.getNextChance(policy, state, 0))
		end
	end)

	test("knockout preview distinguishes missing, active, and exhausted pools", function()
		for _, autoRefill in { true, false } do
			local policy = Pity.knockout({ pool = { "Gold", "Gem" }, autoRefill = autoRefill })
			local state = Pity.createState()
			local fresh = Pity.preview(policy, state)
			assert(fresh.kind == "Knockout", "expected knockout preview")
			equal(fresh.remaining, 2)
			equal(fresh.willRefill, false)
			equal(fresh.canRoll, true)
			equal(state.remainingPool, nil)
			equal(state.pulls, 0)

			local rng = Prng.new(42)
			Pity.rollKnockout(policy, state, rng)
			local active = Pity.preview(policy, state)
			assert(active.kind == "Knockout", "expected knockout preview")
			equal(active.remaining, 1)
			equal(active.willRefill, false)
			equal(active.canRoll, true)

			Pity.rollKnockout(policy, state, rng)
			local exhaustedPool = state.remainingPool
			local exhausted = Pity.preview(policy, state)
			assert(exhausted.kind == "Knockout", "expected knockout preview")
			equal(exhausted.remaining, 0)
			equal(exhausted.willRefill, autoRefill)
			equal(exhausted.canRoll, autoRefill)
			assert(state.remainingPool == exhaustedPool, "preview replaced the saved pool")
			equal(state.pulls, 2)
		end
	end)

	test("restore uses fresh state for nil and preserves hard and soft pull counts", function()
		for _, policy in { Pity.hard({ hardLimit = 3 }), Pity.soft({ softStart = 1, hardLimit = 3 }) } do
			local fresh = Pity.restoreState(policy, nil)
			equal(fresh.pulls, 0)
			equal(fresh.remainingPool, nil)

			local saved = table.freeze({ pulls = 5, unrelated = true })
			local restored = Pity.restoreState(policy, saved)
			equal(restored.pulls, 5)
			equal(restored.remainingPool, nil)
			equal(Pity.roll(policy, restored, 0).wasHardPity, true)
			equal(restored.pulls, 0)
			equal(saved.pulls, 5)
		end
	end)

	test("restore keeps missing and exhausted knockout pools distinct", function()
		for _, refill in { true, false } do
			local policy = Pity.knockout({ pool = { "Gold", "Gem" }, autoRefill = refill })
			for _, state in { Pity.restoreState(policy, nil), Pity.restoreState(policy, { pulls = 4 }) } do
				equalArray(assert(state.remainingPool, "expected full pool"), { "Gold", "Gem" })
			end
			equal(Pity.restoreState(policy, { pulls = 4 }).pulls, 4)

			local exhausted = Pity.restoreState(policy, { pulls = 4, remainingPool = {} })
			equalArray(assert(exhausted.remainingPool, "expected exhausted pool"), {})
			equal(exhausted.pulls, 4)
			if refill then
				local result = Pity.rollKnockout(policy, exhausted, Prng.new(42))
				equal(result.refilled, true)
				equal(result.remaining, 1)
			else
				expectError("autoRefill is disabled", function()
					Pity.rollKnockout(policy, exhausted, Prng.new(42))
				end)
			end
		end
	end)

	test("restore preserves knockout order and duplicate entries in a writable copy", function()
		local policy = Pity.knockout({ pool = { "Gold", "Gem", "Gold", "Pet" } })
		local savedPool = table.freeze({ "Gem", "Gold", "Gold" })
		local saved = table.freeze({ pulls = 1, remainingPool = savedPool })
		local state = Pity.restoreState(policy, saved)
		local pool = assert(state.remainingPool, "expected restored pool")
		assert(pool ~= savedPool, "expected a copied pool")
		equalArray(pool, { "Gem", "Gold", "Gold" })
		local result = Pity.rollKnockout(policy, state, Prng.new(42))
		equal(result.remaining, 2)
		equal(state.pulls, 2)
		equalArray(savedPool, { "Gem", "Gold", "Gold" })
		equal(saved.pulls, 1)
	end)

	test("restore rejects malformed snapshots and invalid pull counts", function()
		local policy = Pity.hard({ hardLimit = 5 })
		expectError("saved pity state must be a table", function()
			Pity.restoreState(policy, false)
		end)
		expectError("saved pity pulls", function()
			Pity.restoreState(policy, {})
		end)
		for _, pulls in { -1, 1.5, math.huge, 0 / 0, 2 ^ 53, "4", false } do
			expectError("saved pity pulls", function()
				Pity.restoreState(policy, { pulls = pulls })
			end)
		end
		equal(Pity.restoreState(policy, { pulls = 2 ^ 53 - 1 }).pulls, 2 ^ 53 - 1)
	end)

	test("restore rejects knockout pools with invalid shape, names, or counts", function()
		local policy = Pity.knockout({ pool = { "Gold", "Gold", "Gem" } })
		for _, pool in { "Gold", { 42 }, { [1] = "Gold", [3] = "Gem" }, { extra = "Gold" } } do
			expectError("saved remainingPool must be a dense array of strings", function()
				Pity.restoreState(policy, { pulls = 1, remainingPool = pool })
			end)
		end
		for _, pool in { { "Pet" }, { "Gold", "Gold", "Gold" } } do
			expectError("saved remainingPool contains entries outside the knockout policy pool", function()
				Pity.restoreState(policy, { pulls = 1, remainingPool = pool })
			end)
		end
		expectError("saved remainingPool is only valid for knockout", function()
			Pity.restoreState(Pity.hard({ hardLimit = 3 }), { pulls = 1, remainingPool = {} })
		end)
	end)
end
