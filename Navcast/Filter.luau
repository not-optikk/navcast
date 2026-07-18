--!strict
--!native
--!optimize 2
const Types = require('./Types')
const Common = require('./Common')
const MAX_HEIGHTFIELD_HEIGHT, NULL_AREA =
	Common.MAX_HEIGHTFIELD_HEIGHT, Common.NULL_AREA
const getDirOffsetX, getDirOffsetY =
	Common.getDirOffsetX, Common.getDirOffsetY

const Filter = {}

function Filter.filterLowHangingWalkableObstacles(context: Types.BuildContext, heightfield: Types.Heightfield, walkableClimb: number)
	context.startTimer('filterLowHangingWalkableObstacles')
	const width = heightfield.width
	const height = heightfield.height
	const spans = heightfield.spans
	
	for z = 1, height do
		for x = 1, width do
			local previousSpan: Types.Span?
			local previousWasWalkable = false
			local previousAreaId = NULL_AREA
			local span: Types.Span? = spans[x + (z - 1) * width]
			
			while span do
				local walkable = span.area ~= NULL_AREA
				if not walkable and previousWasWalkable and previousSpan and math.abs(span.max - previousSpan.max) <= walkableClimb then
					span.area = previousAreaId
				end
				previousWasWalkable = walkable
				previousAreaId = span.area
				previousSpan = span
				span = span.next
			end
		end
	end
	context.stopTimer('filterLowHangingWalkableObstacles')
end

function Filter.filterLedgeSpans(context: Types.BuildContext, heightfield: Types.Heightfield, walkableHeight: number, walkableClimb: number)
	context.startTimer('filterLedgeSpans')
	const width = heightfield.width
	const height = heightfield.height
	const spans = heightfield.spans
	
	for z = 1, height do
		for x = 1, width do
			local span = spans[x + (z - 1) * width]
			while span do
				if span.area == NULL_AREA then
					span = span.next
					continue
				end
				local floor = span.max
				local ceiling = if span.next then span.next.min else MAX_HEIGHTFIELD_HEIGHT
				
				local lowestNeighborFloorDifference = MAX_HEIGHTFIELD_HEIGHT
				
				local lowestTraversableNeighborFloor = span.max
				local highestTraversableNeighborFloor = span.max
				
				for direction = 0, 3 do
					local neighborX = x + getDirOffsetX(direction)
					local neighborZ = z + getDirOffsetY(direction)
					if neighborX < 1 or neighborZ < 1 or neighborX > width or neighborZ > height then
						lowestNeighborFloorDifference = -walkableClimb - 1
						break
					end
					
					local neighborSpan = spans[neighborX + (neighborZ - 1) * width]
					local neighborCeiling = if neighborSpan then neighborSpan.min else MAX_HEIGHTFIELD_HEIGHT
					
					if math.min(ceiling, neighborCeiling) - floor >= walkableHeight then
						lowestNeighborFloorDifference = -walkableClimb - 1
						break
					end
					
					while neighborSpan do
						local neighborFloor = neighborSpan.max
						neighborCeiling = if neighborSpan.next then neighborSpan.next.min else MAX_HEIGHTFIELD_HEIGHT
						
						if math.min(ceiling, neighborCeiling) - math.max(floor, neighborFloor) < walkableHeight then
							neighborSpan = neighborSpan.next
							continue
						end
						
						local neighborFloorDifference = neighborFloor - floor
						lowestNeighborFloorDifference = math.min(lowestNeighborFloorDifference, neighborFloorDifference)
						
						if math.abs(neighborFloorDifference) <= walkableClimb then
							lowestTraversableNeighborFloor = math.min(lowestTraversableNeighborFloor, neighborFloor)
							highestTraversableNeighborFloor = math.max(highestTraversableNeighborFloor, neighborFloor)
						elseif neighborFloorDifference < -walkableClimb then
							break
						end
						neighborSpan = neighborSpan.next
					end
				end
				
				if lowestNeighborFloorDifference < -walkableClimb then
					span.area = NULL_AREA
				elseif highestTraversableNeighborFloor - lowestTraversableNeighborFloor > walkableClimb then
					span.area = NULL_AREA
				end
				span = span.next
			end
		end
	end
	context.stopTimer('filterLedgeSpans')
end

function Filter.filterWalkableLowHeightSpans(context: Types.BuildContext, heightfield: Types.Heightfield, walkableHeight: number)
	context.startTimer('filterWalkableLowHeightSpans')
	local width = heightfield.width
	local height = heightfield.height
	const spans = heightfield.spans

	for z = 1, height do
		for x = 1, width do
			local span = spans[x + (z - 1) * width]
			while span do
				local floor = span.max
				local ceiling = if span.next then span.next.min else MAX_HEIGHTFIELD_HEIGHT
				if ceiling - floor < walkableHeight then
					span.area = NULL_AREA
				end
				span = span.next
			end
		end
	end
	context.stopTimer('filterWalkableLowHeightSpans')
end

return table.freeze(Filter)