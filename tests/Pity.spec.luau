--!strict

local Pity = require("@src/Pity")
local Test = require("./Test")

return function(test: Test.Case)
	test("hard pity guarantees exactly the configured pull", function()
		local hard = Pity.compile({ hardAt = 3 })
		Test.equal(Pity.nextChance(hard, 0, 0.25), 0.25)
		Test.equal(Pity.nextChance(hard, 1, 0.25), 0.25)
		Test.equal(Pity.nextChance(hard, 2, 0.25), 1)
		Test.equal(Pity.nextChance(Pity.compile({ hardAt = 1 }), 0, 0), 1)
	end)

	test("soft pity starts on the configured pull and ramps to hard pity", function()
		local soft = Pity.compile({ softStart = 3, hardAt = 5 })
		Test.equal(Pity.nextChance(soft, 1, 0.25), 0.25)
		Test.equal(Pity.nextChance(soft, 2, 0.25), 0.5)
		Test.equal(Pity.nextChance(soft, 3, 0.25), 0.75)
		Test.equal(Pity.nextChance(soft, 4, 0.25), 1)
		local fixed = Pity.compile({ softStart = 2, hardAt = 4, softStep = 0.125 })
		Test.equal(Pity.nextChance(fixed, 1, 0.25), 0.375)
		Test.equal(Pity.nextChance(fixed, 2, 0.25), 0.5)
	end)

	test("pity curves override the step and clamp to a valid chance", function()
		local soft = Pity.compile({
			softStart = 2,
			hardAt = 4,
			softStep = 0.5,
			curve = function(pull, baseChance)
				Test.equal(pull, 2)
				Test.equal(baseChance, 0.25)
				return -1
			end,
		})
		Test.equal(Pity.nextChance(soft, 1, 0.25), 0)
		Test.equal(Pity.nextChance(soft, 3, 0.25), 1)
	end)

	test("pity rejects invalid limits and invalid curve results", function()
		Test.expectError("softStart", function()
			Pity.compile({ softStart = 2, hardAt = 2 })
		end)
		Test.expectError("softStep", function()
			Pity.compile({ softStart = 2, hardAt = 3, softStep = 2 })
		end)
		Test.expectError("other than NaN", function()
			local soft = Pity.compile({
				softStart = 1,
				hardAt = 2,
				curve = function()
					return 0 / 0
				end,
			})
			Pity.nextChance(soft, 0, 0.25)
		end)
	end)
end
