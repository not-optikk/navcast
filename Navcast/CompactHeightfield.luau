--!strict
--!native
--!optimize 2
const Types = require('./Types')
const Heightfield = require('./Heightfield')
const Common = require('./Common')
const NULL_AREA, NOT_CONNECTED, MAX_HEIGHTFIELD_HEIGHT =
	Common.NULL_AREA, Common.NOT_CONNECTED, Common.MAX_HEIGHTFIELD_HEIGHT
const getDirOffsetX, getDirOffsetY, setConnection =
	Common.getDirOffsetX, Common.getDirOffsetY, Common.setConnection
const getHeightfieldSpanCount = Heightfield.getHeightfieldSpanCount
const MAX_LAYERS = NOT_CONNECTED-1

const CompactHeightfield = {}

function CompactHeightfield.buildCompactHeightfield(
	context: Types.BuildContext,
	heightfield: Types.Heightfield,
	walkableHeight: number,
	walkableClimb: number
): Types.CompactHeightfield
	context.startTimer('buildCompactHeightfield')
	local width, height = heightfield.width, heightfield.height
	local spanCount = getHeightfieldSpanCount(heightfield)

	local compactHeightfield: Types.CompactHeightfield = {
		width = width,
		height = height,
		spanCount = spanCount,
		walkableHeight = walkableHeight,
		walkableClimb = walkableClimb,
		borderSize = 0,
		maxDistance = 0,
		maxRegions = 0,
		boundsMin = heightfield.boundsMin,
		boundsMax = heightfield.boundsMax + vector.create(0, walkableHeight * heightfield.cellHeight, 0),
		cellSize = heightfield.cellSize,
		cellHeight = heightfield.cellHeight,
		cells = table.create(width * height) :: {Types.CompactCell},
		spans = table.create(spanCount) :: {Types.CompactSpan},
		distances = {},
		areas = table.create(spanCount, NULL_AREA),
	}

	for i = 1, width * height do
		compactHeightfield.cells[i] = {
			index = 0,
			count = 0
		}
	end

	local currentCellIndex = 1
	const numColumns = width * height
	const spans = heightfield.spans
	const compactCells = compactHeightfield.cells
	const compactSpans = compactHeightfield.spans
	const compactAreas = compactHeightfield.areas

	for columnIndex = 1, numColumns do
		local span = spans[columnIndex]
		if not span then
			continue
		end

		local cell = compactCells[columnIndex]
		cell.index = currentCellIndex

		while span do
			if span.area ~= NULL_AREA then
				local bottom = span.max
				local top = if span.next then span.next.min else MAX_HEIGHTFIELD_HEIGHT
				local compactSpan: Types.CompactSpan = {
					y = math.clamp(bottom, 0, 0xffff),
					height = math.clamp(top - bottom, 0, 0xff),
					region = 0,
					connections = 0,
				}
				compactSpans[currentCellIndex] = compactSpan
				compactAreas[currentCellIndex] = span.area
				currentCellIndex += 1
				cell.count += 1
			end
			span = span.next
		end
	end

	local maxLayerIndex = 0

	for z = 0, height-1 do
		for x = 0, width-1 do
			local cell = compactCells[x + z * width + 1]
			if not cell then
				continue
			end
			for i = cell.index, cell.index + cell.count - 1 do
				local span = compactSpans[i]
				for dir = 0, 3 do
					setConnection(span, dir, NOT_CONNECTED)
					local neighborX = x + getDirOffsetX(dir)
					local neighborZ = z + getDirOffsetY(dir)
					if neighborX < 0 or neighborX >= width or neighborZ < 0 or neighborZ >= height then
						continue
					end
					local neighborCell = compactCells[neighborX + neighborZ * width + 1]
					if not neighborCell then
						continue
					end
					for j = neighborCell.index, neighborCell.index + neighborCell.count - 1 do
						local neighborSpan = compactSpans[j]
						local bottom = math.max(span.y, neighborSpan.y)
						local top = math.min(span.y + span.height, neighborSpan.y + neighborSpan.height)

						if (top - bottom) >= walkableHeight and math.abs(neighborSpan.y - span.y) <= walkableClimb then
							local layerIndex = j - neighborCell.index
							if layerIndex < 0 or layerIndex > MAX_LAYERS then
								maxLayerIndex = math.max(maxLayerIndex, layerIndex)
								continue
							end
							setConnection(span, dir, layerIndex)
							break
						end
					end
				end
			end
		end
	end

	if maxLayerIndex > MAX_LAYERS then
		context.log('error', 'buildCompactHeightfield: Heightfield has too many layers %d (max %d)', maxLayerIndex, MAX_LAYERS)
	end

	context.stopTimer('buildCompactHeightfield')
	return compactHeightfield
end

return table.freeze(CompactHeightfield)