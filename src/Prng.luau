--!strict
--!native

--[=[
	@class Prng
	A seedable xoshiro128** random stream. Access the constructor through DropTable.Prng.
]=]
local Prng = {}
Prng.__index = Prng

local UINT32_SIZE = 0x100000000
local UINT32_MAX = UINT32_SIZE - 1
local MAX_SAFE_INTEGER = 2 ^ 53 - 1

export type Prng = {
	_s0: number,
	_s1: number,
	_s2: number,
	_s3: number,
	nextUint32: (self: Prng) -> number,
	read nextFloat: (self: Prng) -> number,
	read testChance: (self: Prng, chance: number) -> boolean,
	read nextInt: (self: Prng, min: number, max: number) -> number,
	getState: (self: Prng) -> { number },
	setState: (self: Prng, state: { number }) -> (),
}

-- Exact 32-bit unsigned multiplication (only needed for 32-bit x 32-bit constants in SplitMix32)
local function mul32(a: number, b: number): number
	local aLo = bit32.band(a, 0xFFFF)
	local aHi = bit32.rshift(a, 16)
	local bLo = bit32.band(b, 0xFFFF)
	local bHi = bit32.rshift(b, 16)

	local lo = aLo * bLo
	local mid = aHi * bLo + aLo * bHi
	return bit32.band(lo + bit32.lshift(bit32.band(mid, 0xFFFF), 16), UINT32_MAX)
end

-- Expands a single 32-bit seed into well-distributed state words
local function splitMix32(state: number): (number, number)
	state = bit32.band(state + 0x9E3779B9, UINT32_MAX)
	local z = state
	z = bit32.bxor(z, bit32.rshift(z, 16))
	z = mul32(z, 0x85EBCA6B)
	z = bit32.bxor(z, bit32.rshift(z, 13))
	z = mul32(z, 0xC2B2AE35)
	z = bit32.bxor(z, bit32.rshift(z, 16))
	return state, z
end

-- Draw two 16-bit words so both runtimes can supply a full unsigned 32-bit seed.
local function defaultSeed(): number
	if Random then
		local rng = Random.new()
		return rng:NextInteger(0, 0xFFFF) * 0x10000 + rng:NextInteger(0, 0xFFFF)
	end
	return math.random(0, 0xFFFF) * 0x10000 + math.random(0, 0xFFFF)
end

--[=[
	@function new
	@within Prng
	@param seed number? -- A finite number, floored and wrapped to 32 bits. Omit for automatic seeding.
	@return Prng -- An independent random stream.
]=]
function Prng.new(seed: number?): Prng
	assert(seed == nil or (type(seed) == "number" and math.abs(seed) < math.huge), "seed must be a finite number")
	local s = if seed == nil then defaultSeed() else math.floor(seed) % UINT32_SIZE
	local _, s0, s1, s2, s3
	s, s0 = splitMix32(s)
	s, s1 = splitMix32(s)
	s, s2 = splitMix32(s)
	_, s3 = splitMix32(s)

	-- Guard against the invalid all-zero state
	if s0 == 0 and s1 == 0 and s2 == 0 and s3 == 0 then
		s0 = 1
	end

	return (setmetatable({
		_s0 = s0,
		_s1 = s1,
		_s2 = s2,
		_s3 = s3,
	}, Prng) :: unknown) :: Prng
end

--[=[
	@method nextUint32
	@within Prng
	@return number -- An unsigned 32-bit random integer.
]=]
function Prng.nextUint32(self: Prng): number
	local s1 = self._s1
	-- Safe native float multiplication: max value is (2^32 - 1) * 9 < 2^36 << 2^53
	local scrambled = bit32.lrotate(bit32.band(s1 * 5, UINT32_MAX), 7)
	local result = bit32.band(scrambled * 9, UINT32_MAX)

	local t = bit32.lshift(s1, 9)

	self._s2 = bit32.bxor(self._s2, self._s0)
	self._s3 = bit32.bxor(self._s3, s1)
	self._s1 = bit32.bxor(s1, self._s2)
	self._s0 = bit32.bxor(self._s0, self._s3)

	self._s2 = bit32.bxor(self._s2, t)
	self._s3 = bit32.lrotate(self._s3, 11)

	return result
end

-- Fast uniform float in [0, 1) using a single 32-bit draw (2^-32 resolution)
--[=[
	@method nextFloat
	@within Prng
	@return number -- A random number in the range [0, 1).
]=]
function Prng.nextFloat(self: Prng): number
	return self:nextUint32() / UINT32_SIZE
end

-- Compare against the binary digits of the chance, drawing another word only
-- when the current word lands in the bucket containing the threshold.
--[=[
	@method testChance
	@within Prng
	@param chance number -- A probability from 0 to 1.
	@return boolean -- Whether the random draw hit.
]=]
function Prng.testChance(self: Prng, chance: number): boolean
	while chance > 0 and chance < 1 do
		local scaled = chance * UINT32_SIZE
		local threshold = math.floor(scaled)
		local draw = self:nextUint32()
		if draw ~= threshold then
			return draw < threshold
		end
		chance = scaled - threshold
	end
	return chance == 1
end

local function isSafeInteger(value: number): boolean
	return type(value) == "number" and math.abs(value) <= MAX_SAFE_INTEGER and math.floor(value) == value
end

-- Unbiased integer in [min, max] using bitmask rejection sampling.
-- Bounds must be safe integers and the inclusive range can contain up to 2^32 values.
--[=[
	@method nextInt
	@within Prng
	@param min number -- Inclusive minimum safe integer.
	@param max number -- Inclusive maximum safe integer. The range can contain up to 2^32 values.
	@return number -- An unbiased integer in the range.
]=]
function Prng.nextInt(self: Prng, min: number, max: number): number
	assert(isSafeInteger(min) and isSafeInteger(max), "min and max must be safe integers")
	assert(min <= max, "min must be <= max")

	local range = max - min + 1
	assert(range <= UINT32_SIZE, "integer range cannot contain more than 2^32 values")
	if range == 1 then
		return min
	end

	local mask = bit32.rshift(UINT32_MAX, bit32.countlz(range - 1))

	while true do
		local candidate = bit32.band(self:nextUint32(), mask)
		if candidate < range then
			return min + candidate
		end
	end
end

-- Returns the 4 internal 32-bit state integers for DataStore persistence
--[=[
	@method getState
	@within Prng
	@return {number} -- A copy of the four unsigned state words.
]=]
function Prng.getState(self: Prng): { number }
	return { self._s0, self._s1, self._s2, self._s3 }
end

-- Restores internal state from a saved state array
--[=[
	@method setState
	@within Prng
	@param state {number} -- A state array from Prng:getState().
]=]
function Prng.setState(self: Prng, state: { number })
	assert(type(state) == "table" and rawlen(state) == 4, "Invalid PRNG state length")
	for index, word in next, state do
		assert(type(index) == "number" and index >= 1 and index <= 4 and index % 1 == 0, "Invalid PRNG state index")
		assert(
			isSafeInteger(word) and word >= 0 and word <= UINT32_MAX,
			"PRNG state words must be unsigned 32-bit integers"
		)
	end
	local s0, s1, s2, s3 = state[1], state[2], state[3], state[4]
	assert(s0 ~= nil and s1 ~= nil and s2 ~= nil and s3 ~= nil, "Invalid PRNG state length")
	assert(s0 ~= 0 or s1 ~= 0 or s2 ~= 0 or s3 ~= 0, "PRNG state cannot be all zeros")
	self._s0 = s0
	self._s1 = s1
	self._s2 = s2
	self._s3 = s3
end

return table.freeze(Prng)
