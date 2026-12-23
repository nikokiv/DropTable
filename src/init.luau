--!strict

local Pity = require("@self/Pity")
local Prng = require("@self/Prng")
local Tables = require("@self/DropTable")

export type Entry<T> = Tables.Entry<T>
export type Options = Tables.Options
export type DropTable<T> = Tables.DropTable<T>
export type RollResult<T> = Tables.RollResult<T>
export type RollFailure = Tables.RollFailure
export type RewardRate<T> = Tables.RewardRate<T>

--[=[
	@class DropTable
	Utilities for random rolls and loot generation.
]=]

--- @prop Pity Pity
--- @within DropTable
--- Create pity policies, roll rewards, preview progress, and load saved state through [Pity].

--[=[
	Creates an independent `Xoshiro128**` random stream. Pass the same seed to replay
	a sequence of draws, or omit the seed for automatic seeding.

	```lua
	local rng = DropTable.newRandom(42)
	local roll = rng:nextInt(1, 100)
	```

	@function newRandom
	@within DropTable
	@param seed number? -- An optional finite seed. It is floored and wrapped modulo 2^32.
	@return Prng -- A stream with nextUint32, nextFloat, nextInt, getState, and setState methods.
]=]
return {
	new = Tables.new,
	newRandom = Prng.new,
	Pity = Pity,
}
