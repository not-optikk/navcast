--!strict
const Navcast = require('../Navcast')
const Types = require('./Types')
const Size = require('./Size')

const Mesh = {}

const HEADER_SIZE = Size.tuple(
	Size.u16, -- numVertices
	Size.u16, -- numPolys
	Size.u16, -- maxVerticesPerPoly
	Size.u16, -- borderSize
	Size.f32, -- cellSize
	Size.f32, -- cellHeight
	Size.f32 * 6 -- bounds
)
const POLY_STRIDE = Size.u16
const NEIGHBOR_STRIDE = Size.u16
const REGION_STRIDE = Size.u16
const FLAGS_STRIDE = Size.u16
const AREA_STRIDE = Size.u8

function Mesh.exportPolyMesh(polyMesh: Navcast.PolyMesh): buffer
	const numVertices = polyMesh.numVertices
	const numPolys = polyMesh.numPolys
	const maxVerticesPerPoly = polyMesh.maxVerticesPerPoly
	const vertices = polyMesh.vertices
	const polys = polyMesh.polys
	const regions = polyMesh.regions
	const flags = polyMesh.flags
	const areas = polyMesh.areas

	const buf = buffer.create(
		HEADER_SIZE
			+ Size.array(Size.u16 * 3, numVertices)
			+ Size.array(POLY_STRIDE * maxVerticesPerPoly, numPolys)
			+ Size.array(NEIGHBOR_STRIDE * maxVerticesPerPoly, numPolys)
			+ Size.array(REGION_STRIDE, numPolys)
			+ Size.array(FLAGS_STRIDE, numPolys)
			+ Size.array(AREA_STRIDE, numPolys)
	)

	buffer.writeu16(buf, 0, numVertices)
	buffer.writeu16(buf, 2, numPolys)
	buffer.writeu16(buf, 4, maxVerticesPerPoly)

	buffer.writeu16(buf, 6, polyMesh.borderSize)

	buffer.writef32(buf, 8, polyMesh.cellSize)
	buffer.writef32(buf, 12, polyMesh.cellHeight)

	const boundsMin = polyMesh.boundsMin
	buffer.writef32(buf, 16, boundsMin.x)
	buffer.writef32(buf, 20, boundsMin.y)
	buffer.writef32(buf, 24, boundsMin.z)

	const boundsMax = polyMesh.boundsMax
	buffer.writef32(buf, 28, boundsMax.x)
	buffer.writef32(buf, 32, boundsMax.y)
	buffer.writef32(buf, 36, boundsMax.z)

	local offset = HEADER_SIZE

	for index = 1, numVertices do
		const vertex = vertices[index]
		buffer.writeu16(buf, offset, vertex.x)
		buffer.writeu16(buf, offset+2, vertex.y)
		buffer.writeu16(buf, offset+4, vertex.z)
		offset += 6
	end

	for polyIndex = 0, numPolys-1 do
		const polyStart = polyIndex * maxVerticesPerPoly * 2 + 1
		for polyOffset = 0, maxVerticesPerPoly-1 do
			const vertIndex = polys[polyStart + polyOffset]
			if vertIndex == Navcast.MESH_NULL_INDEX then
				buffer.writeu16(buf, offset, 0xffff)
			else
				buffer.writeu16(buf, offset, vertIndex - 1)
			end
			offset += 2
		end
	end

	for polyIndex = 0, numPolys-1 do
		const polyStart = polyIndex * maxVerticesPerPoly * 2 + 1
		for polyOffset = 0, maxVerticesPerPoly-1 do
			const neighbor = polys[polyStart + maxVerticesPerPoly + polyOffset]
			buffer.writeu16(buf, offset, neighbor)
			offset += 2
		end
	end

	for polyIndex = 1, numPolys do
		buffer.writeu16(buf, offset, regions[polyIndex])
		offset += 2
	end

	for polyIndex = 1, numPolys do
		buffer.writeu16(buf, offset, flags[polyIndex])
		offset += 2
	end

	for polyIndex = 1, numPolys do
		buffer.writeu8(buf, offset, areas[polyIndex])
		offset += 1
	end

	return buf
end

function Mesh.importPolyMesh(buf: buffer, offset: number?): Types.PolyMeshStruct
	const base = if offset == nil then 0 else offset
	const numVertices = buffer.readu16(buf, base)
	const numPolys = buffer.readu16(buf, base + 2)
	const maxVerticesPerPoly = buffer.readu8(buf, base + 4)
	const borderSize = buffer.readu16(buf, base + 6)
	const cellSize = buffer.readf32(buf, base + 8)
	const cellHeight = buffer.readf32(buf, base + 12)
	const boundsMin = vector.create(
		buffer.readf32(buf, base + 16),
		buffer.readf32(buf, base + 20),
		buffer.readf32(buf, base + 24)
	)
	const boundsMax = vector.create(
		buffer.readf32(buf, base + 28),
		buffer.readf32(buf, base + 32),
		buffer.readf32(buf, base + 36)
	)
	const vertices: Types.BufferArray = {
		data = buf,
		offset = base + HEADER_SIZE,
		count = numVertices,
		stride = 6
	}
	const polys: Types.BufferArray = {
		data = buf,
		offset = vertices.offset + vertices.count * vertices.stride,
		count = numPolys,
		stride = POLY_STRIDE * maxVerticesPerPoly,
	}
	const neighbors: Types.BufferArray = {
		data = buf,
		offset = polys.offset + polys.count * polys.stride,
		count = numPolys,
		stride = NEIGHBOR_STRIDE * maxVerticesPerPoly
	}
	const regions: Types.BufferArray = {
		data = buf,
		offset = neighbors.offset + neighbors.count * neighbors.stride,
		count = numPolys,
		stride = REGION_STRIDE
	}
	const flags: Types.BufferArray = {
		data = buf,
		offset = regions.offset + regions.count * regions.stride,
		count = numPolys,
		stride = FLAGS_STRIDE
	}
	const areas: Types.BufferArray = {
		data = buf,
		offset = flags.offset + flags.count * flags.stride,
		count = numPolys,
		stride = AREA_STRIDE
	}
	
	return table.freeze({
		data = buf,
		offset = base,
		maxVerticesPerPoly = maxVerticesPerPoly,
		borderSize = borderSize,
		cellSize = cellSize,
		cellHeight = cellHeight,
		boundsMin = boundsMin,
		boundsMax = boundsMax,
		vertices = vertices,
		polys = polys,
		neighbors = neighbors,
		regions = regions,
		flags = flags,
		areas = areas
	})
end

function Mesh.readVertex(vertices: Types.BufferArray, index: number): vector
	const data = vertices.data
	const stride = vertices.stride
	const offset = vertices.offset + stride * index
	return vector.create(
		buffer.readu16(data, offset),
		buffer.readu16(data, offset+2),
		buffer.readu16(data, offset+4)
	)
end

function Mesh.readPoly(polys: Types.BufferArray, poly: number, index: number)
	return buffer.readu16(
		polys.data,
		polys.offset + polys.stride * poly + index * 2
	)
end

function Mesh.readPolyNeighbor(neighbors: Types.BufferArray, poly: number, index: number)
	return buffer.readu16(
		neighbors.data,
		neighbors.offset + neighbors.stride * poly + index * 2
	)
end

function Mesh.readPolyRegion(regions: Types.BufferArray, poly: number)
	return buffer.readu16(regions.data, regions.offset + regions.stride * poly)
end

function Mesh.readPolyFlags(flags: Types.BufferArray, poly: number)
	return buffer.readu16(flags.data, flags.offset + flags.stride * poly)
end

function Mesh.readPolyArea(areas: Types.BufferArray, poly: number)
	return buffer.readu8(areas.data, areas.offset + areas.stride * poly)
end

return table.freeze(Mesh)