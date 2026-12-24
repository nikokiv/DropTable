--!strict

local Prng = require("@self/Prng")
local Tables = require("@self/DropTable")

export type DropTable = Tables.DropTable
export type DropTableBuilder = Tables.DropTableBuilder
export type RawEntry = Tables.RawEntry
export type EntryOptions = Tables.EntryOptions
export type SubTableOptions = Tables.SubTableOptions
export type PityConfig = Tables.PityConfig
export type Quantity = Tables.Quantity
export type Prng = Prng.Prng

return table.freeze({
	new = Tables.new,
	fromData = Tables.fromData,
	Prng = table.freeze({ new = Prng.new }),
})
