--!strict
const Navcast = require('../Navcast')
const Types = require('./Types')
const Size = require('./Size')

const DetailMesh = {}

const HEADER_SIZE = Size.tuple(
	Size.u16, -- numMeshes
	Size.u16, -- numVertices
	Size.u16 -- numTriangles
)
const MESH_STRIDE = Size.tuple(Size.u16, Size.u16, Size.u16, Size.u16)
const VERTEX_STRIDE = Size.array(Size.f32, 3)
const TRIANGLE_STRIDE = Size.array(Size.u8, 4)

function DetailMesh.exportPolyMeshDetail(polyMeshDetail: Navcast.PolyMeshDetail): buffer
	const numMeshes = polyMeshDetail.numMeshes
	const numVertices = polyMeshDetail.numVertices
	const numTriangles = polyMeshDetail.numTriangles
	const meshes = polyMeshDetail.meshes
	const vertices = polyMeshDetail.vertices
	const triangles = polyMeshDetail.triangles

	const buf = buffer.create(
		HEADER_SIZE
			+ Size.array(MESH_STRIDE, numMeshes)
			+ Size.array(VERTEX_STRIDE, numVertices)
			+ Size.array(TRIANGLE_STRIDE, numTriangles)
	)

	buffer.writeu16(buf, 0, numMeshes)
	buffer.writeu16(buf, 2, numVertices)
	buffer.writeu16(buf, 4, numTriangles)

	local offset = HEADER_SIZE

	for meshIndex = 0, numMeshes - 1 do
		const base = meshIndex * 4
		buffer.writeu16(buf, offset, meshes[base + 1] - 1)
		buffer.writeu16(buf, offset + 4, meshes[base + 2])
		buffer.writeu16(buf, offset + 6, meshes[base + 3] - 1)
		buffer.writeu16(buf, offset + 10, meshes[base + 4])
		offset += MESH_STRIDE
	end

	for index = 1, numVertices do
		const vertex = vertices[index]
		buffer.writef32(buf, offset, vertex.x)
		buffer.writef32(buf, offset + 4, vertex.y)
		buffer.writef32(buf, offset + 8, vertex.z)
		offset += VERTEX_STRIDE
	end

	for triangleIndex = 0, numTriangles - 1 do
		const base = triangleIndex * 4
		buffer.writeu8(buf, offset, triangles[base + 1])
		buffer.writeu8(buf, offset + 1, triangles[base + 2])
		buffer.writeu8(buf, offset + 2, triangles[base + 3])
		buffer.writeu8(buf, offset + 3, triangles[base + 4])
		offset += TRIANGLE_STRIDE
	end

	return buf
end

function DetailMesh.importPolyMeshDetail(buf: buffer, offset: number?): Types.PolyMeshDetailStruct
	const base = if offset == nil then 0 else offset
	const numMeshes = buffer.readu16(buf, base)
	const numVertices = buffer.readu16(buf, base + 2)
	const numTriangles = buffer.readu16(buf, base + 4)
	const meshes: Types.BufferArray = {
		data = buf,
		offset = base + HEADER_SIZE,
		count = numMeshes,
		stride = MESH_STRIDE,
	}
	const vertices: Types.BufferArray = {
		data = buf,
		offset = meshes.offset + meshes.count * meshes.stride,
		count = numVertices,
		stride = VERTEX_STRIDE,
	}
	const triangles: Types.BufferArray = {
		data = buf,
		offset = vertices.offset + vertices.count * vertices.stride,
		count = numTriangles,
		stride = TRIANGLE_STRIDE,
	}

	return table.freeze({
		data = buf,
		offset = base,
		meshes = meshes,
		vertices = vertices,
		triangles = triangles,
	})
end

-- Returns: (baseVertex, vertexCount, baseTriangle, triangleCount)
function DetailMesh.readMesh(meshes: Types.BufferArray, index: number): (number, number, number, number)
	const data = meshes.data
	const offset = meshes.offset + meshes.stride * index
	return
		buffer.readu16(data, offset),
		buffer.readu16(data, offset + 2),
		buffer.readu16(data, offset + 4),
		buffer.readu16(data, offset + 6)
end

function DetailMesh.readVertex(vertices: Types.BufferArray, index: number): vector
	const data = vertices.data
	const offset = vertices.offset + vertices.stride * index
	return vector.create(
		buffer.readf32(data, offset),
		buffer.readf32(data, offset + 4),
		buffer.readf32(data, offset + 8)
	)
end

-- Returns: (v0, v1, v2, flags)
function DetailMesh.readTriangle(triangles: Types.BufferArray, index: number): (number, number, number, number)
	const data = triangles.data
	const offset = triangles.offset + triangles.stride * index
	return
		buffer.readu8(data, offset),
		buffer.readu8(data, offset + 1),
		buffer.readu8(data, offset + 2),
		buffer.readu8(data, offset + 3)
end

return table.freeze(DetailMesh)