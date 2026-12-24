--!strict

local Limits = require("./Limits")

type Counts = { read [string]: number }
export type DropTableState = {
	read pity: Counts,
	read spent: Counts,
	read nested: { read [string]: DropTableState },
}
export type SavedProgress = {
	pity: { [string]: number },
	spent: { [string]: number },
	nested: { [string]: SavedProgress },
}
export type SerializedDropTableState = { schemaVersion: number, state: SavedProgress }

local State = {}
State.schemaVersion = 1

local owners: { [DropTableState]: unknown } = setmetatable({}, { __mode = "k" })
local noCounts = table.freeze({}) :: Counts
local noNested = table.freeze({}) :: { read [string]: DropTableState }

function State.new(
	owner: unknown,
	pity: Counts?,
	spent: Counts?,
	nested: { read [string]: DropTableState }?
): DropTableState
	if pity and not table.isfrozen(pity) then
		table.freeze(pity)
	end
	if spent and not table.isfrozen(spent) then
		table.freeze(spent)
	end
	if nested and not table.isfrozen(nested) then
		table.freeze(nested)
	end
	local state: DropTableState = table.freeze({
		pity = pity or noCounts,
		spent = spent or noCounts,
		nested = nested or noNested,
	})
	owners[state] = owner
	return state
end

function State.checkOwner(owner: unknown, state: DropTableState)
	assert(
		type(state) == "table" and owners[state] == owner,
		"State belongs to another DropTable or was not created by it"
	)
end

function State.read(record: unknown, key: string): unknown
	return if type(record) == "table" then rawget(record :: { [string]: unknown }, key) else nil
end

function State.readCount(record: unknown, key: string): number?
	local value = State.read(record, key)
	return if type(value) == "number" and value > 0 and value <= Limits.maxPulls and value % 1 == 0 then value else nil
end

local function saveProgress(state: DropTableState): SavedProgress
	local nested: { [string]: SavedProgress } = {}
	for key, child in state.nested do
		nested[key] = saveProgress(child)
	end
	return {
		pity = table.clone(state.pity) :: { [string]: number },
		spent = table.clone(state.spent) :: { [string]: number },
		nested = nested,
	}
end

function State.serialize(state: DropTableState): SerializedDropTableState
	return { schemaVersion = State.schemaVersion, state = saveProgress(state) }
end

return State
