--!strict

local AliasSpec = require("./Alias.spec")
local DefinitionSpec = require("./Definition.spec")
local InitSpec = require("./Init.spec")
local OddsSpec = require("./Odds.spec")
local PitySpec = require("./Pity.spec")
local PreviewSpec = require("./Preview.spec")
local PrngSpec = require("./Prng.spec")
local RollSpec = require("./Roll.spec")
local Test = require("./Test")

Test.run({ InitSpec, PrngSpec, PitySpec, AliasSpec, DefinitionSpec, OddsSpec, RollSpec, PreviewSpec })
