--!strict
-- Some helpers to make buffer size determination more readable.
return table.freeze({
	u8 = 1,
	u16 = 2,
	u32 = 4,
	f32 = 4,
	array = function(elementSize: number, count: number): number
		return elementSize * count
	end,
	tuple = function(...: number): number
		local total = 0
		for i = 1, select('#', ...) do
			total += select(i, ...)
		end
		return total
	end,
	struct = function(fields: {[string]: number}): number
		local total = 0
		for key, size in fields do
			total += size
		end
		return total
	end
})