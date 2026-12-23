--!strict

local Alias = require("./Alias")
local Knockout = require("./Knockout")
local Pity = require("./Pity")
local Prng = require("./Prng")

--[=[
	@interface Entry
	@within DropTable
	.id string -- A unique, nonempty reward ID.
	.weight number? -- A finite, nonnegative weight for weighted tables. Omit for knockout.
	.value any? -- Optional game data returned with the reward. The table keeps a reference to it.
	.pityEligible boolean? -- Marks a reward as part of the hard or soft pity group.
]=]
export type Entry<T> = {
	id: string,
	weight: number?,
	value: T?,
	pityEligible: boolean?,
}

--[=[
	@interface Options
	@within DropTable
	.pity PityPolicy? -- A policy made with [Pity.hard], [Pity.soft], or [Pity.knockout].
]=]
export type Options = {
	read pity: Pity.PityPolicy?,
}

--[=[
	@interface RollResult
	@within DropTable
	.id string -- The reward ID.
	.value any? -- The optional typed value supplied with the reward.
	.pity Pity.RollResult? -- Hit, guarantee, and pull number for hard and soft pity.
	.knockout Pity.KnockoutResult? -- Remaining tickets and refill status for knockout.
]=]
export type WeightedRollResult<T> = {
	id: string,
	value: T?,
	pity: nil,
	knockout: nil,
}

export type PityRollResult<T> = {
	id: string,
	value: T?,
	pity: Pity.RollResult,
	knockout: nil,
}

export type KnockoutRollResult<T> = {
	id: string,
	value: T?,
	pity: nil,
	knockout: Pity.KnockoutResult,
}

export type RollResult<T> = WeightedRollResult<T> | PityRollResult<T> | KnockoutRollResult<T>

--[=[
	@interface RollFailure
	@within DropTable
	.reason "InsufficientKnockoutEntries" -- The pool has too few tickets for the requested roll count.
	.available number -- The number of tickets the caller can still draw from this state.
]=]
export type RollFailure = {
	reason: "InsufficientKnockoutEntries",
	available: number,
}

--[=[
	@interface RewardRate
	@within DropTable
	.id string -- The reward ID.
	.value any? -- The optional typed value supplied with the reward.
	.chance number -- Probability of this reward on the next roll, from 0 to 1.
]=]
export type RewardRate<T> = {
	id: string,
	value: T?,
	chance: number,
}

type Reward<T> = {
	id: string,
	value: T?,
	chanceInPool: number,
	pityEligible: boolean,
}

type WeightedPool<T> = {
	rewards: { Reward<T> },
	sampler: Alias.AliasSampler,
}

type Mode<T> =
	{ kind: "Weighted", pool: WeightedPool<T> }
	| {
		kind: "Pity",
		policy: Pity.HardPityPolicy | Pity.SoftPityPolicy,
		ordinary: WeightedPool<T>,
		eligible: WeightedPool<T>,
		baseChance: number,
	}
	| { kind: "Knockout", policy: Pity.KnockoutPolicy, rewards: { [string]: Reward<T> } }

local DropTable = {}
DropTable.__index = DropTable

type InternalTable<T> = {
	read _mode: Mode<T>,
	read _rewards: { Reward<T> },
}

type TableKind = { read kind: "Weighted" | "Pity" | "Knockout" }
type WeightedKind = { read kind: "Weighted" }
type StatefulKind = { read kind: "Pity" | "Knockout" }

type TableMethods<T> = {
	read createState: (self: TableKind) -> Pity.PityState,
	read restoreState: (self: TableKind, savedState: unknown) -> Pity.PityState,
	read preview: (self: TableKind, state: Pity.PityState) -> Pity.PityPreview?,
	read getRates: (self: TableKind, state: Pity.PityState?) -> { RewardRate<T> },
}

export type WeightedTable<T> = TableMethods<T> & {
	read kind: "Weighted",
	read roll: (self: WeightedKind, rng: Prng.Prng?) -> WeightedRollResult<T>,
	read rollBatch: (self: WeightedKind, count: number, rng: Prng.Prng?) -> { WeightedRollResult<T> },
}

type StatefulRoll<R...> = (self: StatefulKind, state: Pity.PityState, rng: Prng.Prng?) -> R...
type StatefulBatch<R...> = (self: StatefulKind, count: number, state: Pity.PityState, rng: Prng.Prng?) -> R...

export type PityTable<T> = TableMethods<T> & {
	read kind: "Pity",
	read roll: StatefulRoll<PityRollResult<T>>,
	read rollBatch: StatefulBatch<{ PityRollResult<T> }>,
}

export type RefillingKnockoutTable<T> = TableMethods<T> & {
	read kind: "Knockout",
	read autoRefill: true,
	read roll: StatefulRoll<(KnockoutRollResult<T>, nil)>,
	read rollBatch: StatefulBatch<({ KnockoutRollResult<T> }, nil)>,
}

export type FiniteKnockoutTable<T> = TableMethods<T> & {
	read kind: "Knockout",
	read autoRefill: false,
	read roll: StatefulRoll<(KnockoutRollResult<T>?, RollFailure?)>,
	read rollBatch: StatefulBatch<({ KnockoutRollResult<T> }?, RollFailure?)>,
}

export type KnockoutTable<T> = RefillingKnockoutTable<T> | FiniteKnockoutTable<T>
export type DropTable<T> = WeightedTable<T> | PityTable<T> | KnockoutTable<T>

-- Infer payloads from the entry shapes, including arrays that mix entries with and without values.
-- selene: allow(undefined_variable)
type function EntryValue(entry: type): type
	local function valueOf(member: type): type
		if member:is("union") then
			local result = types.singleton(nil)
			for _, part in member:components() do
				result = types.unionof(result, valueOf(part))
			end
			return result
		end
		if member:is("table") then
			return member:readproperty(types.singleton("value")) or types.singleton(nil)
		end
		return types.unknown
	end
	return valueOf(entry)
end

-- selene: allow(undefined_variable)
type function TableForOptions(options: type, weighted: type, pity: type, refilling: type, finite: type): type
	local function classify(value: type, isOptions: boolean): type
		if value == types.singleton(nil) then
			return weighted
		end
		if value:is("union") then
			local result = types.never
			for _, member in value:components() do
				result = types.unionof(result, classify(member, isOptions))
			end
			return result
		end
		if value:is("table") then
			if isOptions then
				local policy = value:readproperty(types.singleton("pity"))
				return if policy then classify(policy, false) else weighted
			end
			local kind = value:readproperty(types.singleton("kind"))
			if kind == types.singleton("Hard") or kind == types.singleton("Soft") then
				return pity
			elseif kind == types.singleton("Knockout") then
				local refill = value:readproperty(types.singleton("autoRefill"))
				if refill == types.singleton(true) then
					return refilling
				elseif refill == types.singleton(false) then
					return finite
				end
				return types.unionof(refilling, finite)
			end
		end
		return types.unionof(weighted, pity, refilling, finite)
	end

	return classify(options, true)
end

-- selene: allow(undefined_variable)
type function OptionsConstraint(options: type, withPolicy: type): type
	-- A literal empty options table has no pity property to check.
	if options:is("table") and not options:readproperty(types.singleton("pity")) then
		return options
	end
	return withPolicy
end

type Constructor =
	(<E>(entries: { read [number]: E }) -> WeightedTable<EntryValue<E>>)
	& (<E, O>(
		entries: { read [number]: E },
		options: O & OptionsConstraint<O, Options?>
	) -> TableForOptions<
		O,
		WeightedTable<EntryValue<E>>,
		PityTable<EntryValue<E>>,
		RefillingKnockoutTable<EntryValue<E>>,
		FiniteKnockoutTable<EntryValue<E>>
	>)

local function newTable<T>(mode: Mode<T>, rewards: { Reward<T> }): InternalTable<T>
	return table.freeze(setmetatable({
		_mode = mode,
		_rewards = rewards,
		kind = mode.kind,
		autoRefill = if mode.kind == "Knockout" then mode.policy.autoRefill else nil,
	}, DropTable))
end

local function newWeightedPool<T>(rewards: { Reward<T> }, weights: { number }): WeightedPool<T>
	local sampler = Alias.new(weights)
	for index, reward in rewards do
		reward.chanceInPool = sampler.chances[index]
	end
	return { rewards = rewards, sampler = sampler }
end

--[=[
	Builds a reusable table from an ordered array of rewards. Each weighted reward
	has a finite, nonnegative weight. A weight of zero makes the reward unreachable.
	Build the table once and share it across players.

	With hard or soft pity, mark the target rewards with `pityEligible = true`.
	Both groups need a positive weight. The eligible group's share of total weight
	is its base chance. After Pity selects a group, rewards in that group keep their
	relative weights.

	For knockout, omit weights and configure the ticket pool with [Pity.knockout].
	Define each reward ID once in `entries`. Put repeated IDs in the policy's ticket
	pool to give a reward several tickets.

	```lua
	local eggs = DropTable.new({
	    { id = "Cat", weight = 95, value = { rarity = "Common" } },
	    { id = "Dragon", weight = 5, value = { rarity = "Rare" }, pityEligible = true },
	}, { pity = DropTable.Pity.hard({ hardLimit = 100 }) })

	local state = eggs:createState()
	local reward = eggs:roll(state, DropTable.newRandom(42))
	print(reward.id, reward.value and reward.value.rarity)
	```

	@within DropTable
	@function new
	@param entries {Entry} -- A nonempty array of rewards. Their order is used for seeded rolls.
	@param options -- Optional pity policy.
	@return DropTable -- A configured table for single and batch rolls.
]=]
local function new<E>(entries: { read [number]: E }, options: Options?): InternalTable<EntryValue<E>>
	-- Luau's rawlen and next signatures expect a writable indexer, even when only reading.
	local source = (entries :: unknown) :: { E }
	local size = rawlen(source)
	assert(size > 0, "DropTable entries cannot be empty")
	local count = 0
	for index in next, source do
		assert(
			type(index) == "number" and index >= 1 and index <= size and index % 1 == 0,
			"DropTable entries must be a dense array"
		)
		count += 1
	end
	assert(count == size, "DropTable entries must be a dense array")

	local policy = if options then options.pity else nil
	local rewards: { [string]: Reward<EntryValue<E>> } = {}
	local orderedRewards: { Reward<EntryValue<E>> } = {}
	local ordinaryRewards: { Reward<EntryValue<E>> } = {}
	local ordinaryWeights: { number } = {}
	local eligibleRewards: { Reward<EntryValue<E>> } = {}
	local eligibleWeights: { number } = {}

	for index = 1, size do
		local entry = (entries[index] :: unknown) :: Entry<EntryValue<E>>
		assert(
			type(entry) == "table" and type(entry.id) == "string" and entry.id ~= "",
			"DropTable entry id must be a nonempty string"
		)
		assert(rewards[entry.id] == nil, "Duplicate DropTable entry id: " .. entry.id)
		assert(
			entry.pityEligible == nil or type(entry.pityEligible) == "boolean",
			"DropTable pityEligible must be a boolean"
		)
		local weight = entry.weight
		local reward: Reward<EntryValue<E>> = {
			id = entry.id,
			value = entry.value,
			chanceInPool = 0,
			pityEligible = entry.pityEligible == true,
		}
		rewards[entry.id] = reward
		orderedRewards[index] = reward

		if policy and policy.kind == "Knockout" then
			assert(weight == nil and not entry.pityEligible, "Knockout entries only use id and value")
		else
			assert(
				type(weight) == "number" and weight >= 0 and weight < math.huge,
				"DropTable entry weight must be a finite number >= 0"
			)
			if policy and reward.pityEligible then
				table.insert(eligibleRewards, reward)
				table.insert(eligibleWeights, weight)
			else
				table.insert(ordinaryRewards, reward)
				table.insert(ordinaryWeights, weight)
			end
		end
	end

	if policy and policy.kind == "Knockout" then
		local ticketIds: { [string]: boolean } = {}
		for _, id in policy.pool do
			assert(rewards[id] ~= nil, "Knockout ticket has no DropTable entry: " .. id)
			ticketIds[id] = true
		end
		for id in rewards do
			assert(ticketIds[id], "DropTable entry has no knockout ticket: " .. id)
		end
		return newTable({ kind = "Knockout", policy = policy, rewards = rewards }, orderedRewards)
	end

	if policy then
		assert(#ordinaryWeights > 0 and #eligibleWeights > 0, "Pity requires ordinary and eligible rewards")
		local ordinary = newWeightedPool(ordinaryRewards, ordinaryWeights)
		local eligible = newWeightedPool(eligibleRewards, eligibleWeights)
		local total = ordinary.sampler.totalWeight + eligible.sampler.totalWeight
		assert(total < math.huge, "Total weight must be finite")
		return newTable({
			kind = "Pity",
			policy = policy,
			ordinary = ordinary,
			eligible = eligible,
			baseChance = eligible.sampler.totalWeight / total,
		}, orderedRewards)
	end

	return newTable({ kind = "Weighted", pool = newWeightedPool(ordinaryRewards, ordinaryWeights) }, orderedRewards)
end

DropTable.new = (new :: unknown) :: Constructor

--[=[
	Creates a new progress record for one player. Keep one state per player and reward
	table. Pass that state back for later pity or knockout rolls.

	@method createState
	@within DropTable
	@return Pity.PityState -- New progress that can be saved to a DataStore.
]=]
function DropTable.createState<T>(self: InternalTable<T>): Pity.PityState
	local mode = self._mode
	return Pity.createState(if mode.kind ~= "Weighted" then mode.policy else nil)
end

--[=[
	Loads saved progress for this table's policy. Pass nil to start fresh.
	See [Pity.restoreState] for the saved fields and validation rules.
	Plain weighted tables always return a fresh record because they track no progress.

	@method restoreState
	@within DropTable
	@param savedState unknown -- A saved progress record, or nil.
	@return Pity.PityState -- New writable progress for this table.
]=]
function DropTable.restoreState<T>(self: InternalTable<T>, savedState: unknown): Pity.PityState
	local mode = self._mode
	if mode.kind == "Weighted" then
		return Pity.createState()
	end
	return Pity.restoreState(mode.policy, savedState)
end

--[=[
	Reads the next pity chance or remaining knockout tickets using this table's policy.
	For weighted tables with no pity policy, returns nil.

	@method preview
	@within DropTable
	@param state Pity.PityState -- The current player progress.
	@return Pity.PityPreview? -- Information for displaying pity progress.
]=]
function DropTable.preview<T>(self: InternalTable<T>, state: Pity.PityState): Pity.PityPreview?
	local mode = self._mode
	if mode.kind == "Weighted" then
		return nil
	end
	return Pity.preview(mode.policy, state, if mode.kind == "Pity" then mode.baseChance else nil)
end

--[=[
	Returns each reward's chance on the next roll, in the order passed to [DropTable.new].
	A chance of 0.025 means 2.5%. Multiply by 100 and round for display in your UI.
	Omit state to show the odds for a player who has made zero pulls.

	Hard and soft pity use the same next-pull rules as [DropTable:roll].
	Knockout counts each remaining ticket, including duplicate reward IDs. An exhausted
	pool uses the refill odds if auto-refill is enabled. Otherwise every chance is zero.
	Use [DropTable:preview] for progress and to tell whether the next draw can proceed.
	Each call returns a fresh list and leaves the state untouched.

	```lua
	for _, rate in ipairs(eggs:getRates(playerState)) do
	    print(rate.id, string.format("%.2f%%", rate.chance * 100))
	end
	```

	@method getRates
	@within DropTable
	@param state Pity.PityState? -- The current player progress, or nil for fresh odds.
	@return {RewardRate} -- One row per reward, including rewards with zero chance.
]=]
function DropTable.getRates<T>(self: InternalTable<T>, state: Pity.PityState?): { RewardRate<T> }
	local mode = self._mode
	local rates: { RewardRate<T> } = {}
	if mode.kind == "Knockout" then
		local remaining = if state then state.remainingPool else nil
		local pool = if remaining == nil or (#remaining == 0 and mode.policy.autoRefill)
			then mode.policy.pool
			else remaining
		local ticketCounts: { [string]: number } = {}
		for _, id in pool do
			ticketCounts[id] = (ticketCounts[id] or 0) + 1
		end
		local total = math.max(1, #pool)
		for index, reward in self._rewards do
			rates[index] = { id = reward.id, value = reward.value, chance = (ticketCounts[reward.id] or 0) / total }
		end
	elseif mode.kind == "Pity" then
		local groupChance = Pity.getNextChance(mode.policy, state or Pity.createState(), mode.baseChance)
		for index, reward in self._rewards do
			local chance = (if reward.pityEligible then groupChance else 1 - groupChance) * reward.chanceInPool
			rates[index] = { id = reward.id, value = reward.value, chance = chance }
		end
	else
		for index, reward in self._rewards do
			rates[index] = { id = reward.id, value = reward.value, chance = reward.chanceInPool }
		end
	end
	return rates
end

local function checkRollState<T>(mode: Mode<T>, state: Pity.PityState?, count: number): RollFailure?
	if mode.kind == "Weighted" then
		return nil
	end
	assert(state ~= nil, "DropTable rolls with pity require state")
	assert(not table.isfrozen(state), "DropTable roll state must be writable")
	if mode.kind == "Knockout" then
		local available = Pity.getRemaining(mode.policy, state)
		if not mode.policy.autoRefill and count > available then
			return { reason = "InsufficientKnockoutEntries", available = available }
		end
		local pool = state.remainingPool
		assert(pool == nil or not table.isfrozen(pool), "DropTable remainingPool must be writable")
	end
	return nil
end

local function commitRng(rng: Prng.Prng?, staged: Prng.Prng)
	if rng then
		rng:setState(staged:getState())
	end
end

local function rollOne<T>(mode: Mode<T>, state: Pity.PityState?, rng: Prng.Prng, liveRng: Prng.Prng?): RollResult<T>
	if mode.kind == "Weighted" then
		local reward = mode.pool.rewards[mode.pool.sampler:sampleIndex(rng)]
		local result: WeightedRollResult<T> = { id = reward.id, value = reward.value }
		return result
	end

	local activeState = assert(state, "DropTable rolls with pity require state")
	if mode.kind == "Knockout" then
		local knockout, index = Knockout.draw(mode.policy, activeState, rng)
		local reward = mode.rewards[knockout.item]
		if reward == nil then
			error("Knockout ticket has no DropTable entry: " .. knockout.item)
		end
		local result: KnockoutRollResult<T> = { id = reward.id, value = reward.value, knockout = knockout }
		commitRng(liveRng, rng)
		Knockout.commit(mode.policy, activeState, knockout, index)
		return result
	end

	local progress: Pity.PityState = { pulls = activeState.pulls }
	local pity = Pity.roll(mode.policy, progress, mode.baseChance, rng)
	local pool = if pity.hit then mode.eligible else mode.ordinary
	local reward = pool.rewards[pool.sampler:sampleIndex(rng)]
	local result: PityRollResult<T> = { id = reward.id, value = reward.value, pity = pity }
	commitRng(liveRng, rng)
	activeState.pulls = progress.pulls
	return result
end

local function stageRng(rng: Prng.Prng?): Prng.Prng
	assert(rng == nil or not table.isfrozen(rng), "DropTable RNG must be writable")
	if rng then
		return table.clone(rng)
	end
	return Prng.new()
end

local function rollArguments<T>(
	mode: Mode<T>,
	stateOrRng: Pity.PityState | Prng.Prng?,
	rng: Prng.Prng?
): (Pity.PityState?, Prng.Prng?)
	if mode.kind == "Weighted" then
		assert(rng == nil, "Weighted rolls take the RNG without a state argument")
		return nil, stateOrRng :: Prng.Prng?
	end
	return stateOrRng :: Pity.PityState?, rng
end

--[=[
	Rolls one reward. Hard and soft pity use the current pull count before updating it.
	Knockout removes the selected ticket from the current pool.

	@method roll
	@within DropTable
	@param stateOrRng Pity.PityState | Prng? -- Writable progress for pity or knockout. An optional RNG for weighted rolls.
	@param stream Prng? -- An optional random stream from [DropTable.newRandom] for pity or knockout.
	@return RollResult? -- The reward, or nil if a knockout pool with refill disabled is exhausted.
	@return RollFailure? -- Details about an exhausted pool, or nil on success.
]=]
function DropTable.roll<T>(
	self: InternalTable<T>,
	stateOrRng: Pity.PityState | Prng.Prng?,
	stream: Prng.Prng?
): (RollResult<T>?, ...RollFailure)
	local mode = self._mode
	local state, rng = rollArguments(mode, stateOrRng, stream)
	local failure = checkRollState(mode, state, 1)
	if failure then
		return nil, failure
	end
	if mode.kind == "Weighted" then
		return rollOne(mode, nil, rng or Prng.new())
	end
	return rollOne(mode, state, stageRng(rng), rng)
end

--[=[
	Rolls rewards in order with a single random stream. Each roll sees the progress
	left by the previous roll. At 97 of 100, the third roll reaches hard pity if
	the first two rolls miss. A hit can reset the counter immediately.

	Knockout can cross into a fresh pool when auto-refill is enabled. With auto-refill
	disabled, a request larger than the remaining pool returns a failure before drawing.
	A batch commits its progress and seeded stream when the full batch succeeds.
	Custom pity curves should run synchronously and depend only on their arguments.

	```lua
	local rewards, failure = chest:rollBatch(10, state, rng)
	if failure then
	    print("Tickets left:", failure.available)
	else
	    for _, reward in ipairs(rewards or {}) do
	        print(reward.id)
	    end
	end
	```

	@method rollBatch
	@within DropTable
	@param count number -- A nonnegative safe integer. Zero returns an empty result.
	@param stateOrRng Pity.PityState | Prng? -- Writable progress for pity or knockout. An optional RNG for weighted batches.
	@param stream Prng? -- An optional random stream from [DropTable.newRandom] for pity or knockout.
	@return {RollResult}? -- Rewards in draw order, or nil if too few knockout tickets remain.
	@return RollFailure? -- Available tickets on failure, or nil on success.
]=]
function DropTable.rollBatch<T>(
	self: InternalTable<T>,
	count: number,
	stateOrRng: Pity.PityState | Prng.Prng?,
	stream: Prng.Prng?
): ({ RollResult<T> }?, ...RollFailure)
	assert(
		type(count) == "number" and count >= 0 and count <= 2 ^ 53 - 1 and count % 1 == 0,
		"DropTable batch count must be a nonnegative safe integer"
	)
	if count == 0 then
		assert(self._mode.kind == "Weighted" or stateOrRng ~= nil, "DropTable rolls with pity require state")
		return {}
	end

	local mode = self._mode
	local state, rng = rollArguments(mode, stateOrRng, stream)
	local failure = checkRollState(mode, state, count)
	if failure then
		return nil, failure
	end
	local activeRng = stageRng(rng)

	local activeState: Pity.PityState? = nil
	if mode.kind ~= "Weighted" and state then
		local pool = state.remainingPool
		activeState = { pulls = state.pulls, remainingPool = if pool then table.clone(pool) else nil }
	end
	local results: { RollResult<T> } = {}
	for index = 1, count do
		results[index] = rollOne(mode, activeState, activeRng)
	end

	commitRng(rng, activeRng)
	if state and activeState then
		state.pulls = activeState.pulls
		state.remainingPool = activeState.remainingPool
	end
	return results
end

return DropTable
