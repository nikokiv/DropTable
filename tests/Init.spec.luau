--!strict

local DropTable = require("@src")
local Test = require("./Test")

return function(test: Test.Case)
	test("package root exposes the seeded RNG constructor", function()
		local rng = DropTable.Prng.new(42)
		local replay = DropTable.Prng.new(42)
		Test.equal(rng:nextUint32(), replay:nextUint32())
	end)

	test("builder and raw data create drop tables through the package root", function()
		local builder: DropTable.DropTableBuilder = DropTable.new()
		local child: DropTable.DropTable = builder:add("Gold", 10):build()
		local entries: { DropTable.RawEntry } = {
			{ kind = "item", id = "Silver", weight = 1, options = { qty = { min = 2 } } },
			{ kind = "table", key = "bonus", tableId = "gold", weight = 2 },
			{ kind = "nothing", weight = 3 },
		}
		local loot: DropTable.DropTable = DropTable.fromData(entries, { gold = child })
		assert(table.isfrozen(loot))
		assert(table.isfrozen(builder:addNothing(1):addTable("bonus", loot, 1):build()))
	end)
end
