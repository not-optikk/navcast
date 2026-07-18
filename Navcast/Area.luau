--!strict
--!native
--!optimize 2
const Types = require('./Types')
const Common = require('./Common')
const NULL_AREA, NOT_CONNECTED =
	Common.NULL_AREA, Common.NOT_CONNECTED
const getConnection, getDirOffsetX, getDirOffsetY =
	Common.getConnection, Common.getDirOffsetX, Common.getDirOffsetY

const Area = {}

const function pointInPoly(verts: {vector}, point: vector): boolean
	local inPoly = false
	for i = 1, #verts do
		const vi = verts[i]
		const vj = verts[i % #verts + 1]
		if (vi.z > point.z) == (vj.z > point.z) then
			continue
		end
		if point.x >= (vj.x - vi.x) * (point.z - vi.z) / (vj.z - vi.z) + vi.x then
			continue
		end
		inPoly = not inPoly
	end
	return inPoly
end

function Area.erodeWalkableArea(
	context: Types.BuildContext,
	heightfield: Types.CompactHeightfield,
	erosionRadius: number
)
	context.startTimer('erodeWalkableArea')
	const xSize = heightfield.width
	const zSize = heightfield.height
	const zStride = xSize
	const cells = heightfield.cells
	const areas = heightfield.areas
	const spans = heightfield.spans

	local distanceToBoundary = {}
	for index = 1, heightfield.spanCount do
		distanceToBoundary[index] = 0xff
	end

	for z = 1, zSize do
		for x = 1, xSize do
			local cell = cells[x + (z - 1) * zStride]
			if not cell then
				continue
			end

			for spanIndex = cell.index, cell.index + cell.count - 1 do
				if areas[spanIndex] == NULL_AREA then
					distanceToBoundary[spanIndex] = 0
					continue
				end

				local span = spans[spanIndex]
				local neighborCount = 0
				for direction = 0, 3 do
					local neighborConnection = getConnection(span, direction)
					if neighborConnection == NOT_CONNECTED then
						break
					end

					local neighborX = x + getDirOffsetX(direction)
					local neighborZ = z + getDirOffsetY(direction)
					local neighborCell = cells[neighborX + (neighborZ - 1) * zStride]
					if not neighborCell then
						break
					end

					local neighborSpanIndex = neighborCell.index + neighborConnection
					if areas[neighborSpanIndex] == NULL_AREA then
						break
					end

					neighborCount += 1
				end

				if neighborCount ~= 4 then
					distanceToBoundary[spanIndex] = 0
				end
			end
		end
	end

	for z = 1, zSize do
		for x = 1, xSize do
			local cell = cells[x + (z - 1) * zStride]
			if not cell then
				continue
			end

			for spanIndex = cell.index, cell.index + cell.count - 1 do
				local span = spans[spanIndex]
				if getConnection(span, 0) ~= NOT_CONNECTED then
					local aX = x + getDirOffsetX(0)
					local aY = z + getDirOffsetY(0)
					local aCell = cells[aX + (aY - 1) * zStride]
					if aCell then
						local aIndex = aCell.index + getConnection(span, 0)
						local aSpan = spans[aIndex]
						local newDistance = math.min(distanceToBoundary[aIndex] + 2, 255)
						if newDistance < distanceToBoundary[spanIndex] then
							distanceToBoundary[spanIndex] = newDistance
						end

						if getConnection(aSpan, 3) ~= NOT_CONNECTED then
							local bX = aX + getDirOffsetX(3)
							local bY = aY + getDirOffsetY(3)
							local bCell = cells[bX + (bY - 1) * zStride]
							if bCell then
								local bIndex = bCell.index + getConnection(aSpan, 3)
								newDistance = math.min(distanceToBoundary[bIndex] + 3, 255)
								if newDistance < distanceToBoundary[spanIndex] then
									distanceToBoundary[spanIndex] = newDistance
								end
							end
						end
					end
				end

				if getConnection(span, 3) ~= NOT_CONNECTED then
					local aX = x + getDirOffsetX(3)
					local aY = z + getDirOffsetY(3)
					local aCell = cells[aX + (aY - 1) * zStride]
					if aCell then
						local aIndex = aCell.index + getConnection(span, 3)
						local aSpan = spans[aIndex]
						local newDistance = math.min(distanceToBoundary[aIndex] + 2, 255)
						if newDistance < distanceToBoundary[spanIndex] then
							distanceToBoundary[spanIndex] = newDistance
						end

						if getConnection(aSpan, 2) ~= NOT_CONNECTED then
							local bX = aX + getDirOffsetX(2)
							local bY = aY + getDirOffsetY(2)
							local bCell = cells[bX + (bY - 1) * zStride]
							if bCell then
								local bIndex = bCell.index + getConnection(aSpan, 2)
								newDistance = math.min(distanceToBoundary[bIndex] + 3, 255)
								if newDistance < distanceToBoundary[spanIndex] then
									distanceToBoundary[spanIndex] = newDistance
								end
							end
						end
					end
				end
			end
		end
	end

	for z = zSize, 1, -1 do
		for x = xSize, 1, -1 do
			local cell = cells[x + (z - 1) * zStride]
			if not cell then
				continue
			end

			for spanIndex = cell.index, cell.index + cell.count - 1 do
				local span = spans[spanIndex]
				if getConnection(span, 2) ~= NOT_CONNECTED then
					local aX = x + getDirOffsetX(2)
					local aY = z + getDirOffsetY(2)
					local aCell = cells[aX + (aY - 1) * zStride]
					if aCell then
						local aIndex = aCell.index + getConnection(span, 2)
						local aSpan = spans[aIndex]
						local newDistance = math.min(distanceToBoundary[aIndex] + 2, 255)
						if newDistance < distanceToBoundary[spanIndex] then
							distanceToBoundary[spanIndex] = newDistance
						end

						if getConnection(aSpan, 1) ~= NOT_CONNECTED then
							local bX = aX + getDirOffsetX(1)
							local bY = aY + getDirOffsetY(1)
							local bCell = cells[bX + (bY - 1) * zStride]
							if bCell then
								local bIndex = bCell.index + getConnection(aSpan, 1)
								newDistance = math.min(distanceToBoundary[bIndex] + 3, 255)
								if newDistance < distanceToBoundary[spanIndex] then
									distanceToBoundary[spanIndex] = newDistance
								end
							end
						end
					end
				end

				if getConnection(span, 1) ~= NOT_CONNECTED then
					local aX = x + getDirOffsetX(1)
					local aY = z + getDirOffsetY(1)
					local aCell = cells[aX + (aY - 1) * zStride]
					if aCell then
						local aIndex = aCell.index + getConnection(span, 1)
						local aSpan = spans[aIndex]
						local newDistance = math.min(distanceToBoundary[aIndex] + 2, 255)
						if newDistance < distanceToBoundary[spanIndex] then
							distanceToBoundary[spanIndex] = newDistance
						end

						if getConnection(aSpan, 0) ~= NOT_CONNECTED then
							local bX = aX + getDirOffsetX(0)
							local bY = aY + getDirOffsetY(0)
							local bCell = cells[bX + (bY - 1) * zStride]
							if bCell then
								local bIndex = bCell.index + getConnection(aSpan, 0)
								newDistance = math.min(distanceToBoundary[bIndex] + 3, 255)
								if newDistance < distanceToBoundary[spanIndex] then
									distanceToBoundary[spanIndex] = newDistance
								end
							end
						end
					end
				end
			end
		end
	end

	local minBoundaryDistance = erosionRadius * 2
	for spanIndex = 1, heightfield.spanCount do
		if distanceToBoundary[spanIndex] < minBoundaryDistance then
			areas[spanIndex] = NULL_AREA
		end
	end

	context.stopTimer('erodeWalkableArea')
end

function Area.medianFilterWalkableArea(
	context: Types.BuildContext,
	compactHeightfield: Types.CompactHeightfield
)
	-- TODO
	error('not implemented')
end

function Area.markBoxArea(
	context: Types.BuildContext,
	compactHeightfield: Types.CompactHeightfield,
	boxBoundsMin: vector,
	boxBoundsMax: vector,
	areaId: number
)
	context.startTimer('markBoxArea')
	const areas = compactHeightfield.areas
	const spans = compactHeightfield.spans
	const cells = compactHeightfield.cells
	const xSize = compactHeightfield.width
	const zSize = compactHeightfield.height
	const zStride = xSize

	const cellVoxel = vector.create(
		compactHeightfield.cellSize,
		compactHeightfield.cellHeight,
		compactHeightfield.cellSize
	)

	local min = (boxBoundsMin - compactHeightfield.boundsMin) // cellVoxel
	local max = (boxBoundsMax - compactHeightfield.boundsMin) // cellVoxel

	if max.x < 0 or min.x >= xSize then
		context.stopTimer('markBoxArea')
		return
	end
	if max.z < 0 or min.z >= zSize then
		context.stopTimer('markBoxArea')
		return
	end

	min = vector.max(min, vector.create(0, min.y, 0))
	max = vector.min(max, vector.create(xSize - 1, max.y, zSize - 1))

	for z = min.z, max.z do
		for x = min.x, max.x do
			const cell = cells[x + z * zStride + 1]
			for index = cell.index, cell.index + cell.count - 1 do
				const span = spans[index]
				if areas[index] == NULL_AREA then
					continue
				end
				if span.y < min.y or span.y > max.y then
					continue
				end
				areas[index] = areaId
			end
		end
	end
	context.stopTimer('markBoxArea')
end

function Area.markConvexPolyArea(
	context: Types.BuildContext,
	compactHeightfield: Types.CompactHeightfield,
	verts: {vector},
	minY: number,
	maxY: number,
	areaId: number
)
	context.startTimer('markConvexPolyArea')
	if #verts == 0 then
		context.stopTimer('markConvexPolyArea')
		return
	end
	local boundsMin = vector.create(math.huge, math.huge, math.huge)
	local boundsMax = vector.create(-math.huge, -math.huge, -math.huge)
	for _, vert in verts do
		boundsMin = vector.min(boundsMin, vert)
		boundsMax = vector.max(boundsMax, vert)
	end

	boundsMin = vector.create(boundsMin.x, minY, boundsMin.z)
	boundsMax = vector.create(boundsMax.x, maxY, boundsMax.z)
	
	const areas = compactHeightfield.areas
	const spans = compactHeightfield.spans
	const cells = compactHeightfield.cells
	const xSize = compactHeightfield.width
	const zSize = compactHeightfield.height
	const cellSize = compactHeightfield.cellSize
	const origin = compactHeightfield.boundsMin
	const zStride = xSize

	const cellVoxel = vector.create(
		cellSize,
		compactHeightfield.cellHeight,
		cellSize
	)

	local min = (boundsMin - origin) // cellVoxel
	local max = (boundsMax - origin) // cellVoxel

	if max.x < 0 or min.x >= xSize then
		context.stopTimer('markConvexPolyArea')
		return
	end
	if max.z < 0 or min.z >= zSize then
		context.stopTimer('markConvexPolyArea')
		return
	end

	min = vector.max(min, vector.create(0, min.y, 0))
	max = vector.min(max, vector.create(xSize - 1, max.y, zSize - 1))

	for z = min.z, max.z do
		for x = min.x, max.x do
			const cell = cells[x + z * zStride + 1]
			for index = cell.index, cell.index + cell.count - 1 do
				const span = spans[index]
				if areas[index] == NULL_AREA then
					continue
				end
				if span.y < min.y or span.y > max.y then
					continue
				end
				const point = vector.create(origin.x + (x + 0.5) * cellSize, 0, origin.z + (z + 0.5) * cellSize)
				if pointInPoly(verts, point) then
					areas[index] = areaId
				end
			end
		end
	end
	context.stopTimer('markConvexPolyArea')
end

function Area.markCylinderArea(
	context: Types.BuildContext,
	compactHeightfield: Types.CompactHeightfield,
	position: vector,
	radius: number,
	height: number,
	areaId: number
)
	context.startTimer('markCylinderArea')
	const boundsMin = vector.create(
		position.x - radius,
		position.y,
		position.z - radius
	)
	const boundsMax = vector.create(
		position.x + radius,
		position.y + height,
		position.z + radius
	)
	
	const areas = compactHeightfield.areas
	const spans = compactHeightfield.spans
	const cells = compactHeightfield.cells
	const xSize = compactHeightfield.width
	const zSize = compactHeightfield.height
	const cellSize = compactHeightfield.cellSize
	const origin = compactHeightfield.boundsMin
	const zStride = xSize

	const cellVoxel = vector.create(
		cellSize,
		compactHeightfield.cellHeight,
		cellSize
	)

	local min = (boundsMin - origin) // cellVoxel
	local max = (boundsMax - origin) // cellVoxel

	if max.x < 0 or min.x >= xSize then
		context.stopTimer('markCylinderArea')
		return
	end
	if max.z < 0 or min.z >= zSize then
		context.stopTimer('markCylinderArea')
		return
	end

	min = vector.max(min, vector.create(0, min.y, 0))
	max = vector.min(max, vector.create(xSize - 1, max.y, zSize - 1))

	const radiusSq = radius^2

	for z = min.z, max.z do
		for x = min.x, max.x do
			const deltaX = (origin.x + (x + 0.5) * cellSize) - position.x
			const deltaZ = (origin.z + (z + 0.5) * cellSize) - position.z
			if (deltaX^2) + (deltaZ^2) >= radiusSq then
				continue
			end
			const cell = cells[x + z * zStride + 1]
			for index = cell.index, cell.index + cell.count - 1 do
				const span = spans[index]
				if areas[index] == NULL_AREA then
					continue
				end
				if span.y < min.y or span.y > max.y then
					continue
				end
				areas[index] = areaId
			end
		end
	end
	context.stopTimer('markCylinderArea')
end

return table.freeze(Area)