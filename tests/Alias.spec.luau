--!strict

local Alias = require("@src/Alias")
local Prng = require("@src/Prng")
local Test = require("./Test")

local equal = Test.equal
local equalArray = Test.equalArray
local expectError = Test.expectError

local function expectDistribution(weights: { number })
	local sampler = Alias.new(weights)
	local mass = table.create(sampler.count, 0)
	for index = 1, sampler.count do
		local probability = sampler.prob[index]
		local alternate = sampler.alias[index]
		assert(probability >= 0 and probability <= 1, "invalid alias probability")
		assert(alternate >= 1 and alternate <= sampler.count and alternate % 1 == 0, "invalid alias index")
		mass[index] += probability / sampler.count
		mass[alternate] += (1 - probability) / sampler.count
	end

	for index, weight in weights do
		assert(math.abs(mass[index] - weight / sampler.totalWeight) < 1e-12, "alias mass differs from weight share")
		assert(math.abs(mass[index] - sampler.chances[index]) < 1e-15, "reported mass differs from alias table")
		if weight == 0 then
			equal(mass[index], 0)
		end
	end
end

return function(test: Test.Case)
	test("alias table reconstructs uniform and weighted distributions", function()
		for _, weights in { { 9 }, { 1, 1, 1, 1 }, { 1, 3, 6 }, { 0.1, 0, 0.7, 0.2 }, { 0, 1, 0, 0 } } do
			expectDistribution(weights)
		end
	end)

	test("alias table handles the smallest positive floating-point weights", function()
		local tiny = 2 ^ -1074
		assert(tiny > 0, "expected a positive subnormal number")
		expectDistribution({ tiny, 0, tiny * 2 })
	end)

	test("alias table handles large finite weights and uneven magnitudes", function()
		expectDistribution({ 1e307, 2e307, 0, 3e307 })
		expectDistribution({ 1e-100, 1e100, 0, 1e80 })
	end)

	test("alias reports count and total weight, with frozen lookup tables", function()
		local weights = { 1, 2, 4 }
		local sampler = Alias.new(weights)
		equal(sampler.count, 3)
		equal(sampler.totalWeight, 7)
		assert(table.isfrozen(sampler.prob), "expected frozen probabilities")
		assert(table.isfrozen(sampler.alias), "expected frozen alias indices")
		local rng = Prng.new(42)
		local control = Alias.new({ 1, 2, 4 })
		local replay = Prng.new(42)
		weights[1] = 1_000
		for _ = 1, 64 do
			equal(sampler:sampleIndex(rng), control:sampleIndex(replay))
		end
	end)

	test("alias rejects empty, all-zero, invalid, and overflowing weights", function()
		expectError("weights array cannot be empty", function()
			Alias.new({})
		end)
		expectError("Total weight must be greater than 0", function()
			Alias.new({ 0, 0, 0 })
		end)
		for _, weight in { -1, math.huge, -math.huge, 0 / 0, "1", false } do
			expectError("Weights must be finite numbers >= 0", function()
				Alias.new({ 1, weight :: any })
			end)
		end
		expectError("Total weight must be finite", function()
			Alias.new({ 1e308, 1e308 })
		end)
	end)

	test("alias rejects sparse arrays and non-array weight keys", function()
		expectError("Alias weights must be a dense array", function()
			Alias.new({ [1] = 1, [3] = 2 })
		end)
		expectError("Alias weights must be a dense array", function()
			Alias.new({ [1] = 1, [1.5] = 2 })
		end)
	end)

	test("a singleton sampler leaves the injected RNG unchanged", function()
		local sampler = Alias.new({ 4 })
		local rng = Prng.new(42)
		local state = rng:getState()
		equal(sampler:sampleIndex(rng), 1)
		equalArray(rng:getState(), state)
		equal(sampler:sampleIndex(), 1)
	end)

	test("zero-weight entries are never drawn, including at zero and maximum RNG output", function()
		local rng = Prng.new(42)
		local sampler = Alias.new({ 0, 3, 0 })
		rng:setState({ 1, 0, 0, 0 })
		equal(sampler:sampleIndex(rng), 2)
		rng:setState({ 1, 0x831C71C7, 0, 0 })
		equal(sampler:sampleIndex(rng), 2)
		for _ = 1, 128 do
			equal(sampler:sampleIndex(rng), 2)
		end
	end)

	test("alias draws reproduce with the same seed and leave streams in the same state", function()
		local sampler = Alias.new({ 1, 4, 2, 0, 6 })
		local rng = Prng.new(42)
		local replay = Prng.new(42)
		for _ = 1, 128 do
			equal(sampler:sampleIndex(rng), sampler:sampleIndex(replay))
		end
		equalArray(rng:getState(), replay:getState())
	end)

	test("weighted alias draws follow the expected distribution for a fixed seed", function()
		local sampler = Alias.new({ 10, 0, 30, 60 })
		local rng = Prng.new(2026)
		local counts = table.create(4, 0)
		for _ = 1, 50_000 do
			counts[sampler:sampleIndex(rng)] += 1
		end
		equal(counts[2], 0)
		for index, expected in { 5_000, 0, 15_000, 30_000 } do
			assert(math.abs(counts[index] - expected) < 500, "unexpected weighted sampling frequency")
		end
	end)

	test("map sampler keeps key-to-weight alignment and copies the input map", function()
		local weights: { [string]: number } = { Gold = 1, Gem = 3, Pet = 0 }
		local sampler = Alias.fromMap(weights)
		assert(table.isfrozen(sampler), "expected a frozen map sampler")
		assert(table.isfrozen(sampler.keys), "expected frozen sampler keys")
		equal(sampler.sampler.totalWeight, 4)
		equal(#sampler.keys, 3)
		weights.Gold = 0
		weights.Pet = 100

		local rng = Prng.new(2026)
		local counts = { Gold = 0, Gem = 0, Pet = 0 } :: { [string]: number }
		for _ = 1, 20_000 do
			local key = sampler:sample(rng)
			counts[key] += 1
		end
		equal(counts.Pet, 0)
		assert(math.abs(counts.Gem - 15_000) < 350, "unexpected map sampling frequency")
	end)

	test("map sampling supports non-string keys by identity", function()
		local item = {}
		local sampler = Alias.fromMap({ [item] = 2 })
		equal(sampler:sample(Prng.new(42)), item)
		equal(Alias.fromMap({ [false] = 1, [true] = 0 }):sample(), false)
	end)

	test("map sampler rejects empty and invalid maps", function()
		expectError("weights array cannot be empty", function()
			Alias.fromMap({})
		end)
		expectError("Total weight must be greater than 0", function()
			Alias.fromMap({ Gold = 0, Gem = 0 })
		end)
		expectError("Weights must be finite numbers >= 0", function()
			Alias.fromMap({ Gold = 1, Gem = -1 })
		end)
	end)
end
