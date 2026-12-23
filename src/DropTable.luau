--!strict

local Alias = require("./Alias")
local BatchOdds = require("./BatchOdds")
local Knockout = require("./Knockout")
local Limits = require("./Limits")
local Pity = require("./Pity")
local Prng = require("./Prng")
local Snapshot = require("./Snapshot")

--[=[
	@interface Entry
	@within DropTable
	.id string -- A unique, nonempty reward ID.
	.weight number? -- A finite, nonnegative weight for weighted tables. Omit for knockout.
	.value any? -- Optional game data returned with the reward. The table keeps a reference to it.
	.pityEligible boolean? -- Marks a reward as part of the hard or soft pity group.
	.tickets number? -- Copies of this reward in an entry-based knockout pool. Defaults to one.
]=]
export type Entry<T> = {
	id: string,
	weight: number?,
	value: T?,
	pityEligible: boolean?,
	tickets: number?,
}

--[=[
	@interface Options
	@within DropTable
	.pity PityPolicy? -- A policy made with [Pity.hard], [Pity.soft], or [Pity.knockout].
	.id string? -- A stable identifier for versioned state snapshots.
]=]
export type Options = {
	read pity: Pity.PityPolicy?,
	read id: string?,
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
	read _id: string?,
}

type TableKind = { read kind: "Weighted" | "Pity" | "Knockout" }
type WeightedKind = { read kind: "Weighted" }
type StatefulKind = { read kind: "Pity" | "Knockout" }

type TableMethods<T> = {
	read createState: (self: TableKind) -> Pity.PityState,
	read restoreState: (self: TableKind, savedState: unknown, rng: Prng.Prng?) -> Pity.PityState,
	read snapshotState: (self: TableKind, state: Pity.PityState?, rng: Prng.Prng?) -> Snapshot.StateSnapshot,
	read resetState: (self: TableKind, state: Pity.PityState) -> (),
	read preview: (self: TableKind, state: Pity.PityState?) -> Pity.PityPreview?,
	read getRates: (self: TableKind, state: Pity.PityState?) -> { RewardRate<T> },
	read getBatchRates: (self: TableKind, count: number, state: Pity.PityState?) -> ({ RewardRate<T> }?, RollFailure?),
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
type function TableForOptions(
	options: type,
	entry: type,
	weighted: type,
	pity: type,
	refilling: type,
	finite: type
): type
	local function checkWeights(shape: type)
		if shape:is("union") then
			for _, member in shape:components() do
				checkWeights(member)
			end
		elseif shape:is("table") and not shape:readproperty(types.singleton("weight")) then
			error("Weighted DropTable entries require a weight field")
		end
	end

	if options == types.singleton(nil) then
		checkWeights(entry)
	elseif options:is("table") then
		local policy = options:readproperty(types.singleton("pity"))
		if policy == nil or policy == types.singleton(nil) then
			checkWeights(entry)
		elseif policy:is("table") then
			local kind = policy:readproperty(types.singleton("kind"))
			if kind == types.singleton("Hard") or kind == types.singleton("Soft") then
				checkWeights(entry)
			end
		end
	end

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
	if options:is("table") and not options:readproperty(types.singleton("pity")) then
		return options
	end
	return withPolicy
end

type WeightedEntry = { read id: string, read weight: number }
type IdentifiedEntry = { read id: string }

type Constructor =
	(<E>(entries: { read [number]: E & WeightedEntry }) -> WeightedTable<EntryValue<E>>)
	& (<E, O>(
		entries: { read [number]: E } & { read [number]: IdentifiedEntry },
		options: O & OptionsConstraint<O, { read pity: Pity.PityPolicy? }?>
	) -> TableForOptions<
		O,
		E,
		WeightedTable<EntryValue<E>>,
		PityTable<EntryValue<E>>,
		RefillingKnockoutTable<EntryValue<E>>,
		FiniteKnockoutTable<EntryValue<E>>
	>)

local function newTable<T>(mode: Mode<T>, rewards: { Reward<T> }, id: string?): InternalTable<T>
	return table.freeze(setmetatable({
		_mode = mode,
		_rewards = rewards,
		_id = id,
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
	Both groups need positive weight. The eligible group's share of total weight is
	the default base chance. The policy can override it. Rewards within a group keep
	their relative weights.

	For knockout, omit weights and configure the ticket pool with [Pity.knockout].
	Define each reward ID once in `entries`. Repeat IDs in the policy pool or set
	`pool = "Entries"` and put ticket counts on the rewards.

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
	@param options Options? -- Optional table ID and pity policy.
	@return DropTable -- A configured table for single and batch rolls.
]=]
local function new<E>(entries: { read [number]: E }, options: Options?): InternalTable<EntryValue<E>>
	assert(type(entries) == "table", "DropTable entries must be a dense array")
	assert(options == nil or type(options) == "table", "DropTable options must be a table")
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
	local id = if options then options.id else nil
	assert(id == nil or (type(id) == "string" and id ~= ""), "DropTable id must be a nonempty string")
	assert(policy == nil or Pity.isPolicy(policy), "Use a DropTable.Pity constructor to configure pity")
	local rewards: { [string]: Reward<EntryValue<E>> } = {}
	local orderedRewards: { Reward<EntryValue<E>> } = {}
	local ordinaryRewards: { Reward<EntryValue<E>> } = {}
	local ordinaryWeights: { number } = {}
	local eligibleRewards: { Reward<EntryValue<E>> } = {}
	local eligibleWeights: { number } = {}
	local entryTickets: { string } = {}

	for index = 1, size do
		local entry = (entries[index] :: unknown) :: Entry<EntryValue<E>>
		assert(
			type(entry) == "table" and type(entry.id) == "string" and entry.id ~= "",
			"DropTable entry id must be a nonempty string at index " .. index
		)
		assert(rewards[entry.id] == nil, "Duplicate DropTable entry id: " .. entry.id)
		assert(
			entry.pityEligible == nil or type(entry.pityEligible) == "boolean",
			"DropTable pityEligible must be a boolean for " .. entry.id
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
			if #policy.pool == 0 then
				local tickets = if entry.tickets == nil then 1 else entry.tickets
				assert(
					type(tickets) == "number"
						and tickets > 0
						and tickets % 1 == 0
						and #entryTickets + tickets <= Limits.maxGeneratedTickets,
					"Invalid knockout ticket count for " .. entry.id .. " (maximum 100000 tickets per generated pool)"
				)
				for _ = 1, tickets do
					table.insert(entryTickets, entry.id)
				end
			else
				assert(entry.tickets == nil, "Choose entry tickets or a policy pool for " .. entry.id)
			end
		else
			assert(entry.tickets == nil, "Tickets require knockout for " .. entry.id)
			assert(
				type(weight) == "number" and weight >= 0 and weight < math.huge,
				"DropTable entry weight must be a finite number >= 0 for " .. entry.id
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
		local configuredPolicy: Pity.KnockoutPolicy = if #policy.pool == 0
			then { kind = "Knockout", pool = table.freeze(entryTickets), autoRefill = policy.autoRefill }
			else policy
		local ticketIds: { [string]: boolean } = {}
		for _, ticketId in configuredPolicy.pool do
			assert(rewards[ticketId] ~= nil, "Knockout ticket has no DropTable entry: " .. ticketId)
			ticketIds[ticketId] = true
		end
		for rewardId in rewards do
			assert(ticketIds[rewardId], "DropTable entry has no knockout ticket: " .. rewardId)
		end
		return newTable({ kind = "Knockout", policy = configuredPolicy, rewards = rewards }, orderedRewards, id)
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
			baseChance = policy.baseChance or eligible.sampler.totalWeight / total,
		}, orderedRewards, id)
	end

	return newTable({ kind = "Weighted", pool = newWeightedPool(ordinaryRewards, ordinaryWeights) }, orderedRewards, id)
end

DropTable.new = (new :: unknown) :: Constructor

local stateOwners: { [Pity.PityState]: unknown } = setmetatable({}, { __mode = "k" })

local function checkOwner<T>(self: InternalTable<T>, state: Pity.PityState?)
	if state then
		local owner = stateOwners[state]
		assert(owner == nil or owner == self, "State belongs to another DropTable")
	end
end

local function policyFor<T>(self: InternalTable<T>): Pity.PityPolicy?
	local mode = self._mode
	return if mode.kind ~= "Weighted" then mode.policy else nil
end

--[=[
	Creates a new progress record for one player. Keep one state per player and reward
	table. Pass that state back for later pity or knockout rolls.

	@method createState
	@within DropTable
	@return Pity.PityState -- New progress that can be saved to a DataStore.
]=]
function DropTable.createState<T>(self: InternalTable<T>): Pity.PityState
	local state = Pity.createState(policyFor(self))
	stateOwners[state] = self
	return state
end

--[=[
	Loads a versioned snapshot or a legacy progress record. Pass nil to start fresh.
	A versioned knockout snapshot applies ticket additions and removals while preserving
	consumed copies. Pass an RNG to restore the stream included in the snapshot.

	@method restoreState
	@within DropTable
	@param savedState unknown -- A saved progress record, or nil.
	@param rng Prng? -- A stream to update if a snapshot includes RNG state.
	@return Pity.PityState -- New writable progress for this table.
]=]
function DropTable.restoreState<T>(self: InternalTable<T>, savedState: unknown, rng: Prng.Prng?): Pity.PityState
	checkOwner(self, if type(savedState) == "table" then savedState :: Pity.PityState else nil)
	local state = Snapshot.restore(self._id, policyFor(self), savedState, rng)
	stateOwners[state] = self
	return state
end

--[=[
	Copies progress and optional RNG state into a versioned record for storage.
	Set a stable `Options.id` before taking snapshots.

	@method snapshotState
	@within DropTable
	@param state Pity.PityState? -- Required for pity and knockout.
	@param rng Prng? -- The current stream if you want to resume seeded replay.
	@return StateSnapshot -- A copy independent of the live state.
]=]
function DropTable.snapshotState<T>(
	self: InternalTable<T>,
	state: Pity.PityState?,
	rng: Prng.Prng?
): Snapshot.StateSnapshot
	checkOwner(self, state)
	local policy = policyFor(self)
	assert(policy == nil or state ~= nil, "Stateful snapshots require player state")
	return Snapshot.create(self._id, policy, state, rng)
end

--[=[
	Resets an existing state and restores a full knockout pool where applicable.

	@method resetState
	@within DropTable
	@param state Pity.PityState -- Player progress to reset.
]=]
function DropTable.resetState<T>(self: InternalTable<T>, state: Pity.PityState)
	checkOwner(self, state)
	local policy = policyFor(self)
	if policy then
		Pity.resetState(policy, state)
	else
		state.pulls = 0
		state.remainingPool = nil
	end
	stateOwners[state] = self
end

--[=[
	Reads the next pity chance or remaining knockout tickets using this table's policy.
	For weighted tables with no pity policy, returns nil.

	@method preview
	@within DropTable
	@param state Pity.PityState? -- The current player progress, or nil for fresh progress.
	@return Pity.PityPreview? -- Information for displaying pity progress.
]=]
function DropTable.preview<T>(self: InternalTable<T>, state: Pity.PityState?): Pity.PityPreview?
	checkOwner(self, state)
	local mode = self._mode
	if mode.kind == "Weighted" then
		return nil
	end
	return Pity.preview(mode.policy, state or { pulls = 0 }, if mode.kind == "Pity" then mode.baseChance else nil)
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
	checkOwner(self, state)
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

local function ticketCounts(pool: { read [number]: string }): { [string]: number }
	local counts: { [string]: number } = {}
	for _, id in pool do
		counts[id] = (counts[id] or 0) + 1
	end
	return counts
end

local function checkBatchCount(count: number)
	assert(
		type(count) == "number" and count >= 0 and count <= Limits.maxPulls and count % 1 == 0,
		"DropTable batch count must be a nonnegative safe integer"
	)
	assert(count <= Limits.maxBatch, "DropTable batch count cannot exceed 10000")
end

--[=[
	Returns each reward's probability of appearing at least once in the batch.
	An unavailable finite knockout batch returns its usual failure details.
	Computing pity odds is limited to 256 rolls.

	@method getBatchRates
	@within DropTable
	@param count number -- Number of draws to consider.
	@param state Pity.PityState? -- Player progress, or nil for a fresh player.
	@return {RewardRate}? -- Chance of each reward appearing at least once.
	@return RollFailure? -- Available tickets if a finite batch cannot proceed.
]=]
function DropTable.getBatchRates<T>(
	self: InternalTable<T>,
	count: number,
	state: Pity.PityState?
): ({ RewardRate<T> }?, RollFailure?)
	checkBatchCount(count)
	checkOwner(self, state)
	local mode = self._mode
	local rates: { RewardRate<T> } = {}
	if mode.kind == "Knockout" then
		local pool: { read [number]: string } = if state and state.remainingPool
			then state.remainingPool
			else mode.policy.pool
		if not mode.policy.autoRefill and count > #pool then
			return nil, { reason = "InsufficientKnockoutEntries", available = #pool }
		end
		local remaining = ticketCounts(pool)
		local refill = ticketCounts(mode.policy.pool)
		local initialDraws = math.min(count, #pool)
		local refillDraws = math.min(count - initialDraws, #mode.policy.pool)
		for index, reward in self._rewards do
			local first = BatchOdds.knockout(remaining[reward.id] or 0, #pool, initialDraws)
			local later = BatchOdds.knockout(refill[reward.id] or 0, #mode.policy.pool, refillDraws)
			rates[index] = { id = reward.id, value = reward.value, chance = first + (1 - first) * later }
		end
	elseif mode.kind == "Pity" then
		assert(count <= Limits.maxPityOddsBatch, "DropTable pity batch odds cannot exceed 256 rolls")
		local chances: { [number]: number } = {}
		local policy = mode.policy
		local baseChance = mode.baseChance
		local function chanceAt(pulls: number): number
			local chance = chances[pulls]
			if chance == nil then
				chance = Pity.getNextChance(policy, { pulls = pulls }, baseChance)
				chances[pulls] = chance
			end
			return chance
		end
		local pulls = if state then state.pulls else 0
		for index, reward in self._rewards do
			local chance = BatchOdds.pity(policy, chanceAt, pulls, count, reward.pityEligible, reward.chanceInPool)
			rates[index] = { id = reward.id, value = reward.value, chance = chance }
		end
	else
		for index, reward in self._rewards do
			rates[index] =
				{ id = reward.id, value = reward.value, chance = BatchOdds.weighted(reward.chanceInPool, count) }
		end
	end
	return rates, nil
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
	checkOwner(self, state)
	local failure = checkRollState(mode, state, 1)
	if failure then
		return nil, failure
	end
	if mode.kind == "Weighted" then
		return rollOne(mode, nil, rng or Prng.new())
	end
	local result = rollOne(mode, state, stageRng(rng), rng)
	stateOwners[assert(state, "DropTable rolls with pity require state")] = self
	return result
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
	@param count number -- An integer from 0 to 10000. Zero returns an empty result.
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
	checkBatchCount(count)
	local mode = self._mode
	local state, rng = rollArguments(mode, stateOrRng, stream)
	checkOwner(self, state)
	if count == 0 then
		assert(mode.kind == "Weighted" or state ~= nil, "DropTable rolls with pity require state")
		return {}
	end

	local failure = checkRollState(mode, state, count)
	if failure then
		return nil, failure
	end
	local activeRng = stageRng(rng)
	if count == 1 and mode.kind == "Knockout" then
		local result = rollOne(mode, state, activeRng, rng)
		stateOwners[assert(state, "DropTable rolls with pity require state")] = self
		return { result }
	end

	local activeState: Pity.PityState? = nil
	if mode.kind ~= "Weighted" and state then
		local pool = if mode.kind == "Knockout" then state.remainingPool else nil
		activeState = { pulls = state.pulls, remainingPool = if pool then table.clone(pool) else nil }
	end
	local results: { RollResult<T> } = {}
	for index = 1, count do
		results[index] = rollOne(mode, activeState, activeRng)
	end

	commitRng(rng, activeRng)
	if state and activeState then
		if mode.kind == "Knockout" then
			local currentPool = state.remainingPool
			local stagedPool = activeState.remainingPool
			if currentPool and stagedPool then
				table.clear(currentPool)
				table.move(stagedPool, 1, #stagedPool, 1, currentPool)
			else
				state.remainingPool = stagedPool
			end
		end
		state.pulls = activeState.pulls
		stateOwners[state] = self
	end
	return results
end

return DropTable
