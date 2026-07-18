--!strict
--!native
--!optimize 2
const Types = require('./Types')
const Common = require('./Common')
const NULL_AREA, SPANS_PER_POOL = Common.NULL_AREA, Common.SPANS_PER_POOL

const Heightfield = {}

function Heightfield.createHeightfield(
	context: Types.BuildContext, width: number, height: number,
	boundsMin: vector, boundsMax: vector,
	cellSize: number, cellHeight: number
): Types.Heightfield
	const heightfield: Types.Heightfield = {
		width = width,
		height = height,
		boundsMin = boundsMin,
		boundsMax = boundsMax,
		spans = table.create(width * height) :: any,
		spanPool = table.create(SPANS_PER_POOL) :: any,
		cellSize = cellSize,
		cellHeight = cellHeight,
	}

	return heightfield
end

function Heightfield.calculateGridSize(boundsMin: vector, boundsMax: vector, cellSize: number): (number, number)
	return math.round((boundsMax.x - boundsMin.x) / cellSize), math.round((boundsMax.z - boundsMin.z) / cellSize)
end

function Heightfield.getHeightfieldSpanCount(heightfield: Types.Heightfield)
	local count = 0
	const numColumns = heightfield.width * heightfield.height
	const spans = heightfield.spans
	for index = 1, numColumns do
		local span = spans[index]
		if span then
			while span do
				if span.area ~= NULL_AREA then
					count += 1
				end
				span = span.next
			end
		end
	end
	return count
end

return table.freeze(Heightfield)