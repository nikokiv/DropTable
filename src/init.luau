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
export type DropTableState = Tables.DropTableState
export type SerializedDropTableState = Tables.SerializedDropTableState
export type RollOptions = Tables.RollOptions
export type BatchRollOptions = Tables.BatchRollOptions
export type DropResult = Tables.DropResult
export type PreviewOptions = Tables.PreviewOptions
export type PreviewEntry = Tables.PreviewEntry
export type Rng = Tables.Rng
export type Prng = Prng.Prng

--[=[
	@prop Prng Prng
	@within DropTable
	Creates random streams through [Prng.new].
]=]
return table.freeze({
	new = Tables.new,
	fromData = Tables.fromData,
	Prng = table.freeze({ new = Prng.new }),
})
