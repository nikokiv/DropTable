--!strict

export type Quantity = { read min: number, read max: number? }
export type PityConfig = {
	read hardAt: number,
	read softStart: number?,
	read softStep: number?,
	read curve: ((pull: number, baseChance: number) -> number)?,
}
export type SubTableOptions = {
	read qty: Quantity?,
	read stock: number?,
	read pity: PityConfig?,
	read pityGroup: string?,
}
export type EntryOptions = SubTableOptions & { read entryId: string? }

export type RawEntry =
	{ read kind: "item", read id: string, read weight: number, read options: EntryOptions? }
	| { read kind: "table", read key: string, read tableId: string, read weight: number, read options: SubTableOptions? }
	| { read kind: "nothing", read weight: number }

local DropTable = {}
DropTable.__index = DropTable

type Item = { kind: "item", id: string, weight: number, options: EntryOptions? }
type SubTable = { kind: "table", key: string, child: DropTable, weight: number, options: SubTableOptions? }
type Nothing = { kind: "nothing", weight: number }
type Entry = Item | SubTable | Nothing

export type DropTable = typeof(setmetatable({} :: { read _entries: { Entry } }, DropTable))

local DropTableBuilder = {}
DropTableBuilder.__index = DropTableBuilder

export type DropTableBuilder = typeof(setmetatable({} :: { _entries: { Entry } }, DropTableBuilder))

local function compile(entries: { Entry }): DropTable
	assert(#entries > 0, "DropTable entries cannot be empty")
	return table.freeze(setmetatable({ _entries = table.freeze(table.clone(entries)) }, DropTable))
end

function DropTableBuilder.add(self: DropTableBuilder, id: string, weight: number, opts: EntryOptions?): DropTableBuilder
	local entry: Item = { kind = "item", id = id, weight = weight, options = opts }
	table.insert(self._entries, entry)
	return self
end

function DropTableBuilder.addTable(
	self: DropTableBuilder,
	key: string,
	subTable: DropTable,
	weight: number,
	opts: SubTableOptions?
): DropTableBuilder
	local entry: SubTable = { kind = "table", key = key, child = subTable, weight = weight, options = opts }
	table.insert(self._entries, entry)
	return self
end

function DropTableBuilder.addNothing(self: DropTableBuilder, weight: number): DropTableBuilder
	local entry: Nothing = { kind = "nothing", weight = weight }
	table.insert(self._entries, entry)
	return self
end

function DropTableBuilder.build(self: DropTableBuilder): DropTable
	return compile(self._entries)
end

local function new(): DropTableBuilder
	return setmetatable({ _entries = {} }, DropTableBuilder)
end

local function fromData(entries: { RawEntry }, registry: { [string]: DropTable }?): DropTable
	local builder = new()
	for _, entry in entries do
		if entry.kind == "table" then
			local child = if registry then registry[entry.tableId] else nil
			assert(child, "Unknown DropTable registry key: " .. entry.tableId)
			builder:addTable(entry.key, child, entry.weight, entry.options)
		elseif entry.kind == "nothing" then
			builder:addNothing(entry.weight)
		else
			builder:add(entry.id, entry.weight, entry.options)
		end
	end
	return builder:build()
end

return { new = new, fromData = fromData }
