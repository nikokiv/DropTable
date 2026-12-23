--!strict

local AliasSpec = require("./Alias.spec")
local ApiSpec = require("./Api.spec")
local DropTableSpec = require("./DropTable.spec")
local InitSpec = require("./Init.spec")
local LifecycleSpec = require("./Lifecycle.spec")
local PitySpec = require("./Pity.spec")
local PrngSpec = require("./Prng.spec")
local Test = require("./Test")

Test.run({ InitSpec, PrngSpec, PitySpec, AliasSpec, DropTableSpec, ApiSpec, LifecycleSpec })
