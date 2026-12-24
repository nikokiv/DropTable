--!strict

local Alias = require("./Alias")
local Pity = require("./Pity")

type Entry = {
	read key: string?,
	read weight: number,
	read stock: number?,
	read pityKey: string?,
}

type Counts = { read [string]: number }

type Group = {
	key: string,
	weight: number,
	rarest: number,
	first: number,
	target: number,
}

export type DrawOdds = {
	read sampler: Alias.AliasSampler?,
	read certain: number?,
	read eligiblePity: { read [string]: boolean },
}

local Odds = {}

function Odds.fromWeights(weights: { number }, eligiblePity: { [string]: boolean }): DrawOdds
	local first: number? = nil
	local frozenPity = table.freeze(eligiblePity)
	for index, weight in weights do
		if weight > 0 then
			if first then
				local odds: DrawOdds = { sampler = table.freeze(Alias.new(weights)), eligiblePity = frozenPity }
				return table.freeze(odds)
			end
			first = index
		end
	end
	local odds: DrawOdds = { certain = first, eligiblePity = frozenPity }
	return table.freeze(odds)
end

function Odds.resolve(
	entries: { read [number]: Entry },
	policies: { read [string]: Pity.PityConfig },
	spent: Counts,
	misses: Counts
): DrawOdds
	local weights: { number } = table.create(#entries, 0)
	local groupByKey: { [string]: Group } = {}
	local groups: { Group } = {}
	local eligiblePity: { [string]: boolean } = {}
	local available: { [number]: boolean } = {}
	local ordinary = 0
	local total = 0

	for index, entry in entries do
		local stock = entry.stock
		if stock ~= nil and (spent[assert(entry.key, "Stock entry is missing its key")] or 0) >= stock then
			continue
		end
		available[index] = true
		local weight = entry.weight
		weights[index] = weight
		total += weight
		local key = entry.pityKey
		if key == nil then
			ordinary += weight
		else
			local group = groupByKey[key]
			if group == nil then
				group = { key = key, weight = 0, rarest = weight, first = index, target = 0 }
				groupByKey[key] = group
				table.insert(groups, group)
				eligiblePity[key] = true
			end
			group.weight += weight
			if weight < group.rarest then
				group.rarest = weight
				group.first = index
			end
		end
	end

	local forced: Group? = nil
	local oldest = -1
	for _, group in groups do
		local waited = (misses[group.key] or 0) - (policies[group.key].hardAt - 1)
		if
			waited >= 0
			and (
				forced == nil
				or waited > oldest
				or (
					waited == oldest
					and (group.rarest < forced.rarest or (group.rarest == forced.rarest and group.first < forced.first))
				)
			)
		then
			forced = group
			oldest = waited
		end
	end
	if forced then
		if forced.weight == 0 then
			local odds: DrawOdds = { certain = forced.first, eligiblePity = table.freeze(eligiblePity) }
			return table.freeze(odds)
		end
		for index, entry in entries do
			if entry.pityKey ~= forced.key then
				weights[index] = 0
			end
		end
		return Odds.fromWeights(weights, eligiblePity)
	end

	local totalTarget = 0
	local adjusted = false
	for _, group in groups do
		local base = if total > 0 then group.weight / total else 0
		group.target = Pity.nextChance(policies[group.key], misses[group.key] or 0, base)
		totalTarget += group.target
		adjusted = adjusted or group.target ~= base
	end
	-- Retain the original weights when pity leaves the odds alone, including very small probabilities.
	if not adjusted or (totalTarget == 0 and ordinary == 0 and total > 0) then
		return Odds.fromWeights(weights, eligiblePity)
	end

	local ordinaryTarget = math.max(0, 1 - totalTarget)
	for index, entry in entries do
		if available[index] then
			local group = if entry.pityKey then groupByKey[entry.pityKey] else nil
			if group then
				weights[index] = if group.weight > 0
					then (entry.weight / group.weight) * group.target
					else if index == group.first then group.target else 0
			else
				weights[index] = if ordinary > 0 then (entry.weight / ordinary) * ordinaryTarget else 0
			end
		end
	end
	return Odds.fromWeights(weights, eligiblePity)
end

return Odds
