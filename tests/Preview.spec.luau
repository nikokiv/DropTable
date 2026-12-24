--!strict

local DropTable = require("@src")
local Test = require("./Test")

return function(test: Test.Case)
	test("preview reports duplicate reward rows and explicit misses in declaration order", function()
		local entries: { DropTable.RawEntry } = {
			{ kind = "item", id = "Gold", weight = 2, options = { qty = { min = 1000, max = 2000 } } },
			{ kind = "item", id = "Gold", weight = 1, options = { qty = { min = 5000, max = 10000 } } },
			{ kind = "nothing", weight = 1 },
		}
		local loot = DropTable.fromData(entries)
		local preview: { DropTable.PreviewEntry } = loot:getPreview()
		local small, large, miss = preview[1], preview[2], preview[3]
		assert(small.kind == "item" and large.kind == "item", "expected both Gold rows")
		Test.equal(small.id, large.id)
		Test.equal(small.qty.max, 2000)
		Test.equal(large.qty.min, 5000)
		Test.equalArray({ small.chance, large.chance, miss.chance }, { 0.5, 0.25, 0.25 })
		Test.equal(miss.kind, "nothing")
	end)

	test("next-draw preview agrees with rolling through soft pity and stock depletion", function()
		local loot =
			DropTable.new():addNothing(3):add("Gold", 1, { pity = { softStart = 2, hardAt = 3 }, stock = 1 }):build()
		local fresh = loot:getPreview()
		Test.equal(fresh[2].chance, 0.25)
		local _, missed = loot:roll({
			state = loot:createState(),
			rng = function()
				return 0
			end,
		})
		Test.equal(loot:getPreview({ state = missed })[2].chance, 0.625)
		local _, twice = loot:roll({
			state = missed,
			rng = function()
				return 0
			end,
		})
		Test.equal(loot:getPreview({ state = twice })[2].chance, 1)
		local result, depleted = loot:roll({ state = twice })
		Test.equal(result[1].id, "Gold")
		local rows = loot:getPreview({ state = depleted })
		local gold = rows[2]
		assert(gold.kind == "item", "expected a Gold row")
		Test.equal(gold.remainingStock, 0)
		Test.equal(gold.chance, 0)
		Test.equal(rows[1].chance, 1)
	end)

	test("nested preview shows current conditional odds and looks only one child draw ahead", function()
		local child = DropTable.new():add("Gold", 1, { stock = 1 }):addNothing(1):build()
		local loot = DropTable.fromData({
			{ kind = "table", key = "bonus", tableId = "gold", weight = 1, options = { qty = { min = 2, max = 3 } } },
			{ kind = "nothing", weight = 1 },
		}, { gold = child })
		local fresh = loot:getPreview()[1]
		assert(fresh.kind == "table", "expected a subtable")
		Test.equal(fresh.chance, 0.5)
		Test.equal(fresh.children[1].chance, 0.5)
		Test.equal(fresh.qty.max, 3)
		local _, progress = loot:roll({
			state = loot:createState(),
			rng = function()
				return 0
			end,
		})
		local branch = loot:getPreview({ state = progress })[1]
		assert(branch.kind == "table", "expected a subtable")
		Test.equal(branch.chance, 0.5)
		Test.equal(branch.children[1].chance, 0)
		Test.equal(branch.children[2].chance, 1)
		Test.equal(fresh.children[1].chance, 0.5)
		Test.expectError("State belongs to another", function()
			loot:getPreview({ state = child:createState() })
		end)
	end)

	test("preview leaves all row chances at zero when the drop table is exhausted", function()
		local loot = DropTable.new():add("Gold", 1, { stock = 0, pity = { hardAt = 1 } }):build()
		Test.equal(loot:getPreview()[1].chance, 0)
	end)
end
