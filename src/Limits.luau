--!strict

return table.freeze({
	maxPulls = 2 ^ 53 - 1,
	maxBatch = 10_000,
	maxPityOddsBatch = 256,
	maxGeneratedTickets = 100_000,
})
