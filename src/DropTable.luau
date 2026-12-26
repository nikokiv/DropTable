--!strict

local Limits = require("./Limits")
local Odds = require("./Odds")
local Pity = require("./Pity")
local Prng = require("./Prng")
local State = require("./State")

--[=[
	@interface Quantity
	@within DropTable
	.min number -- Inclusive positive integer minimum.
	.max number? -- Inclusive maximum. Defaults to min.
]=]
export type Quantity = { read min: number, read max: number? }
export type PityConfig = Pity.PityConfig
--[=[
	@interface SubTableOptions
	@within DropTable
	.qty Quantity? -- Inclusive range for the number of child draws. Defaults to one.
	.stock number? -- Selections allowed per player state.
	.pity PityConfig? -- Pity settings for this entry or its group.
	.pityGroup string? -- Name of a shared counter within this drop table.
]=]
export type SubTableOptions = {
	read qty: Quantity?,
	read stock: number?,
	read pity: PityConfig?,
	read pityGroup: string?,
}
--[=[
	@interface EntryOptions
	@within DropTable
	.qty Quantity? -- Inclusive range for the quantity awarded. Defaults to one.
	.stock number? -- Selections allowed per player state.
	.pity PityConfig? -- Pity settings for this entry or its group.
	.pityGroup string? -- Name of a shared counter within this drop table.
	.entryId string? -- Stable row key. Required on duplicate rewards that use stock or pity.
]=]
export type EntryOptions = SubTableOptions & { read entryId: string? }

--[=[
	@type RawEntry { kind: "item", id: string, weight: number, options: EntryOptions? } | { kind: "table", key: string, tableId: string, weight: number, options: SubTableOptions? } | { kind: "nothing", weight: number }
	@within DropTable
	A record accepted by [DropTable.fromData]. For a table entry, tableId looks up a compiled
	child in the registry. The key identifies this branch and its saved progress within the parent.
]=]
export type RawEntry =
	{ read kind: "item", read id: string, read weight: number, read options: EntryOptions? }
	| { read kind: "table", read key: string, read tableId: string, read weight: number, read options: SubTableOptions? }
	| { read kind: "nothing", read weight: number }

export type DropTableState = State.DropTableState
export type SerializedDropTableState = State.SerializedDropTableState
export type Rng = Prng.Prng | (() -> number)
--[=[
	@interface RollOptions
	@within DropTable
	.state DropTableState? -- Required if this drop table or any child uses pity or stock.
	.rng Prng | (() -> number)? -- Optional seeded stream or a callback returning a number in the range [0, 1).
]=]
export type RollOptions = { read state: DropTableState?, read rng: Rng? }
--[=[
	@interface BatchRollOptions
	@within DropTable
	.state DropTableState? -- Required if this drop table or any child uses pity or stock.
	.rng Prng | (() -> number)? -- Optional seeded stream or a callback returning a number in the range [0, 1).
	.merge boolean? -- Combine quantities by reward ID in first-hit order.
]=]
export type BatchRollOptions = RollOptions & { read merge: boolean? }
--[=[
	@interface DropResult
	@within DropTable
	.id string -- The awarded reward ID.
	.qty number -- The positive quantity awarded.
]=]
export type DropResult = { id: string, qty: number }

--[=[
	@interface PreviewOptions
	@within DropTable
	.state DropTableState? -- Player progress. Defaults to fresh-player odds.
]=]
export type PreviewOptions = { read state: DropTableState? }
type PreviewQuantity = { min: number, max: number }
--[=[
	@type PreviewEntry { kind: "item", id: string, entryId: string?, chance: number, qty: { min: number, max: number }, remainingStock: number? } | { kind: "table", key: string, chance: number, qty: { min: number, max: number }, remainingStock: number?, children: { PreviewEntry } } | { kind: "nothing", chance: number }
	@within DropTable
	A next-draw row. Chances are fractions from 0 to 1. For table rows, qty describes child draw
	counts and children describe the first draw conditional on entering the branch. If none of
	the rows at a level can be selected, their chances are all zero and the draw is an implicit miss.
]=]
export type PreviewEntry =
	{
		kind: "item",
		id: string,
		entryId: string?,
		chance: number,
		qty: PreviewQuantity,
		remainingStock: number?,
	}
	| {
		kind: "table",
		key: string,
		chance: number,
		qty: PreviewQuantity,
		remainingStock: number?,
		children: { PreviewEntry },
	}
	| { kind: "nothing", chance: number }

--[=[
	@class DropTable
	An immutable drop table with weighted rewards, pity, stock, and nested drop tables.
]=]
local DropTable = {}
DropTable.__index = DropTable

type Item = { kind: "item", id: string, weight: number, options: EntryOptions? }
type SubTable = { kind: "table", key: string, child: DropTable, weight: number, options: SubTableOptions? }
type Nothing = { kind: "nothing", weight: number }
type Entry = Item | SubTable | Nothing

type CompiledEntry = {
	read kind: "item" | "table" | "nothing",
	read id: string?,
	read key: string?,
	read child: DropTable?,
	read weight: number,
	read min: number,
	read max: number,
	read stock: number?,
	read pityKey: string?,
}
type Definition = {
	read _entries: { read [number]: CompiledEntry },
	read _policies: { read [string]: PityConfig },
	read _stateful: boolean,
	read _staticOdds: Odds.DrawOdds?,
	read _depth: number,
}
export type DropTable = typeof(setmetatable({} :: Definition, DropTable))

--[=[
	@class DropTableBuilder
	Collects entries to build a [DropTable]. Each add method returns the builder for chaining.
]=]
local DropTableBuilder = {}
DropTableBuilder.__index = DropTableBuilder

export type DropTableBuilder = typeof(setmetatable({} :: { _entries: { Entry } }, DropTableBuilder))

-- Only previously compiled, immutable drop tables can be children, so a cycle cannot be constructed.
local compiled: { [DropTable]: boolean } = setmetatable({}, { __mode = "k" })

local function isKey(value: unknown): boolean
	return type(value) == "string" and value ~= ""
end

local function isInteger(value: unknown, min: number, max: number): boolean
	return type(value) == "number" and value >= min and value <= max and value % 1 == 0
end

local function compile(entries: { Entry }): DropTable
	assert(#entries > 0, "DropTable entries cannot be empty")
	local counts: { [string]: number } = {}
	for _, entry in entries do
		if entry.kind == "item" then
			assert(isKey(entry.id), "DropTable reward ID must be a nonempty string")
			counts[entry.id] = (counts[entry.id] or 0) + 1
		end
	end

	local rows: { CompiledEntry } = {}
	local policies: { [string]: PityConfig } = {}
	local keys: { [string]: boolean } = {}
	local stateful = false
	local hasLocalState = false
	local depth = 1
	local weights: { number } = {}
	local total = 0
	for _, entry in entries do
		local weight = entry.weight
		assert(
			type(weight) == "number" and weight >= 0 and weight < math.huge,
			"DropTable weight must be finite and >= 0"
		)
		total += weight
		table.insert(weights, weight)
		local options = if entry.kind == "nothing" then nil else entry.options
		assert(options == nil or type(options) == "table", "DropTable entry options must be a table")
		local qty = if options then options.qty else nil
		assert(qty == nil or type(qty) == "table", "DropTable qty must be a table")
		local min = if qty then qty.min else 1
		local max = if qty and qty.max ~= nil then qty.max else min
		local quantityLimit = if entry.kind == "table" then Limits.maxBatch else Limits.maxPulls
		assert(
			isInteger(min, 1, quantityLimit) and isInteger(max, min, quantityLimit) and max - min < 2 ^ 32,
			"Invalid DropTable quantity range"
		)

		local stock = if options then options.stock else nil
		assert(
			stock == nil or isInteger(stock, 0, Limits.maxPulls),
			"DropTable stock must be a nonnegative safe integer"
		)
		local config = if options then options.pity else nil
		assert(config == nil or type(config) == "table", "DropTable pity must be a table")
		local group = if options then options.pityGroup else nil
		assert(group == nil or isKey(group), "DropTable pityGroup must be a nonempty string")
		local tracksState = stock ~= nil or config ~= nil or group ~= nil
		local id, key, child
		if entry.kind == "item" then
			id = entry.id
			local explicitKey = if entry.options then entry.options.entryId else nil
			assert(explicitKey == nil or isKey(explicitKey), "DropTable entryId must be a nonempty string")
			if tracksState and explicitKey == nil then
				assert(counts[id] == 1, "Duplicate stateful DropTable reward requires an entryId: " .. id)
				key = id
			else
				key = explicitKey
			end
		elseif entry.kind == "table" then
			key = entry.key
			child = entry.child
			assert(isKey(key), "DropTable subtable key must be a nonempty string")
			assert(type(child) == "table" and compiled[child], "Expected a built DropTable as a subtable")
			stateful = stateful or child._stateful
			depth = math.max(depth, child._depth + 1)
		end
		if key ~= nil then
			assert(not keys[key], "Duplicate DropTable entry key: " .. key)
			keys[key] = true
		end

		local pityKey = if type(group) == "string"
			then "group:" .. group
			else if config and type(key) == "string" then "entry:" .. key else nil
		if config then
			local policy = Pity.compile(config)
			local groupKey = assert(pityKey, "Pity entry is missing its key")
			local previous = policies[groupKey]
			assert(
				previous == nil or Pity.sameConfig(previous, policy),
				"DropTable pity group has conflicting configs: " .. groupKey
			)
			policies[groupKey] = previous or policy
		end
		hasLocalState = hasLocalState or tracksState
		local row: CompiledEntry = {
			kind = entry.kind,
			id = id,
			key = key,
			child = child,
			weight = weight,
			min = min,
			max = max,
			stock = stock,
			pityKey = pityKey,
		}
		table.insert(rows, table.freeze(row))
	end

	for _, row in rows do
		assert(row.pityKey == nil or policies[row.pityKey] ~= nil, "DropTable pity group must have a pity config")
	end
	assert(total < math.huge, "Total DropTable weight must be finite")
	-- A zero-weight row may still be reachable via hard pity.
	assert(total > 0 or next(policies) ~= nil, "DropTable requires positive total weight or a pity config")
	assert(depth <= Limits.maxDepth, "DropTable cannot exceed 64 nested levels")
	local definition: Definition = {
		_entries = table.freeze(rows),
		_policies = table.freeze(policies),
		_stateful = stateful or hasLocalState,
		_staticOdds = if hasLocalState then nil else Odds.fromWeights(weights, {}),
		_depth = depth,
	}
	local loot = table.freeze(setmetatable(definition, DropTable))
	compiled[loot] = true
	return loot
end

--[=[
	@method add
	@within DropTableBuilder
	@param id string -- Reward ID. Multiple rows can award the same ID.
	@param weight number -- Finite, nonnegative relative weight.
	@param opts EntryOptions? -- Quantity, stock and pity settings, and an optional stable row key.
	@return DropTableBuilder -- The builder.
]=]
function DropTableBuilder.add(self: DropTableBuilder, id: string, weight: number, opts: EntryOptions?): DropTableBuilder
	local entry: Item = { kind = "item", id = id, weight = weight, options = opts }
	table.insert(self._entries, entry)
	return self
end

--[=[
	@method addTable
	@within DropTableBuilder
	@param key string -- Unique key for this entry and its nested state.
	@param subTable DropTable -- A previously built drop table.
	@param weight number -- Finite, nonnegative relative weight.
	@param opts SubTableOptions? -- Child draw count, stock, and pity settings.
	@return DropTableBuilder -- The builder.
]=]
function DropTableBuilder.addTable(
	self: DropTableBuilder,
	key: string,
	subTable: DropTable,
	weight: number,
	opts: SubTableOptions?
): DropTableBuilder
	local entry: SubTable = { kind = "table", key = key, child = subTable, weight = weight, options = opts }
	table.insert(self._entries, entry)
	return self
end

--[=[
	Adds an explicit miss that produces an empty reward list and can advance pity.

	@method addNothing
	@within DropTableBuilder
	@param weight number -- Finite, nonnegative relative weight.
	@return DropTableBuilder -- The builder.
]=]
function DropTableBuilder.addNothing(self: DropTableBuilder, weight: number): DropTableBuilder
	local entry: Nothing = { kind = "nothing", weight = weight }
	table.insert(self._entries, entry)
	return self
end

--[=[
	Validates entries and creates a reusable definition from the builder's current entries.
	A table with zero total weight requires a pity configuration. A zero-weight entry without pity
	has no chance to drop.
	The combined base weight must be finite. The root and its descendants can span at most 64 levels.

	@method build
	@within DropTableBuilder
	@return DropTable -- The compiled drop table.
]=]
function DropTableBuilder.build(self: DropTableBuilder): DropTable
	return compile(self._entries)
end

--[=[
	@function new
	@within DropTable
	@return DropTableBuilder -- An empty builder.
]=]
local function new(): DropTableBuilder
	return setmetatable({ _entries = {} }, DropTableBuilder)
end

--[=[
	Builds a drop table from a dense array of item, table, or nothing records.
	Item and table records can have an options field. Table records resolve tableId through the registry.

	@function fromData
	@within DropTable
	@param entries {RawEntry} -- Records in declaration order.
	@param registry {[string]: DropTable}? -- Built child drop tables by registry ID.
	@return DropTable -- The compiled drop table.
]=]
local function fromData(entries: { RawEntry }, registry: { [string]: DropTable }?): DropTable
	assert(type(entries) == "table", "DropTable entries must be a dense array")
	assert(registry == nil or type(registry) == "table", "DropTable registry must be a table")
	local size = rawlen(entries)
	local count = 0
	for index in next, entries do
		assert(isInteger(index, 1, size), "DropTable entries must be a dense array")
		count += 1
	end
	assert(count == size, "DropTable entries must be a dense array")

	local builder = new()
	for index = 1, size do
		local entry = entries[index]
		assert(type(entry) == "table", "DropTable entry must be a table")
		if entry.kind == "table" then
			assert(isKey(entry.tableId), "DropTable registry key must be a nonempty string")
			local child = if registry then rawget(registry, entry.tableId) else nil
			assert(child, "Unknown DropTable registry key: " .. entry.tableId)
			builder:addTable(entry.key, child, entry.weight, entry.options)
		elseif entry.kind == "nothing" then
			builder:addNothing(entry.weight)
		else
			assert(entry.kind == "item", "Unknown DropTable entry kind")
			builder:add(entry.id, entry.weight, entry.options)
		end
	end
	return builder:build()
end

--[=[
	@method createState
	@within DropTable
	@return DropTableState -- A fresh immutable state for this drop table.
]=]
function DropTable.createState(self: DropTable): DropTableState
	return State.new(self)
end

local function restoreProgress(self: DropTable, saved: unknown): DropTableState
	local savedPity = State.read(saved, "pity")
	local savedSpent = State.read(saved, "spent")
	local savedNested = State.read(saved, "nested")
	local pity: { [string]: number } = {}
	local spent: { [string]: number } = {}
	local nested: { [string]: DropTableState } = {}
	for key in self._policies do
		pity[key] = State.readCount(savedPity, key)
	end
	for _, entry in self._entries do
		local key = entry.key
		if key then
			if entry.stock ~= nil then
				spent[key] = State.readCount(savedSpent, key)
			end
			local child = entry.child
			local savedChild = State.read(savedNested, key)
			if child and child._stateful and type(savedChild) == "table" then
				nested[key] = restoreProgress(child, savedChild)
			end
		end
	end
	return State.new(self, pity, spent, nested)
end

--[=[
	Restores counters for matching keys. Missing or invalid counters start fresh.
	Unsupported schema versions raise an error.

	@method restoreState
	@within DropTable
	@param saved unknown -- A serialized state record or missing data.
	@return DropTableState -- An immutable state owned by this drop table.
]=]
function DropTable.restoreState(self: DropTable, saved: unknown): DropTableState
	local version = State.read(saved, "schemaVersion")
	if version == nil then
		return self:createState()
	end
	assert(version == State.schemaVersion, "Unsupported DropTable state schema version")
	return restoreProgress(self, State.read(saved, "state"))
end

--[=[
	@method serializeState
	@within DropTable
	@param state DropTableState -- Progress created or restored by this drop table.
	@return SerializedDropTableState -- A standalone versioned record for persistence.
]=]
function DropTable.serializeState(self: DropTable, state: DropTableState): SerializedDropTableState
	State.checkOwner(self, state)
	return State.serialize(state)
end

--[=[
	@method resetState
	@within DropTable
	@param state DropTableState -- The current state.
	@return DropTableState -- Fresh progress. The input remains available for rollback.
]=]
function DropTable.resetState(self: DropTable, state: DropTableState): DropTableState
	State.checkOwner(self, state)
	return self:createState()
end

local emptyCounts = table.freeze({}) :: { read [string]: number }

local function resolveOdds(self: DropTable, state: DropTableState?): Odds.DrawOdds
	local spent = if state then state.spent else emptyCounts
	local pity = if state then state.pity else emptyCounts
	return self._staticOdds or Odds.resolve(self._entries, self._policies, spent, pity)
end

local function nextFloat(rng: () -> number): number
	local value = rng()
	assert(
		type(value) == "number" and value >= 0 and value < 1,
		"DropTable RNG callback must return a number in [0, 1)"
	)
	return value
end

local function sample(odds: Odds.DrawOdds, rng: Rng): number?
	local sampler = odds.sampler
	if not sampler then
		return odds.certain
	end
	if type(rng) ~= "function" then
		return sampler:sampleIndex(rng)
	end
	local index = math.min(sampler.count, math.floor(nextFloat(rng) * sampler.count) + 1)
	local threshold = sampler.prob[index]
	if threshold == 1 or (threshold > 0 and nextFloat(rng) < threshold) then
		return index
	end
	return sampler.alias[index]
end

local function quantity(entry: CompiledEntry, rng: Rng): number
	if entry.min == entry.max then
		return entry.min
	elseif type(rng) == "function" then
		local width = entry.max - entry.min + 1
		return entry.min + math.min(width - 1, math.floor(nextFloat(rng) * width))
	end
	return rng:nextInt(entry.min, entry.max)
end

type RollContext = {
	rng: Rng,
	results: { DropResult },
	remaining: number,
}

local function draw(self: DropTable, state: DropTableState, context: RollContext): DropTableState
	assert(context.remaining > 0, "DropTable roll exceeds 100000 expanded draws")
	context.remaining -= 1
	local odds = resolveOdds(self, state)
	local index = sample(odds, context.rng)
	local entry = if index then self._entries[index] else nil
	local spent: { [string]: number }? = nil
	local pity: { [string]: number }? = nil
	local nested: { [string]: DropTableState }? = nil

	for key in odds.eligiblePity do
		local previous = state.pity[key] or 0
		local value = if entry and key == entry.pityKey then 0 else math.min(previous + 1, Limits.maxPulls)
		if value ~= previous then
			local updated = pity or (table.clone(state.pity) :: { [string]: number })
			updated[key] = if value > 0 then value else nil
			pity = updated
		end
	end

	if entry then
		if entry.stock ~= nil then
			local key = assert(entry.key, "Stock entry is missing its key")
			local updated = table.clone(state.spent) :: { [string]: number }
			updated[key] = (state.spent[key] or 0) + 1
			spent = updated
		end
		if entry.kind == "item" then
			table.insert(context.results, {
				id = assert(entry.id, "Item is missing its reward ID"),
				qty = quantity(entry, context.rng),
			})
		elseif entry.kind == "table" then
			local child = assert(entry.child, "Expected a built subtable")
			local key = assert(entry.key, "Subtable is missing its key")
			local initial = state.nested[key] or child:createState()
			local progress = initial
			for _ = 1, quantity(entry, context.rng) do
				progress = draw(child, progress, context)
			end
			if progress ~= initial then
				local updated = table.clone(state.nested) :: { [string]: DropTableState }
				updated[key] = progress
				nested = updated
			end
		end
	end

	if pity == nil and spent == nil and nested == nil then
		return state
	end
	return State.new(self, pity or state.pity, spent or state.spent, nested or state.nested)
end

local function rollMany(self: DropTable, count: number, opts: RollOptions?): ({ DropResult }, DropTableState)
	assert(opts == nil or type(opts) == "table", "DropTable roll options must be a table")
	local supplied = if opts then opts.state else nil
	if supplied ~= nil then
		State.checkOwner(self, supplied)
	else
		assert(not self._stateful, "State is required when rolling a stateful DropTable")
	end
	local state = supplied or self:createState()
	local rng = if opts then opts.rng else nil
	assert(
		rng == nil or type(rng) == "function" or (type(rng) == "table" and getmetatable(rng) == Prng),
		"DropTable rng must be a Prng or a callback"
	)
	local context: RollContext = { rng = rng or Prng.new(), results = {}, remaining = Limits.maxExpandedDraws }
	for _ = 1, count do
		state = draw(self, state, context)
	end
	return context.results, state
end

--[=[
	Rolls once and flattens any child rewards. Commit the returned state after granting the rewards.

	@method roll
	@within DropTable
	@param opts RollOptions? -- Player progress and optional random stream.
	@return {DropResult} -- Rewards in draw order.
	@return DropTableState -- Progress after the draw.
]=]
function DropTable.roll(self: DropTable, opts: RollOptions?): ({ DropResult }, DropTableState)
	return rollMany(self, 1, opts)
end

--[=[
	Rolls repeatedly, carrying pity, stock, and nested progress forward from each draw.
	The batch allows up to 100,000 draws including nested draws. If a batch errors, the input state
	is still usable and a supplied random stream may have advanced.

	@method rollMany
	@within DropTable
	@param count number -- An integer from 0 to 10,000.
	@param opts BatchRollOptions? -- Progress, random stream, and optional stack merging.
	@return {DropResult} -- Rewards in draw order, or merged in first-hit order.
	@return DropTableState -- Progress after the batch.
]=]
function DropTable.rollMany(self: DropTable, count: number, opts: BatchRollOptions?): ({ DropResult }, DropTableState)
	assert(isInteger(count, 0, Limits.maxBatch), "DropTable batch count must be an integer from 0 to 10000")
	assert(opts == nil or type(opts) == "table", "DropTable roll options must be a table")
	assert(opts == nil or opts.merge == nil or type(opts.merge) == "boolean", "DropTable merge must be a boolean")
	local results, state = rollMany(self, count, opts)
	if not (opts and opts.merge) then
		return results, state
	end
	local merged: { DropResult } = {}
	local byId: { [string]: DropResult } = {}
	for _, result in results do
		local previous = byId[result.id]
		if previous then
			assert(
				previous.qty <= Limits.maxPulls - result.qty,
				"Merged DropTable quantity exceeds the safe integer limit"
			)
			previous.qty += result.qty
		else
			byId[result.id] = result
			table.insert(merged, result)
		end
	end
	return merged, state
end

local function preview(self: DropTable, state: DropTableState?, budget: { remaining: number }): { PreviewEntry }
	assert(budget.remaining >= #self._entries, "DropTable preview exceeds 100000 entries")
	budget.remaining -= #self._entries

	local odds = resolveOdds(self, state)
	local chances = if odds.sampler then odds.sampler.chances else nil
	local entries: { PreviewEntry } = {}
	for index, entry in self._entries do
		local chance = if chances then chances[index] else if odds.certain == index then 1 else 0
		local row: PreviewEntry
		if entry.kind == "nothing" then
			row = { kind = "nothing", chance = chance }
		else
			local key = entry.key
			local spent = if state and key then state.spent[key] or 0 else 0
			local remaining = if entry.stock ~= nil then math.max(0, entry.stock - spent) else nil
			local qty = { min = entry.min, max = entry.max }
			if entry.kind == "item" then
				row = {
					kind = "item",
					id = assert(entry.id, "Item is missing its reward ID"),
					entryId = key,
					chance = chance,
					qty = qty,
					remainingStock = remaining,
				}
			else
				local child = assert(entry.child, "Expected a built subtable")
				local childKey = assert(key, "Subtable is missing its key")
				local progress = if state then state.nested[childKey] else nil
				row = {
					kind = "table",
					key = childKey,
					chance = chance,
					qty = qty,
					remainingStock = remaining,
					children = preview(child, progress, budget),
				}
			end
		end
		table.insert(entries, row)
	end
	return entries
end

--[=[
	Reports next-draw branch probabilities in declaration order. Each row has a kind and its chance.
	Item and table rows include quantity bounds and remaining stock when limited.
	A table row's children show the next child draw conditional on selecting that branch.

	@method getPreview
	@within DropTable
	@param opts PreviewOptions? -- Optional player progress.
	@return {PreviewEntry} -- Item, table, and nothing rows.
]=]
function DropTable.getPreview(self: DropTable, opts: PreviewOptions?): { PreviewEntry }
	assert(opts == nil or type(opts) == "table", "DropTable preview options must be a table")
	local state = if opts then opts.state else nil
	if state ~= nil then
		State.checkOwner(self, state)
	end
	return preview(self, state, { remaining = Limits.maxPreviewEntries })
end

table.freeze(DropTable)
table.freeze(DropTableBuilder)

return { new = new, fromData = fromData }
