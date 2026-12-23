--!strict
--!native

local Prng = require("./Prng")

export type Prng = Prng.Prng

export type AliasSampler = {
	count: number,
	totalWeight: number,
	read prob: { read [number]: number },
	read alias: { read [number]: number },
	read chances: { read [number]: number },
	read sampleIndex: (self: AliasSampler, rng: Prng?) -> number,
}

export type MapSampler<T> = {
	read sampler: AliasSampler,
	read keys: { read [number]: T },
	read sample: (self: MapSampler<T>, rng: Prng?) -> T,
}

local Alias = {}
Alias.__index = Alias

-- Builds a Vose alias table in O(n) for O(1) draws.
function Alias.new(weights: { number }): AliasSampler
	local n = rawlen(weights)
	assert(n > 0, "Alias weights array cannot be empty")

	local totalWeight = 0
	local weightCount = 0
	for index, w in next, weights do
		assert(
			type(index) == "number" and index >= 1 and index <= n and index % 1 == 0,
			"Alias weights must be a dense array"
		)
		assert(type(w) == "number" and w >= 0 and w == w and w < math.huge, "Weights must be finite numbers >= 0")
		totalWeight += w
		weightCount += 1
	end
	assert(weightCount == n, "Alias weights must be a dense array")
	assert(totalWeight > 0, "Total weight must be greater than 0")
	assert(totalWeight < math.huge, "Total weight must be finite")

	local prob = table.create(n, 0)
	local alias = table.create(n, 1)
	local scaled = table.create(n, 0)

	local small = table.create(n, 0)
	local large = table.create(n, 0)
	local smallTop = 0
	local largeTop = 0

	local scale = n / totalWeight
	for i = 1, n do
		-- Divide first when a tiny total makes the shared multiplier overflow.
		local p = if scale < math.huge then weights[i] * scale else (weights[i] / totalWeight) * n
		scaled[i] = p
		if p < 1 then
			smallTop += 1
			small[smallTop] = i
		else
			largeTop += 1
			large[largeTop] = i
		end
	end

	while smallTop > 0 and largeTop > 0 do
		local s = small[smallTop]
		smallTop -= 1

		local l = large[largeTop]
		largeTop -= 1

		prob[s] = scaled[s]
		alias[s] = l

		local remainder = (scaled[l] - 1) + scaled[s]
		scaled[l] = remainder

		if remainder < 1 then
			smallTop += 1
			small[smallTop] = l
		else
			largeTop += 1
			large[largeTop] = l
		end
	end

	-- Stabilize remaining entries against floating-point drift
	while largeTop > 0 do
		local l = large[largeTop]
		largeTop -= 1
		prob[l] = 1
	end

	while smallTop > 0 do
		local s = small[smallTop]
		smallTop -= 1
		prob[s] = 1
	end

	-- Report the mass actually represented by the finished lookup table.
	local chances = table.create(n, 0)
	for i = 1, n do
		local alternate = alias[i]
		chances[i] += prob[i]
		chances[alternate] += 1 - prob[i]
	end
	for i = 1, n do
		chances[i] /= n
	end

	return setmetatable({
		count = n,
		totalWeight = totalWeight,
		prob = table.freeze(prob),
		alias = table.freeze(alias),
		chances = table.freeze(chances),
	}, Alias)
end

-- Choose an unbiased column, then sample its threshold independently.
function Alias.sampleIndex(self: AliasSampler, rng: Prng?): number
	local n = self.count
	if n == 1 then
		return 1
	end

	local prng = rng or Prng.new()
	local index = prng:nextInt(1, n)
	if Prng.testChance(prng, self.prob[index]) then
		return index
	end

	return self.alias[index]
end

-- Convenience wrapper for sampling directly from a { [item]: weight } dictionary
function Alias.fromMap<T>(weightMap: { [T]: number }): MapSampler<T>
	local keys: { T } = {}
	local weights: { number } = {}

	for key, weight in weightMap do
		table.insert(keys, key)
		table.insert(weights, weight)
	end

	local sampler = Alias.new(weights)
	local frozenKeys = table.freeze(keys)

	return table.freeze({
		sampler = sampler,
		keys = frozenKeys,
		sample = function(_self: MapSampler<T>, rng: Prng?): T
			local idx = sampler:sampleIndex(rng)
			return frozenKeys[idx]
		end,
	})
end

return Alias
