--!strict

local DropTable = require("@src")
local Test = require("./Test")

return function(test: Test.Case)
	test("duplicate reward IDs are independent and stateful duplicates require entry IDs", function()
		DropTable.new():add("Gold", 2, { qty = { min = 1000 } }):add("Gold", 1, { qty = { min = 5000 } }):build()
		Test.expectError("requires an entryId", function()
			DropTable.new():add("Gold", 2, { stock = 1 }):add("Gold", 1):build()
		end)
		Test.expectError("Duplicate DropTable entry key", function()
			DropTable.new():add("Gold", 2, { entryId = "same" }):add("Gold", 1, { entryId = "same" }):build()
		end)
	end)

	test("build snapshots builder rows, quantities, and pity configs", function()
		local qty = { min = 2, max = 3 }
		local pity: { hardAt: number, softStart: number?, softStep: number?, curve: ((number, number) -> number)? } =
			{ hardAt = 4 }
		local builder = DropTable.new():add("Gold", 1, { qty = qty, pity = pity })
		local loot = builder:build()
		qty.min = 1
		pity.hardAt = 2
		builder:addNothing(2)
		Test.equal(#loot._entries, 1)
		Test.equal(loot._entries[1].min, 2)
		Test.equal(loot._policies["entry:Gold"].hardLimit, 4)
	end)

	test("both construction paths reject invalid weights and quantities", function()
		for _, bad in { -1, math.huge, 0 / 0 } do
			Test.expectError("weight must be finite", function()
				DropTable.new():add("Gold", bad):build()
			end)
			Test.expectError("weight must be finite", function()
				DropTable.fromData({ { kind = "nothing", weight = bad } })
			end)
		end
		Test.expectError("quantity range", function()
			DropTable.new():add("Gold", 1, { qty = { min = 5, max = 3 } }):build()
		end)
		Test.expectError("Total DropTable weight must be finite", function()
			DropTable.new():add("Gold", 1e308):addNothing(1e308):build()
		end)
		Test.expectError("dense array", function()
			DropTable.fromData({ [2] = { kind = "nothing", weight = 1 } })
		end)
	end)

	test("pity groups accept one shared config and reject conflicts", function()
		DropTable.new()
			:add("A", 1, { pityGroup = "rare" })
			:add("B", 1, { pityGroup = "rare", pity = { hardAt = 2 } })
			:build()
		Test.expectError("must have a pity config", function()
			DropTable.new():add("A", 1, { pityGroup = "rare" }):build()
		end)
		Test.expectError("conflicting configs", function()
			DropTable.new()
				:add("A", 1, { pityGroup = "rare", pity = { hardAt = 2 } })
				:add("B", 1, { pityGroup = "rare", pity = { hardAt = 3 } })
				:build()
		end)
	end)

	test("subtables require a valid registry key and a compiled drop table", function()
		Test.expectError("Unknown DropTable registry key", function()
			DropTable.fromData({ { kind = "table", key = "bonus", tableId = "absent", weight = 1 } })
		end)
		local fake = {} :: any
		fake.child = fake
		Test.expectError("Expected a built DropTable", function()
			DropTable.new():addTable("cycle", fake, 1):build()
		end)
	end)
end
