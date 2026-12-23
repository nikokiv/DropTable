--!strict

local Pity = require("./Pity")
local Prng = require("./Prng")

type Kind = "Weighted" | "Hard" | "Soft" | "Knockout"

export type StateSnapshot = {
	schemaVersion: number,
	tableId: string,
	kind: Kind,
	state: Pity.PityState,
	ticketPool: { string }?,
	rngState: { number }?,
}

local Snapshot = {}
local VERSION = 1

local function policyKind(policy: Pity.PityPolicy?): Kind
	return if policy then policy.kind else "Weighted"
end

local function migratePool(
	oldPool: { read [number]: string },
	remaining: { string },
	policy: Pity.KnockoutPolicy
): { string }
	local consumed: { [string]: number } = {}
	for _, id in oldPool do
		consumed[id] = (consumed[id] or 0) + 1
	end
	for _, id in remaining do
		consumed[id] -= 1
	end

	local needed: { [string]: number } = {}
	for _, id in policy.pool do
		local used = consumed[id] or 0
		if used > 0 then
			consumed[id] = used - 1
		else
			needed[id] = (needed[id] or 0) + 1
		end
	end

	local pool: { string } = {}
	for _, id in remaining do
		if (needed[id] or 0) > 0 then
			table.insert(pool, id)
			needed[id] -= 1
		end
	end
	for _, id in policy.pool do
		if (needed[id] or 0) > 0 then
			table.insert(pool, id)
			needed[id] -= 1
		end
	end
	return pool
end

function Snapshot.create(id: string?, policy: Pity.PityPolicy?, state: Pity.PityState?, rng: Prng.Prng?): StateSnapshot
	assert(id ~= nil, "Set a stable DropTable id before saving a snapshot")
	local progress = if policy then Pity.restoreState(policy, state) else Pity.createState()
	return {
		schemaVersion = VERSION,
		tableId = id,
		kind = policyKind(policy),
		state = progress,
		ticketPool = if policy and policy.kind == "Knockout" then table.clone(policy.pool) :: { string } else nil,
		rngState = if rng then rng:getState() else nil,
	}
end

function Snapshot.restore(id: string?, policy: Pity.PityPolicy?, saved: unknown, rng: Prng.Prng?): Pity.PityState
	local record = if type(saved) == "table" then saved :: { [string]: unknown } else nil
	if
		record == nil
		or (
			rawget(record, "schemaVersion") == nil
			and rawget(record, "tableId") == nil
			and rawget(record, "state") == nil
		)
	then
		return if policy then Pity.restoreState(policy, saved) else Pity.createState()
	end
	assert(rawget(record, "schemaVersion") == VERSION, "Unsupported DropTable snapshot version")
	assert(id ~= nil and rawget(record, "tableId") == id, "Snapshot belongs to another DropTable")
	assert(rawget(record, "kind") == policyKind(policy), "Snapshot policy kind differs from the DropTable")
	local state = rawget(record, "state")
	assert(type(state) == "table", "Missing DropTable snapshot progress")

	local progress: Pity.PityState
	if policy and policy.kind == "Knockout" then
		local oldPool = rawget(record, "ticketPool")
		assert(type(oldPool) == "table", "Missing DropTable snapshot ticket pool")
		-- Validate the remaining tickets against the original template before migrating.
		local oldPolicy = Pity.knockout({ pool = oldPool :: { string } })
		progress = Pity.restoreState(oldPolicy, state)
		local remaining = assert(progress.remainingPool, "Missing restored knockout pool")
		progress.remainingPool = migratePool(oldPolicy.pool, remaining, policy)
	else
		progress = if policy then Pity.restoreState(policy, state) else Pity.createState()
	end
	local rngState = rawget(record, "rngState")
	if rng and rngState ~= nil then
		rng:setState(rngState :: { number })
	end
	return progress
end

return Snapshot
