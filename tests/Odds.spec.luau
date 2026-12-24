--!strict

local DropTable = require("@src")
local Odds = require("@src/Odds")
local Test = require("./Test")

return function(test: Test.Case)
	test("shared hard pity keeps the eligible members' relative weights", function()
		local loot = DropTable.new()
			:addNothing(9)
			:add("A", 1, { pityGroup = "rare", pity = { hardAt = 2 } })
			:add("B", 3, { pityGroup = "rare", stock = 1 })
			:build()
		local odds = Odds.resolve(loot._entries, loot._policies, {}, { ["group:rare"] = 1 })
		Test.equalArray(assert(odds.sampler, "expected weighted outcomes").chances, { 0, 0.25, 0.75 })
		local depleted = Odds.resolve(loot._entries, loot._policies, { B = 1 }, { ["group:rare"] = 1 })
		Test.equal(depleted.certain, 2)
	end)

	test("hard pity orders due groups by age, rarity, then declaration", function()
		local loot = DropTable.new()
			:add("Rare", 1, { pity = { hardAt = 1 } })
			:add("Common", 2, { pity = { hardAt = 1 } })
			:add("Rare2", 1, { pity = { hardAt = 1 } })
			:build()
		Test.equal(Odds.resolve(loot._entries, loot._policies, {}, {}).certain, 1)
		Test.equal(Odds.resolve(loot._entries, loot._policies, {}, { ["entry:Common"] = 2 }).certain, 2)
	end)

	test("soft targets preserve relative ordinary weights with room left over", function()
		local loot = DropTable.new()
			:add("A", 4)
			:addNothing(2)
			:add("B", 1, { pity = { hardAt = 5, softStart = 1, softStep = 0.125 } })
			:add("C", 1, { pity = { hardAt = 5, softStart = 1, softStep = 0.125 } })
			:build()
		local chances =
			assert(Odds.resolve(loot._entries, loot._policies, {}, {}).sampler, "expected weighted outcomes").chances
		for index, expected in { 1 / 3, 1 / 6, 0.25, 0.25 } do
			assert(math.abs(chances[index] - expected) < 1e-15, "unexpected next-draw probability")
		end
		local full = assert(
			Odds.resolve(loot._entries, loot._policies, {}, { ["entry:B"] = 3, ["entry:C"] = 3 }).sampler,
			"expected weighted outcomes"
		)
		Test.equalArray(full.chances, { 0, 0, 0.5, 0.5 })
	end)
end
