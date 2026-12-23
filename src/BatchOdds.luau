--!strict

local Limits = require("./Limits")
local Pity = require("./Pity")

local BatchOdds = {}

function BatchOdds.weighted(chance: number, count: number): number
	local hit = 0
	while count > 0 do
		if count % 2 == 1 then
			hit += (1 - hit) * chance
		end
		chance += (1 - chance) * chance
		count = math.floor(count / 2)
	end
	return hit
end

function BatchOdds.knockout(copies: number, size: number, count: number): number
	if copies == 0 then
		return 0
	end
	if count > size - copies then
		return 1
	end
	local hit = 0
	for draw = 0, count - 1 do
		hit += (1 - hit) * copies / (size - draw)
	end
	return hit
end

function BatchOdds.pity(
	policy: Pity.HardPityPolicy | Pity.SoftPityPolicy,
	chanceAt: (number) -> number,
	pulls: number,
	count: number,
	eligible: boolean,
	chanceInPool: number
): number
	if chanceInPool == 0 then
		return 0
	end
	-- Keep only histories that have not yet awarded this reward.
	local progress = { [pulls] = 1 }
	local hit = 0
	for _ = 1, count do
		local nextProgress: { [number]: number } = {}
		for previous, mass in progress do
			local nextPull = math.min(previous + 1, Limits.maxPulls)
			local chance = chanceAt(previous)
			local eligibleMass = mass * chance
			local ordinaryMass = mass * (1 - chance)
			if eligible then
				hit += eligibleMass * chanceInPool
				eligibleMass *= 1 - chanceInPool
			else
				hit += ordinaryMass * chanceInPool
				ordinaryMass *= 1 - chanceInPool
			end
			local resets = policy.resetOnHit or (policy.resetOnGuarantee and nextPull >= policy.hardLimit)
			if not resets then
				ordinaryMass += eligibleMass
			elseif eligibleMass > 0 then
				nextProgress[0] = (nextProgress[0] or 0) + eligibleMass
			end
			if ordinaryMass > 0 then
				nextProgress[nextPull] = (nextProgress[nextPull] or 0) + ordinaryMass
			end
		end
		progress = nextProgress
	end
	return math.clamp(hit, 0, 1)
end

return BatchOdds
