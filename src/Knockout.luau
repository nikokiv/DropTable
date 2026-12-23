--!strict
--!native

local Limits = require("./Limits")
local Prng = require("./Prng")

type Policy = {
	read pool: { read [number]: string },
	read autoRefill: boolean,
}

type State = {
	pulls: number,
	remainingPool: { string }?,
}

export type Result = {
	item: string,
	remaining: number,
	refilled: boolean,
}

local Knockout = {}

function Knockout.draw(policy: Policy, state: State, rng: Prng.Prng?): (Result, number)
	assert(not table.isfrozen(state), "Knockout roll state must be writable")
	local pool = state.remainingPool
	assert(pool == nil or not table.isfrozen(pool), "Knockout remainingPool must be writable")
	local refilled = pool ~= nil and #pool == 0
	assert(not refilled or policy.autoRefill, "Knockout pool is empty and autoRefill is disabled")

	local source: { read [number]: string } = if pool ~= nil and not refilled then pool else policy.pool
	local count = #source
	assert(count > 0, "Knockout requires a pool or a configured DropTable")
	local index = (rng or Prng.new()):nextInt(1, count)
	local item = source[index]
	assert(type(item) == "string", "Knockout pool must contain reward IDs")

	return { item = item, remaining = count - 1, refilled = refilled }, index
end

function Knockout.commit(policy: Policy, state: State, result: Result, index: number)
	local pool = state.remainingPool
	local pulls = math.min(state.pulls + 1, Limits.maxPulls)

	local remaining = pool or (table.clone(policy.pool) :: { string })
	if result.refilled then
		for i, id in policy.pool do
			remaining[i] = id
		end
	end
	local count = result.remaining + 1
	remaining[index] = remaining[count]
	table.remove(remaining, count)
	if pool == nil then
		state.remainingPool = remaining
	end
	state.pulls = pulls
end

return Knockout
