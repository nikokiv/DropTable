--!strict

local Test = {}

export type Case = (name: string, run: () -> ()) -> ()
type Suite = (test: Case) -> ()

function Test.run(suites: { Suite })
	local passed = 0
	local failed = 0

	local function test(name: string, run: () -> ())
		local ok, err = pcall(run)
		if ok then
			passed += 1
			print("PASS " .. name)
		else
			failed += 1
			print(string.format("FAIL %s\n  %s", name, tostring(err)))
		end
	end

	for _, suite in suites do
		suite(test)
	end

	print(string.format("\n%d passed, %d failed", passed, failed))
	assert(failed == 0, "DropTable tests failed")
end

function Test.equal<T>(actual: T, expected: T)
	assert(actual == expected, string.format("expected %s, got %s", tostring(expected), tostring(actual)))
end

function Test.equalArray<T>(actual: { read [number]: T }, expected: { read [number]: T })
	Test.equal(#actual, #expected)
	for index, value in expected do
		Test.equal(actual[index], value)
	end
end

function Test.expectError(message: string, run: () -> ())
	local ok, err = pcall(run)
	assert(not ok, "expected an error containing " .. message)
	assert(string.find(tostring(err), message, 1, true), "unexpected error: " .. tostring(err))
end

return Test
