--!strict

local Limits = require("./Limits")

--[=[
	A custom curve overrides softStep. Return a target chance from 0 to 1 and keep the function free of side effects.
	Non-pity rows with positive weight share any leftover chance. If there are no such rows, or if the
	targets exceed 100%, positive targets are normalized proportionally. With no positive weights after
	adjustment, the draw is an implicit miss.

	When several hard guarantees are due, the guarantee that has been waiting longest goes first.
	For guarantees due for the same number of rolls, the lowest available base entry weight wins,
	with ties resolved in declaration order. Entries with no stock left are ineligible.

	@interface PityConfig
	@within DropTable
	.hardAt number -- The pull on which the entry or group's hard guarantee becomes due.
	.softStart number? -- First boosted pull, before hardAt.
	.softStep number? -- Chance added per soft pull, as a fraction.
	.curve ((pull: number, baseChance: number) -> number)? -- Custom target chance for each soft pull.
]=]
export type PityConfig = {
	read hardAt: number,
	read softStart: number?,
	read softStep: number?,
	read curve: ((pull: number, baseChance: number) -> number)?,
}

local Pity = {}

local function isPull(value: unknown): boolean
	return type(value) == "number" and value >= 1 and value <= Limits.maxPulls and value % 1 == 0
end

function Pity.compile(config: PityConfig): PityConfig
	assert(type(config) == "table", "DropTable pity must be a table")
	assert(isPull(config.hardAt), "DropTable hardAt must be a positive safe integer")
	local start, step, curve = config.softStart, config.softStep, config.curve
	if start == nil then
		assert(step == nil and curve == nil, "DropTable soft pity requires softStart")
	else
		assert(isPull(start) and start < config.hardAt, "DropTable softStart must be a positive integer before hardAt")
		assert(step == nil or (type(step) == "number" and step >= 0 and step <= 1), "softStep must be between 0 and 1")
		assert(curve == nil or type(curve) == "function", "curve must be a function")
	end
	return table.freeze({ hardAt = config.hardAt, softStart = start, softStep = step, curve = curve })
end

function Pity.sameConfig(a: PityConfig, b: PityConfig): boolean
	return a.hardAt == b.hardAt and a.softStart == b.softStart and a.softStep == b.softStep and a.curve == b.curve
end

function Pity.nextChance(config: PityConfig, misses: number, baseChance: number): number
	local pull = math.min(misses + 1, Limits.maxPulls)
	if pull >= config.hardAt then
		return 1
	end
	local start = config.softStart
	if start == nil or pull < start then
		return baseChance
	end
	if config.curve then
		local chance = config.curve(pull, baseChance)
		assert(type(chance) == "number" and chance == chance, "pity curve must return a number other than NaN")
		return math.clamp(chance, 0, 1)
	end

	local elapsed = pull - start + 1
	if config.softStep ~= nil then
		return math.clamp(baseChance + config.softStep * elapsed, 0, 1)
	end
	-- Reserve the final step for hard pity, even when rounding would produce 1.
	local ramp = config.hardAt - start + 1
	local chance = baseChance + ((1 - baseChance) / ramp) * elapsed
	return math.min(chance, math.max(baseChance, 1 - 2 ^ -53))
end

return Pity
