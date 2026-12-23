--!strict

local InitSpec = require("./Init.spec")
local PrngSpec = require("./Prng.spec")
local Test = require("./Test")

Test.run({ InitSpec, PrngSpec })
