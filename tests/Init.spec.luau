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

	test("package root exposes Pity for restoring, previewing, and rolling", function()
		local pity = DropTable.Pity
		local policy = pity.hard({ hardLimit = 3 })
		local state = pity.restoreState(policy, { pulls = 2 })
		local info = pity.preview(policy, state, 0.25)
		assert(info.kind == "Hard", "expected hard pity preview")
		Test.equal(info.nextIsHardPity, true)
		Test.equal(pity.roll(policy, state, 0.25, DropTable.newRandom(42)).hit, true)
	end)
end
