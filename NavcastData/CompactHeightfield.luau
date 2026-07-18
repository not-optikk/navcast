--!strict
const Navcast = require('../Navcast')
const Types = require('./Types')
const Size = require('./Size')

const CompactHeightfield = {}

const HEADER_SIZE = Size.tuple(
	Size.u16, -- width
	Size.u16, -- height
	Size.u16, -- walkableHeight
	Size.u16, -- walkableClimb
	Size.u16, -- borderSize
	Size.u16, -- maxDistance
	Size.u16, -- maxRegions
	Size.u32, -- spanCount
	Size.f32, -- cellSize
	Size.f32, -- cellHeight
	Size.f32 * 6, -- bounds
	Size.u16 -- [unused:15][hasDistances:1}
)

const CELL_STRIDE = Size.u32 -- [index:24][count:8]
const SPAN_STRIDE = Size.tuple(
	Size.u16,
	Size.u16,
	Size.u32 -- [connections:24][height:8]
)
const AREA_STRIDE = Size.u8
const DISTANCE_STRIDE = Size.u16

function CompactHeightfield.exportCompactHeightfield(compactHeightfield: Navcast.CompactHeightfield): buffer
	const width = compactHeightfield.width
	const height = compactHeightfield.height
	const spanCount = compactHeightfield.spanCount
	const cells = compactHeightfield.cells
	const spans = compactHeightfield.spans
	const areas = compactHeightfield.areas
	const distances = compactHeightfield.distances
	const hasDistances = #distances > 0
	const distanceCount = if hasDistances then spanCount else 0
	
	local cellCount = 0
	for y = 0, compactHeightfield.height - 1 do
		for x = 0, compactHeightfield.width - 1 do
			const cell = compactHeightfield.cells[x + y * compactHeightfield.width + 1]
			if cell.count > 0 then
				cellCount += 1
			end
		end
	end

	const buf = buffer.create(
		HEADER_SIZE
			+ Size.array(CELL_STRIDE, cellCount)
			+ Size.array(SPAN_STRIDE, spanCount)
			+ Size.array(AREA_STRIDE, spanCount)
			+ Size.array(DISTANCE_STRIDE, distanceCount)
	)

	buffer.writeu16(buf, 0, width)
	buffer.writeu16(buf, 2, height)
	buffer.writeu16(buf, 4, compactHeightfield.walkableHeight)
	buffer.writeu16(buf, 6, compactHeightfield.walkableClimb)
	buffer.writeu16(buf, 8, compactHeightfield.borderSize)
	buffer.writeu16(buf, 10, compactHeightfield.maxDistance)
	buffer.writeu16(buf, 12, compactHeightfield.maxRegions)
	buffer.writeu32(buf, 14, spanCount)
	buffer.writef32(buf, 18, compactHeightfield.cellSize)
	buffer.writef32(buf, 22, compactHeightfield.cellHeight)

	const boundsMin = compactHeightfield.boundsMin
	buffer.writef32(buf, 26, boundsMin.x)
	buffer.writef32(buf, 30, boundsMin.y)
	buffer.writef32(buf, 34, boundsMin.z)

	const boundsMax = compactHeightfield.boundsMax
	buffer.writef32(buf, 38, boundsMax.x)
	buffer.writef32(buf, 42, boundsMax.y)
	buffer.writef32(buf, 46, boundsMax.z)

	buffer.writeu16(buf, 50, if hasDistances then 1 else 0)

	local offset = HEADER_SIZE
	
	for y = 0, compactHeightfield.height - 1 do
		for x = 0, compactHeightfield.width - 1 do
			const cell = compactHeightfield.cells[x + y * compactHeightfield.width + 1]
			if cell.count > 0 then
				buffer.writeu32(buf, offset, bit32.bor(bit32.lshift(cell.index - 1, 8), bit32.band(cell.count, 0xff)))
				offset += CELL_STRIDE
			end
		end
	end

	for index = 1, spanCount do
		const span = spans[index]
		buffer.writeu16(buf, offset, span.y)
		buffer.writeu16(buf, offset + 2, span.region)
		buffer.writeu32(buf, offset + 4, bit32.bor(bit32.lshift(span.connections, 8), bit32.band(span.height, 0xff)))
		offset += SPAN_STRIDE
	end

	for index = 1, spanCount do
		buffer.writeu8(buf, offset, areas[index])
		offset += AREA_STRIDE
	end

	for index = 1, distanceCount do
		buffer.writeu16(buf, offset, distances[index])
		offset += DISTANCE_STRIDE
	end

	return buf
end

function CompactHeightfield.importCompactHeightfield(buf: buffer, offset: number?): Types.CompactHeightfieldStruct
	const base = if offset == nil then 0 else offset
	const width = buffer.readu16(buf, base)
	const height = buffer.readu16(buf, base + 2)
	const walkableHeight = buffer.readu16(buf, base + 4)
	const walkableClimb = buffer.readu16(buf, base + 6)
	const borderSize = buffer.readu16(buf, base + 8)
	const maxDistance = buffer.readu16(buf, base + 10)
	const maxRegions = buffer.readu16(buf, base + 12)
	const spanCount = buffer.readu32(buf, base + 14)
	const cellSize = buffer.readf32(buf, base + 18)
	const cellHeight = buffer.readf32(buf, base + 22)
	const boundsMin = vector.create(
		buffer.readf32(buf, base + 26),
		buffer.readf32(buf, base + 30),
		buffer.readf32(buf, base + 34)
	)
	const boundsMax = vector.create(
		buffer.readf32(buf, base + 38),
		buffer.readf32(buf, base + 42),
		buffer.readf32(buf, base + 46)
	)
	const hasDistances = buffer.readu16(buf, base + 50) == 1

	const cells: Types.BufferArray = {
		data = buf,
		offset = base + HEADER_SIZE,
		count = width * height,
		stride = CELL_STRIDE,
	}
	const spans: Types.BufferArray = {
		data = buf,
		offset = cells.offset + cells.count * cells.stride,
		count = spanCount,
		stride = SPAN_STRIDE,
	}
	const areas: Types.BufferArray = {
		data = buf,
		offset = spans.offset + spans.count * spans.stride,
		count = spanCount,
		stride = AREA_STRIDE,
	}
	const distances: Types.BufferArray = {
		data = buf,
		offset = areas.offset + areas.count * areas.stride,
		count = if hasDistances then spanCount else 0,
		stride = DISTANCE_STRIDE,
	}

	return table.freeze({
		data = buf,
		offset = base,
		width = width,
		height = height,
		walkableHeight = walkableHeight,
		walkableClimb = walkableClimb,
		borderSize = borderSize,
		maxDistance = maxDistance,
		maxRegions = maxRegions,
		boundsMin = boundsMin,
		boundsMax = boundsMax,
		cellSize = cellSize,
		cellHeight = cellHeight,
		cells = cells,
		spans = spans,
		areas = areas,
		distances = distances,
	})
end

-- Returns: (index, count)
function CompactHeightfield.readCell(cells: Types.BufferArray, index: number): (number, number)
	const cell = buffer.readu32(cells.data, cells.offset + cells.stride * index)
	return bit32.rshift(cell, 8), bit32.band(cell, 0xff)
end

-- Returns: (y, height, region, connections)
function CompactHeightfield.readSpan(spans: Types.BufferArray, index: number): (number, number, number, number)
	const data = spans.data
	const offset = spans.offset + spans.stride * index
	const connectionsAndHeight = buffer.readu32(data, offset + 4)
	return
		buffer.readu16(data, offset),
		bit32.band(connectionsAndHeight, 0xff),
		buffer.readu32(data, offset + 2),
		bit32.rshift(connectionsAndHeight, 8)
end

function CompactHeightfield.readArea(areas: Types.BufferArray, index: number): number
	return buffer.readu8(areas.data, areas.offset + areas.stride * index)
end

function CompactHeightfield.readDistance(distances: Types.BufferArray, index: number): number
	return buffer.readu16(distances.data, distances.offset + distances.stride * index)
end

function CompactHeightfield.getConnection(connections: number, direction: number): number
	return bit32.extract(connections, direction * 6, 6)
end

return table.freeze(CompactHeightfield)