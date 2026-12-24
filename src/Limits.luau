--!strict

return table.freeze({
	maxPulls = 2 ^ 53 - 1,
	maxBatch = 10_000,
	maxExpandedDraws = 100_000,
	maxPreviewEntries = 100_000,
	maxDepth = 64,
})
