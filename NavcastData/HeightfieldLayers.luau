--!strict
const Navcast = require('../Navcast')
const Types = require('./Types')
const Size = require('./Size')

const HeightfieldLayers = {}

const HEADER_SIZE = Size.tuple(
	Size.u16, -- width
	Size.u16, -- height
	Size.f32, -- cellSize
	Size.f32, -- cellHeight
	Size.f32 * 6, -- bounds
	Size.u16 * 3, -- min
	Size.u16 * 3 -- max
)
const CELL_STRIDE = Size.u8

function HeightfieldLayers.exportHeightfieldLayer(heightfieldLayer: Navcast.HeightfieldLayer): buffer
	const width = heightfieldLayer.width
	const height = heightfieldLayer.height
	const gridSize = width * height
	const heights = heightfieldLayer.heights
	const areas = heightfieldLayer.areas
	const connections = heightfieldLayer.connections

	const buf = buffer.create(HEADER_SIZE + Size.array(CELL_STRIDE, gridSize) * 3)

	buffer.writeu16(buf, 0, width)
	buffer.writeu16(buf, 2, height)
	buffer.writef32(buf, 4, heightfieldLayer.cellSize)
	buffer.writef32(buf, 8, heightfieldLayer.cellHeight)

	const boundsMin = heightfieldLayer.boundsMin
	buffer.writef32(buf, 12, boundsMin.x)
	buffer.writef32(buf, 16, boundsMin.y)
	buffer.writef32(buf, 20, boundsMin.z)

	const boundsMax = heightfieldLayer.boundsMax
	buffer.writef32(buf, 24, boundsMax.x)
	buffer.writef32(buf, 28, boundsMax.y)
	buffer.writef32(buf, 32, boundsMax.z)

	const min = heightfieldLayer.min
	buffer.writeu16(buf, 36, min.x)
	buffer.writeu16(buf, 38, min.y)
	buffer.writeu16(buf, 40, min.z)

	const max = heightfieldLayer.max
	buffer.writeu16(buf, 42, max.x)
	buffer.writeu16(buf, 44, max.y)
	buffer.writeu16(buf, 46, max.z)

	local offset = HEADER_SIZE

	for index = 1, gridSize do
		buffer.writeu8(buf, offset, heights[index])
		offset += CELL_STRIDE
	end

	for index = 1, gridSize do
		buffer.writeu8(buf, offset, areas[index])
		offset += CELL_STRIDE
	end

	for index = 1, gridSize do
		buffer.writeu8(buf, offset, connections[index])
		offset += CELL_STRIDE
	end

	return buf
end

function HeightfieldLayers.importHeightfieldLayer(buf: buffer, offset: number?): Types.HeightfieldLayerStruct
	const base = if offset == nil then 0 else offset
	const width = buffer.readu16(buf, base)
	const height = buffer.readu16(buf, base + 2)
	const cellSize = buffer.readf32(buf, base + 4)
	const cellHeight = buffer.readf32(buf, base + 8)
	const boundsMin = vector.create(
		buffer.readf32(buf, base + 12),
		buffer.readf32(buf, base + 16),
		buffer.readf32(buf, base + 20)
	)
	const boundsMax = vector.create(
		buffer.readf32(buf, base + 24),
		buffer.readf32(buf, base + 28),
		buffer.readf32(buf, base + 32)
	)
	const min = vector.create(
		buffer.readu16(buf, base + 36),
		buffer.readu16(buf, base + 38),
		buffer.readu16(buf, base + 40)
	)
	const max = vector.create(
		buffer.readu16(buf, base + 42),
		buffer.readu16(buf, base + 44),
		buffer.readu16(buf, base + 46)
	)
	const gridSize = width * height
	const heights: Types.BufferArray = {
		data = buf,
		offset = base + HEADER_SIZE,
		count = gridSize,
		stride = CELL_STRIDE,
	}
	const areas: Types.BufferArray = {
		data = buf,
		offset = heights.offset + heights.count * heights.stride,
		count = gridSize,
		stride = CELL_STRIDE,
	}
	const connections: Types.BufferArray = {
		data = buf,
		offset = areas.offset + areas.count * areas.stride,
		count = gridSize,
		stride = CELL_STRIDE,
	}

	return table.freeze({
		data = buf,
		offset = base,
		cellSize = cellSize,
		cellHeight = cellHeight,
		width = width,
		height = height,
		boundsMin = boundsMin,
		boundsMax = boundsMax,
		min = min,
		max = max,
		heights = heights,
		areas = areas,
		connections = connections,
	})
end

function HeightfieldLayers.readHeight(heights: Types.BufferArray, index: number): number
	return buffer.readu8(heights.data, heights.offset + heights.stride * index)
end

function HeightfieldLayers.readArea(areas: Types.BufferArray, index: number): number
	return buffer.readu8(areas.data, areas.offset + areas.stride * index)
end

function HeightfieldLayers.readConnection(connections: Types.BufferArray, index: number): number
	return buffer.readu8(connections.data, connections.offset + connections.stride * index)
end

function HeightfieldLayers.getConnection(connection: number, direction: number): number
	return bit32.extract(connection, direction, 1)
end

function HeightfieldLayers.getPortal(connection: number, direction: number): number
	return bit32.extract(connection, direction + 4, 1)
end

return table.freeze(HeightfieldLayers)