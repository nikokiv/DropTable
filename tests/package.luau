--!strict

local fs = require("@lune/fs")
local process = require("@lune/process")
local serde = require("@lune/serde")

local function run(program: string, args: { string }, cwd: string?): string
	local result = process.exec(program, args, { cwd = cwd })
	assert(result.ok, program .. " failed:\n" .. result.stdout .. result.stderr)
	return result.stdout
end

-- Keep the fixture within the project so the Rokit shims can resolve its tools.
if not fs.isDir(".lune") then
	fs.writeDir(".lune")
end
local template = process.cwd .. "/.lune/package-smoke.XXXXXX"
local directory = assert(run("mktemp", { "-d", template }):match("[^\r\n]+"), "mktemp returned no directory")
local ok, failure = pcall(function()
	local archive = directory .. "/droptable.zip"
	run("wally", { "package", "--output", archive })

	for path in run("unzip", { "-Z1", archive }):gmatch("[^\r\n]+") do
		assert(
			path == "wally.toml"
				or path == "LICENSE"
				or path == "default.project.json"
				or path == "src/"
				or path:match("^src/[^/]+%.luau$"),
			"Unexpected file in the Wally package: " .. path
		)
	end

	local manifest = serde.decode("json", run("wally", { "manifest-to-json" })).package
	local scope, packageName = manifest.name:match("^([^/]+)/([^/]+)$")
	assert(scope and packageName, "Expected a scoped Wally package name")
	local indexKey = scope .. "_" .. packageName .. "@" .. manifest.version
	local packagePath = "Packages/_Index/" .. indexKey .. "/" .. packageName
	fs.writeDir(directory .. "/" .. packagePath)
	run("unzip", { "-q", archive, "-d", directory .. "/" .. packagePath })

	-- Mirror Wally's installed layout and link without depending on a published version.
	fs.writeFile(
		directory .. "/Packages/DropTable.lua",
		string.format("return require(script.Parent._Index[%q][%q])\n", indexKey, packageName)
	)
	local smokeBody = [=[
local entries: { DropTable.RawEntry } = { { kind = "item", id = "Gold", weight = 1, options = { stock = 1 } } }
local loot = DropTable.fromData(entries)
local results, state = loot:roll({ state = loot:createState(), rng = DropTable.Prng.new(42) })
assert(results[1].id == "Gold" and results[1].qty == 1, "Expected a Gold reward")
assert(loot:getPreview({ state = loot:restoreState(loot:serializeState(state)) })[1].chance == 0, "Expected depleted Gold")
]=]
	local luneRequire = string.format('local DropTable = require("./%s/src")\n', packagePath)
	fs.writeFile(directory .. "/smoke.luau", luneRequire .. smokeBody)
	run("lune", { "run", "smoke.luau" }, directory)

	local robloxRequire = [=[
--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local DropTable = require(ReplicatedStorage.Packages.DropTable)
]=]
	fs.writeFile(directory .. "/Smoke.server.luau", robloxRequire .. smokeBody)
	fs.writeFile(
		directory .. "/roblox.d.luau.txt",
		fs.readFile(".github/roblox.d.luau.txt") .. "\ndeclare game: any\ndeclare script: any\n"
	)

	fs.writeFile(
		directory .. "/default.project.json",
		serde.encode("json", {
			name = "PackageSmokeTest",
			tree = {
				["$className"] = "DataModel",
				ReplicatedStorage = {
					["$className"] = "ReplicatedStorage",
					Packages = { ["$path"] = "Packages" },
				},
				ServerScriptService = {
					["$className"] = "ServerScriptService",
					Smoke = { ["$path"] = "Smoke.server.luau" },
				},
			},
		})
	)
	run("rojo", { "sourcemap", "--output", "sourcemap.json" }, directory)
	run("wally-package-types", { "--sourcemap", "sourcemap.json", "Packages/" }, directory)
	run("luau-lsp", {
		"analyze",
		"--platform=roblox",
		"--sourcemap",
		"sourcemap.json",
		"--definitions=@roblox=roblox.d.luau.txt",
		"Smoke.server.luau",
	}, directory)
end)
fs.removeDir(directory)
if not ok then
	error(tostring(failure), 0)
end
print("PASS Wally archive runs in Lune and a Rojo consumer can use the package's exported types")
