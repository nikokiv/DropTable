-- The standard analyzer needs the single Roblox global used by the portable RNG.
declare Random: {
	new: () -> { NextInteger: (self: any, min: number, max: number) -> number },
}
