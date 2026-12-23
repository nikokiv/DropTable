--!strict

local fs = require("@lune/fs")
local process = require("@lune/process")
local serde = require("@lune/serde")

local function run(program: string, args: { string }): string
	local result = process.exec(program, args)
	assert(result.ok, program .. " failed: " .. result.stderr)
	return result.stdout
end

local directory = assert(run("mktemp", { "-d" }):match("[^\r\n]+"), "mktemp returned no directory")
local ok, failure = pcall(function()
	local archive = directory .. "/droptable.zip"
	local extracted = directory .. "/package"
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

	run("unzip", { "-q", archive, "-d", extracted })
	local consumer = directory .. "/default.project.json"
	fs.writeFile(
		consumer,
		serde.encode("json", {
			name = "PackageSmokeTest",
			tree = {
				["$className"] = "DataModel",
				ReplicatedStorage = {
					["$className"] = "ReplicatedStorage",
					DropTable = { ["$path"] = "package" },
				},
			},
		})
	)
	local map = serde.decode("json", run("rojo", { "sourcemap", "--include-non-scripts", consumer }))
	local packageRoot = map.children[1].children[1]
	assert(packageRoot.className == "ModuleScript", "Wally package root must be a ModuleScript")
	assert(table.find(packageRoot.filePaths, "package/src/init.luau"), "Wally package root must load src/init.luau")
end)
fs.removeDir(directory)
if not ok then
	error(tostring(failure), 0)
end
print("PASS Wally package exposes a root ModuleScript and only includes package files")
