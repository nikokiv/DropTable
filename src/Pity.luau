--!strict
--!native

local Knockout = require("./Knockout")
local Limits = require("./Limits")
local Prng = require("./Prng")

export type Prng = Prng.Prng

export type PityCurve = (pullCount: number, baseChance: number) -> number

export type HardConfig = {
	read hardLimit: number,
	read resetOnHit: boolean?,
	read resetOnGuarantee: boolean?,
	read baseChance: number?,
}

export type SoftConfig = {
	read softStart: number,
	read hardLimit: number,
	read softStep: number?,
	read curve: PityCurve?,
	read resetOnHit: boolean?,
	read resetOnGuarantee: boolean?,
	read baseChance: number?,
}

type TicketSource = { read [number]: string } | "Entries"

type KnockoutConfigWithRefill<Refill> = {
	read pool: TicketSource,
	read autoRefill: Refill,
}

export type KnockoutConfig = KnockoutConfigWithRefill<boolean?>

export type HardPityPolicy = {
	read kind: "Hard",
	read hardLimit: number,
	read resetOnHit: boolean,
	read resetOnGuarantee: boolean?,
	read baseChance: number?,
}

export type SoftPityPolicy = {
	read kind: "Soft",
	read softStart: number,
	read hardLimit: number,
	read softStep: number?,
	read curve: PityCurve?,
	read resetOnHit: boolean,
	read resetOnGuarantee: boolean?,
	read baseChance: number?,
}

export type KnockoutPolicy<Refill = boolean> = {
	read kind: "Knockout",
	read pool: { read [number]: string },
	read autoRefill: Refill,
}

export type PityPolicy = HardPityPolicy | SoftPityPolicy | KnockoutPolicy

--[=[
	@interface PityState
	@within Pity
	.pulls number -- Rolls completed since the last reset. For knockout, this includes previous pool cycles.
	.remainingPool {string}? -- Knockout entries available to draw. An empty array means the pool is exhausted.

	A mutable record for one player's progress with one policy. Its contents can be saved to a DataStore.
]=]
export type PityState = {
	pulls: number,
	remainingPool: { string }?,
}

--[=[
	@interface RollResult
	@within Pity
	.hit boolean -- Whether the roll awarded the target reward.
	.wasHardPity boolean -- Whether the pull reached or passed the hard limit.
	.pullsBeforeReset number -- The pull number for this roll, even if the hit reset progress.
]=]
export type RollResult = {
	hit: boolean,
	wasHardPity: boolean,
	pullsBeforeReset: number,
}

--[=[
	@interface KnockoutResult
	@within Pity
	.item string -- The entry drawn from the pool.
	.remaining number -- Entries left after the draw.
	.refilled boolean -- Whether the draw first refilled an exhausted pool.
]=]
export type KnockoutResult = Knockout.Result

--[=[
	@interface ChancePreview
	@within Pity
	.kind "Hard"|"Soft" -- The policy kind.
	.nextChance number -- Effective chance of a hit on the next pull, from 0 to 1.
	.pullsUntilHardPity number -- Pulls needed to reach the hard limit, including the guaranteed pull.
	.nextIsHardPity boolean -- Whether the next pull will reach or pass the hard limit.
]=]
export type ChancePreview = {
	kind: "Hard" | "Soft",
	nextChance: number,
	pullsUntilHardPity: number,
	nextIsHardPity: boolean,
}

--[=[
	@interface KnockoutPreview
	@within Pity
	.kind "Knockout" -- The policy kind.
	.remaining number -- Entries left in the current cycle before any refill.
	.willRefill boolean -- Whether the next draw will refill an exhausted pool.
	.canRoll boolean -- Whether the next draw has entries available or can refill.
]=]
export type KnockoutPreview = {
	kind: "Knockout",
	remaining: number,
	willRefill: boolean,
	canRoll: boolean,
}

export type PityPreview = ChancePreview | KnockoutPreview

--[=[
	@class Pity

	Use `DropTable.Pity` to manage guaranteed rewards, rising odds, or draws without replacement.
	Create a policy once and keep a separate state for each player and reward pool.
	Use [Pity.preview] to read progress for a UI and [Pity.restoreState] to load saved progress.
]=]
local Pity = {}

local MAX_SAFE_INTEGER = Limits.maxPulls
local MAX_CHANCE_BELOW_ONE = 1 - 2 ^ -53
local policies: { [PityPolicy]: boolean } = setmetatable({}, { __mode = "k" })

local function registerPolicy<T>(policy: T): T
	policies[(policy :: unknown) :: PityPolicy] = true
	return policy
end

function Pity.isPolicy(policy: PityPolicy): boolean
	return policies[policy] == true
end

local function checkChanceConfig(config: HardConfig)
	assert(config.resetOnHit == nil or type(config.resetOnHit) == "boolean", "resetOnHit must be a boolean")
	assert(
		config.resetOnGuarantee == nil or type(config.resetOnGuarantee) == "boolean",
		"resetOnGuarantee must be a boolean"
	)
	assert(not (config.resetOnHit == true and config.resetOnGuarantee == true), "Choose one pity reset rule")
	local chance = config.baseChance
	assert(
		chance == nil or (type(chance) == "number" and chance >= 0 and chance <= 1),
		"baseChance must be between 0 and 1"
	)
end

local function isNonnegativeSafeInteger(value: number): boolean
	return value >= 0 and value <= MAX_SAFE_INTEGER and math.floor(value) == value
end

local function isPositiveSafeInteger(value: number): boolean
	return type(value) == "number" and value > 0 and isNonnegativeSafeInteger(value)
end

local function copyStringArray(pool: unknown, errorMessage: string): { string }
	assert(type(pool) == "table", errorMessage)
	local entries = pool :: { [unknown]: unknown }
	local size = rawlen(entries)
	local items: { string } = {}
	local count = 0
	for index, item in next, entries do
		assert(type(index) == "number" and index >= 1 and index <= size and index % 1 == 0, errorMessage)
		assert(type(item) == "string", errorMessage)
		items[index] = item
		count += 1
	end
	assert(count == size, errorMessage)
	return items
end

local function copyPolicyPool(policy: KnockoutPolicy): { string }
	-- Luau retains the source index type even though a clone is writable.
	return table.clone(policy.pool) :: { string }
end

-- selene: allow(undefined_variable)
type function KnockoutRefill(config: type): type
	if not config:is("table") then
		return types.boolean
	end
	local refill = config:readproperty(types.singleton("autoRefill"))
	if refill == nil or refill == types.singleton(nil) or refill == types.singleton(true) then
		return types.singleton(true)
	end
	if refill == types.singleton(false) then
		return types.singleton(false)
	end
	if refill == types.boolean or refill:is("union") or refill:is("any") then
		return types.boolean
	end
	error("Knockout autoRefill must be a boolean")
end

type KnockoutConstructor =
	((config: KnockoutConfigWithRefill<true>) -> KnockoutPolicy<true>)
	& ((config: KnockoutConfigWithRefill<false>) -> KnockoutPolicy<false>)
	& (<Config>(config: Config & { read pool: TicketSource }) -> KnockoutPolicy<KnockoutRefill<Config>>)

--[=[
	Creates a frozen policy that uses the base chance until the hard limit.
	The pull at the limit is a guaranteed hit. With resets disabled, later pulls stay guaranteed
	until you call [Pity.resetState].
	Use `resetOnGuarantee = true` to keep progress after an early hit.
	A DropTable can use `baseChance = 0` to award eligible rewards only at the limit.

	@within Pity
	@param config -- The hard limit and optional reset behavior.
	@return HardPityPolicy -- A policy for [Pity.roll].
]=]
function Pity.hard(config: HardConfig): HardPityPolicy
	assert(type(config) == "table", "hard pity config must be a table")
	assert(isPositiveSafeInteger(config.hardLimit), "hardLimit must be a positive safe integer")
	checkChanceConfig(config)

	return registerPolicy(table.freeze({
		kind = "Hard" :: "Hard",
		hardLimit = config.hardLimit,
		resetOnHit = config.resetOnHit ~= false and config.resetOnGuarantee ~= true,
		resetOnGuarantee = config.resetOnGuarantee,
		baseChance = config.baseChance,
	}))
end

--[=[
	Creates a frozen policy with a soft window and a guaranteed hard limit.
	Rolls before `softStart` use the base chance. By default, the chance rises in equal
	steps from the pull at `softStart` through the guarantee at `hardLimit`.

	- `softStart` is the first pull in the soft window.
	- `hardLimit` is a positive safe integer greater than `softStart`.
	- `softStep` optionally adds a fixed amount from 0 to 1 per pull in the soft window.
	- `curve` optionally overrides the ramp and receives the next pull number and base chance.
	  Its result is clamped to 0 through 1. Use a pure function so repeated previews agree with rolls.
	- `resetOnHit` defaults to true. Any hit resets the pull count when enabled.
	- `resetOnGuarantee` preserves progress after early hits and resets on the hard guarantee.
	- `baseChance` overrides the chance a DropTable derives from weights.

	```lua
	local policy = DropTable.Pity.soft({ softStart = 20, hardLimit = 50 })
	```

	@within Pity
	@param config -- The limits and optional rules for the soft window.
	@return SoftPityPolicy -- A policy for [Pity.roll].
]=]
function Pity.soft(config: SoftConfig): SoftPityPolicy
	assert(type(config) == "table", "soft pity config must be a table")
	assert(isPositiveSafeInteger(config.softStart), "softStart must be a positive safe integer")
	assert(isPositiveSafeInteger(config.hardLimit), "hardLimit must be a positive safe integer")
	assert(config.hardLimit > config.softStart, "hardLimit must be strictly greater than softStart")
	checkChanceConfig(config)

	if config.softStep ~= nil then
		assert(
			type(config.softStep) == "number" and config.softStep >= 0 and config.softStep <= 1,
			"softStep must be between 0 and 1"
		)
	end
	assert(config.curve == nil or type(config.curve) == "function", "curve must be a function")

	return registerPolicy(table.freeze({
		kind = "Soft" :: "Soft",
		softStart = config.softStart,
		hardLimit = config.hardLimit,
		softStep = config.softStep,
		curve = config.curve,
		resetOnHit = config.resetOnHit ~= false and config.resetOnGuarantee ~= true,
		resetOnGuarantee = config.resetOnGuarantee,
		baseChance = config.baseChance,
	}))
end

--[=[
	Creates a frozen policy that draws entries without replacement.
	Each entry occupies one slot, so repeated names act as separate tickets.
	Use `pool = "Entries"` to take ticket counts from a DropTable's entries.
	A refill happens when you try to draw from an exhausted pool.

	@within Pity
	@function knockout
	@param config KnockoutConfig -- The ticket pool and optional refill behavior.
	@return KnockoutPolicy -- A policy for [Pity.rollKnockout].
]=]
local function knockout(config: KnockoutConfig): KnockoutPolicy
	assert(type(config) == "table", "knockout config must be a table")
	assert(config.autoRefill == nil or type(config.autoRefill) == "boolean", "autoRefill must be a boolean")
	local items: { string } = {}
	if config.pool ~= "Entries" then
		items = copyStringArray(config.pool, "knockout pool must be a dense array of strings")
		assert(#items > 0, "knockout pool cannot be empty")
	end

	return registerPolicy(table.freeze({
		kind = "Knockout" :: "Knockout",
		pool = table.freeze(items),
		autoRefill = config.autoRefill ~= false,
	}))
end

Pity.knockout = (knockout :: unknown) :: KnockoutConstructor

--[=[
	Creates a fresh state with zero completed pulls. Passing a knockout policy also
	adds a writable copy of the full pool.

	@within Pity
	@param policy -- The policy this state belongs to, if available.
	@return PityState -- A new state for one player and reward pool.
]=]
function Pity.createState(policy: PityPolicy?): PityState
	if policy and policy.kind == "Knockout" then
		return {
			pulls = 0,
			remainingPool = copyPolicyPool(policy),
		}
	end

	return {
		pulls = 0,
	}
end

--[=[
	Loads saved progress into a new writable state. Pass nil for a player with no save.
	A saved record must contain a nonnegative safe integer `pulls`.

	For knockout, a missing `remainingPool` starts with a full pool, while an empty array
	keeps the pool exhausted. A saved nonempty array must contain only entries still
	allowed by the policy, with at most as many copies of each name as the policy has.
	The restored pool keeps the same order. Invalid data raises an error.

	```lua
	local pity = DropTable.Pity
	local policy = pity.knockout({ "Gold", "Gem", "Pet" }, false)
	local state = pity.restoreState(policy, { pulls = 2, remainingPool = { "Gem" } })
	local result = pity.rollKnockout(policy, state) -- Draws "Gem"
	```

	@within Pity
	@param policy -- The policy to use for future rolls.
	@param savedState -- Saved progress from storage, or nil for a fresh state.
	@return PityState -- A copy that can be passed to the roll functions.
]=]
function Pity.restoreState(policy: PityPolicy, savedState: unknown): PityState
	if savedState == nil then
		return Pity.createState(policy)
	end

	assert(type(savedState) == "table", "saved pity state must be a table")
	local saved = savedState :: { [string]: unknown }
	local pulls = rawget(saved, "pulls")
	assert(
		type(pulls) == "number" and isNonnegativeSafeInteger(pulls),
		"saved pity pulls must be a nonnegative safe integer"
	)
	local savedPool = rawget(saved, "remainingPool")

	if policy.kind ~= "Knockout" then
		assert(savedPool == nil, "saved remainingPool is only valid for knockout policies")
		return { pulls = pulls }
	end

	if savedPool == nil then
		return { pulls = pulls, remainingPool = copyPolicyPool(policy) }
	end

	local remainingPool = copyStringArray(savedPool, "saved remainingPool must be a dense array of strings")
	if #remainingPool > 0 then
		local available: { [string]: number } = {}
		for _, item in policy.pool do
			available[item] = (available[item] or 0) + 1
		end
		for _, item in remainingPool do
			local count = available[item]
			assert(count and count > 0, "saved remainingPool contains entries outside the knockout policy pool")
			available[item] = count - 1
		end
	end

	return { pulls = pulls, remainingPool = remainingPool }
end

--[=[
	Resets an existing state to zero completed pulls. For knockout, this also
	replaces the remaining entries with a full pool. For hard and soft pity, it clears
	any knockout entries on the state.

	@within Pity
	@param policy -- The policy the reset state will use.
	@param state -- The existing state to update in place.
]=]
function Pity.resetState(policy: PityPolicy, state: PityState)
	state.pulls = 0
	if policy.kind == "Knockout" then
		state.remainingPool = copyPolicyPool(policy)
	else
		state.remainingPool = nil
	end
end

--[=[
	Calculates the chance of a hit on the next hard or soft pity roll. The result
	includes any soft-pity boost and is 1 when the hard limit applies.

	@within Pity
	@param policy -- The hard or soft pity policy.
	@param state -- The current progress.
	@param baseChance -- The chance before pity applies, from 0 to 1.
	@return number -- The effective chance, from 0 to 1. A value of 0.25 means 25%.
]=]
function Pity.getNextChance(policy: HardPityPolicy | SoftPityPolicy, state: PityState, baseChance: number): number
	assert(baseChance >= 0 and baseChance <= 1, "baseChance must be between 0 and 1")

	local nextPull = math.min(state.pulls + 1, MAX_SAFE_INTEGER)
	if nextPull >= policy.hardLimit then
		return 1
	end

	if policy.kind == "Soft" and nextPull >= policy.softStart then
		if policy.curve then
			local chance = policy.curve(nextPull, baseChance)
			assert(type(chance) == "number" and chance == chance, "pity curve must return a number other than NaN")
			return math.clamp(chance, 0, 1)
		end

		local stepsElapsed = nextPull - policy.softStart + 1
		if policy.softStep ~= nil then
			return math.clamp(baseChance + policy.softStep * stepsElapsed, 0, 1)
		end

		-- Count the first boost at softStart and reserve the last step for hardLimit.
		local rampPulls = policy.hardLimit - policy.softStart + 1
		local chance = baseChance + ((1 - baseChance) / rampPulls) * stepsElapsed
		-- A base chance of one is already guaranteed. Otherwise keep rounding below one.
		return math.min(chance, math.max(baseChance, MAX_CHANCE_BELOW_ONE))
	end

	return baseChance
end

--[=[
	Rolls for the target reward using the effective pity chance and updates progress in place.
	A miss adds one pull. A hit resets the count if the policy has `resetOnHit` enabled.
	Check `result.hit` to decide whether to award the reward.

	@within Pity
	@param policy -- The hard or soft pity policy.
	@param state -- The player's state to update.
	@param baseChance -- The chance before pity applies, from 0 to 1.
	@param rng -- An optional stream from [DropTable.newRandom]. Omit it for automatic seeding.
	@return RollResult -- The hit status and pull number for this roll.
]=]
function Pity.roll(
	policy: HardPityPolicy | SoftPityPolicy,
	state: PityState,
	baseChance: number,
	rng: Prng?
): RollResult
	local nextPull = math.min(state.pulls + 1, MAX_SAFE_INTEGER)
	local chance = Pity.getNextChance(policy, state, baseChance)
	local wasHardPity = nextPull >= policy.hardLimit
	local hit = chance == 1 or (chance > 0 and Prng.testChance(rng or Prng.new(), chance))

	if hit then
		state.pulls = if policy.resetOnHit or (wasHardPity and policy.resetOnGuarantee) then 0 else nextPull
	else
		state.pulls = nextPull
	end

	return {
		hit = hit,
		wasHardPity = wasHardPity,
		pullsBeforeReset = nextPull,
	}
end

--[=[
	Draws a random entry, removes it from the player's remaining pool, and adds one to the pull count.
	If the pool is exhausted, the policy either refills it before the draw or raises an error.
	Use [Pity.preview] to check whether a draw is available.

	@within Pity
	@param policy -- The knockout policy.
	@param state -- The player's state to update.
	@param rng -- An optional stream from [DropTable.newRandom]. Omit it for automatic seeding.
	@return KnockoutResult -- The item, entries left, and refill status.
]=]
function Pity.rollKnockout(policy: KnockoutPolicy, state: PityState, rng: Prng?): KnockoutResult
	local result, index = Knockout.draw(policy, state, rng)
	Knockout.commit(policy, state, result, index)
	return result
end

--[=[
	Reads how much progress is left. For hard and soft policies, a result of 1
	means the next pull reaches the hard limit. For knockout, a result of 0 means
	the current pool is exhausted, even if the next draw can refill it.

	@within Pity
	@param policy -- The active pity policy.
	@param state -- The current progress.
	@return number -- Pulls until the hard limit or entries left in the knockout pool.
]=]
function Pity.getRemaining(policy: PityPolicy, state: PityState): number
	if policy.kind == "Knockout" then
		return if state.remainingPool then #state.remainingPool else #policy.pool
	end

	return math.max(0, policy.hardLimit - state.pulls)
end

--[=[
	Reads the next chance and progress for a UI. Read `kind` on the result to choose
	which fields to display. Hard and soft policies return [ChancePreview]. Knockout
	returns [KnockoutPreview], including whether the next draw can refill or proceed.
	Custom soft curves can run during a preview.

	```lua
	local pity = DropTable.Pity
	local policy = pity.hard(10)
	local state = pity.createState(policy)
	local info = pity.preview(policy, state, 0.05)
	if info.kind ~= "Knockout" then
		print(info.nextChance * 100, info.pullsUntilHardPity) -- 5, 10
	end
	```

	@within Pity
	@param policy -- The active pity policy.
	@param state -- The current progress.
	@param baseChance -- A chance from 0 to 1, required for hard and soft policies. Omit it for knockout.
	@return ChancePreview | KnockoutPreview -- A new table with the information for the current policy.
]=]
function Pity.preview(policy: PityPolicy, state: PityState, baseChance: number?): PityPreview
	if policy.kind == "Knockout" then
		local remaining = Pity.getRemaining(policy, state)
		local willRefill = remaining == 0 and policy.autoRefill
		return {
			kind = policy.kind,
			remaining = remaining,
			willRefill = willRefill,
			canRoll = remaining > 0 or willRefill,
		}
	end

	assert(baseChance ~= nil, "baseChance is required for hard and soft pity previews")
	local remaining = Pity.getRemaining(policy, state)
	return {
		kind = policy.kind,
		nextChance = Pity.getNextChance(policy, state, baseChance),
		pullsUntilHardPity = remaining,
		nextIsHardPity = remaining <= 1,
	}
end

return Pity
