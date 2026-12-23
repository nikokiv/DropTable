--!strict

local Prng = require("@src/Prng")
local Test = require("./Test")

local equal = Test.equal
local equalArray = Test.equalArray
local expectError = Test.expectError

local UINT32_SIZE = 0x100000000
local UINT32_MAX = UINT32_SIZE - 1
local MAX_SAFE_INTEGER = 2 ^ 53 - 1

return function(test: Test.Case)
	test("explicit state matches the xoshiro128** 1.1 reference vector", function()
		-- Generated from https://prng.di.unimi.it/xoshiro128starstar.c with s = {1, 2, 3, 4}.
		local expected = {
			0x00002D00,
			0x00000000,
			0x005A7080,
			0x04389D80,
			0x79199D9B,
			0x61963B24,
			0x4CB9B57A,
			0xDE9D7431,
			0xDE458F35,
			0xFDCE1A54,
		}
		local rng = Prng.new(0)
		rng:setState({ 1, 2, 3, 4 })
		for _, word in expected do
			equal(rng:nextUint32(), word)
		end
	end)

	test("high state words match the reference vector through overflow", function()
		local rng = Prng.new(0)
		rng:setState({ UINT32_MAX, UINT32_MAX, UINT32_MAX, UINT32_MAX })
		for _, word in { 0xFFFFEDF7, 0xFFFFEDF7, 0xFFD30477, 0x002CE980, 0x59FFE980, 0x0EB3E980 } do
			equal(rng:nextUint32(), word)
		end
	end)

	test("seed expansion matches fixed vectors at zero, 42, and the uint32 maximum", function()
		local vectors = {
			{ seed = 0, state = { 0x92CA2F0E, 0x3CD6E3F3, 0x1B147DCC, 0x4C081DBF }, first = 0xE308DC58 },
			{ seed = 42, state = { 0x3805EA2C, 0xEB5CD984, 0x1327AACB, 0xC5BA443D }, first = 0xA91E1CAC },
			{ seed = UINT32_MAX, state = { 0x36DEB503, 0xFC2FB9B6, 0x2994C1B5, 0x6A06E134 }, first = 0x31D28326 },
		}
		for _, vector in vectors do
			local rng = Prng.new(vector.seed)
			equalArray(rng:getState(), vector.state)
			equal(rng:nextUint32(), vector.first)
		end
	end)

	test("explicit seeds floor fractions and wrap modulo 2^32", function()
		local cases = {
			{ 42.75, 42 },
			{ -0.25, UINT32_MAX },
			{ -1, UINT32_MAX },
			{ UINT32_SIZE, 0 },
			{ UINT32_SIZE + 42.75, 42 },
			{ -UINT32_SIZE + 42, 42 },
			{ MAX_SAFE_INTEGER, UINT32_MAX },
		}
		for _, pair in cases do
			equalArray(Prng.new(pair[1]):getState(), Prng.new(pair[2]):getState())
		end
	end)

	test("invalid seeds report a finite-number error", function()
		for _, seed in { 0 / 0, math.huge, -math.huge, "42", false } do
			expectError("seed must be a finite number", function()
				Prng.new(seed :: any)
			end)
		end
	end)

	test("equal seeds replay independently and different seeds start in different states", function()
		local first = Prng.new(42)
		local second = Prng.new(42)
		local other = Prng.new(43)
		assert(first ~= second, "expected a fresh RNG instance for the same seed")
		local openingDraw = first:nextUint32()
		assert(openingDraw ~= other:nextUint32(), "expected different opening draws for seeds 42 and 43")
		equal(second:nextUint32(), openingDraw)
		for _ = 1, 128 do
			local expected = first:nextUint32()
			other:nextUint32()
			equal(second:nextUint32(), expected)
		end
	end)

	test("an omitted seed creates a usable stream", function()
		local first = Prng.new()
		local second = Prng.new()
		assert(first ~= second, "expected a fresh RNG instance for each call")
		local snapshot = first:getState()
		second:setState(snapshot)
		equal(first:nextUint32(), second:nextUint32())
	end)

	test("raw draws stay within the uint32 range", function()
		local rng = Prng.new(2026)
		for _ = 1, 4096 do
			local word = rng:nextUint32()
			assert(word >= 0 and word <= UINT32_MAX, "raw draw is outside the uint32 range")
			equal(word, math.floor(word))
		end
	end)

	test("float draws scale one raw draw into [0, 1)", function()
		local rng = Prng.new(42)
		local raw = Prng.new(42)
		for _ = 1, 256 do
			equal(rng:nextFloat(), raw:nextUint32() / UINT32_SIZE)
		end

		rng:setState({ 1, 0, 0, 0 })
		equal(rng:nextFloat(), 0)
		rng:setState({ 1, 0x831C71C7, 0, 0 }) -- Produces UINT32_MAX on the next draw.
		equal(rng:nextFloat(), 1 - 1 / UINT32_SIZE)
	end)

	test("singleton ranges return their bound without advancing the stream", function()
		local rng = Prng.new(42)
		local snapshot = rng:getState()
		for _, bound in { -MAX_SAFE_INTEGER, -17, 0, 17, MAX_SAFE_INTEGER } do
			equal(rng:nextInt(bound, bound), bound)
		end
		equalArray(rng:getState(), snapshot)
	end)

	test("integer ranges include both endpoints", function()
		local rng = Prng.new(42)
		for _, bounds in { { -9, -5 }, { -3, 3 }, { 3, 10 }, { -1, 0 } } do
			local min, max = bounds[1], bounds[2]
			local seenMin, seenMax = false, false
			for _ = 1, 128 do
				local value = rng:nextInt(min, max)
				assert(value >= min and value <= max, "integer draw is outside the requested range")
				equal(value, math.floor(value))
				seenMin = seenMin or value == min
				seenMax = seenMax or value == max
			end
			assert(seenMin and seenMax, "expected both endpoints")
		end
	end)

	test("integer sampling rejects a masked draw outside the requested range", function()
		local rng = Prng.new(0)
		local raw = Prng.new(0)
		rng:nextUint32()
		rng:nextUint32()
		raw:nextUint32()
		raw:nextUint32()
		equal(bit32.band(raw:nextUint32(), 7), 7)
		equal(bit32.band(raw:nextUint32(), 7), 3)
		equal(rng:nextInt(10, 14), 13)
		equalArray(rng:getState(), raw:getState())
	end)

	test("full-width integer ranges consume the entire uint32 draw", function()
		for _, min in { 0, -0x80000000, -MAX_SAFE_INTEGER, MAX_SAFE_INTEGER - UINT32_MAX } do
			local max = min + UINT32_MAX
			local rng = Prng.new(42)
			local raw = Prng.new(42)
			for _ = 1, 32 do
				equal(rng:nextInt(min, max), min + raw:nextUint32())
			end
			rng:setState({ 1, 0, 0, 0 })
			equal(rng:nextInt(min, max), min)
			rng:setState({ 1, 0x831C71C7, 0, 0 })
			equal(rng:nextInt(min, max), max)
		end
	end)

	test("invalid integer bounds leave the stream unchanged", function()
		local rng = Prng.new(42)
		local snapshot = rng:getState()
		for _, invalid in { 0.5, -0.5, 0 / 0, math.huge, -math.huge, MAX_SAFE_INTEGER + 1, -MAX_SAFE_INTEGER - 1, "0" } do
			expectError("safe integers", function()
				rng:nextInt(invalid :: any, 0)
			end)
			expectError("safe integers", function()
				rng:nextInt(0, invalid :: any)
			end)
		end
		expectError("min must be <= max", function()
			rng:nextInt(1, 0)
		end)
		expectError("more than 2^32 values", function()
			rng:nextInt(0, UINT32_SIZE)
		end)
		expectError("more than 2^32 values", function()
			rng:nextInt(-MAX_SAFE_INTEGER, MAX_SAFE_INTEGER)
		end)
		equalArray(rng:getState(), snapshot)
	end)

	test("a non-power-of-two integer range has balanced frequencies for a fixed seed", function()
		local rng = Prng.new(2026)
		local counts = table.create(7, 0)
		for _ = 1, 70_000 do
			local index = rng:nextInt(1, #counts)
			counts[index] += 1
		end
		for _, count in counts do
			assert(math.abs(count - 10_000) < 500, "unexpected bucket count: " .. count)
		end
	end)

	test("snapshot and restore replay mixed draws and copy the state words", function()
		local rng = Prng.new(0)
		rng:nextUint32()
		local snapshot = rng:getState()
		local raw = rng:nextUint32()
		local float = rng:nextFloat()
		local integer = rng:nextInt(-8, 24)

		local restored = Prng.new(42)
		restored:setState(snapshot)
		snapshot[1] = 0
		local copy = restored:getState()
		copy[2] = 0
		equal(restored:nextUint32(), raw)
		equal(restored:nextFloat(), float)
		equal(restored:nextInt(-8, 24), integer)
		equalArray(restored:getState(), rng:getState())
	end)

	test("malformed snapshots are rejected atomically", function()
		local rng = Prng.new(42)
		local snapshot = rng:getState()
		for _, invalid in { {}, { 1, 2, 3 }, { 1, 2, 3, 4, 5 }, false } do
			expectError("Invalid PRNG state length", function()
				rng:setState(invalid :: any)
			end)
			equalArray(rng:getState(), snapshot)
		end

		for _, invalid in { -1, 0.5, UINT32_SIZE, 0 / 0, math.huge, -math.huge, "4", false } do
			expectError("unsigned 32-bit integers", function()
				rng:setState({ 1, 2, 3, invalid :: any })
			end)
			equalArray(rng:getState(), snapshot)
		end

		expectError("Invalid PRNG state length", function()
			rng:setState({ [1] = 1, [3] = 3, [4] = 4 })
		end)
		expectError("Invalid PRNG state index", function()
			local invalid = { 1, 2, 3, 4 } :: any
			invalid.extra = 5
			rng:setState(invalid)
		end)
		expectError("cannot be all zeros", function()
			rng:setState({ 0, 0, 0, 0 })
		end)
		equalArray(rng:getState(), snapshot)
	end)
end
