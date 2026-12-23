--!strict

local DropTable = require("@src")
local Test = require("./Test")

return function(test: Test.Case)
	test("package root exposes the RNG constructor", function()
		assert(type(DropTable.newRandom) == "function", "expected the public RNG constructor")
		assert((DropTable :: any).Prng == nil, "expected the PRNG module to stay internal")

		local rng = DropTable.newRandom(42)
		local replay = DropTable.newRandom(42)
		Test.equal(rng:nextUint32(), replay:nextUint32())
	end)
end
