--!strict
--!native
--!optimize 2
const Types = require('./Types')
const Common = require('./Common')
const WALKABLE_AREA, NULL_AREA =
	Common.WALKABLE_AREA, Common.NULL_AREA

const MeshInput = {}

const function calcTriNormal(v0: vector, v1: vector, v2: vector): vector
	return vector.normalize(vector.cross(v1 - v0, v2 - v0))
end

function MeshInput.calculateMeshBounds(
	vertices: {vector}
): (vector, vector)
	if #vertices == 0 then
		return vector.zero, vector.zero
	end
	local min = vector.create(math.huge, math.huge, math.huge)
	local max = -min
	for _, vertex in vertices do
		min = vector.min(min, vertex)
		max = vector.max(max, vertex)
	end
	return min, max
end

function MeshInput.markWalkableTriangles(
	context: Types.BuildContext,
	vertices: {vector},
	tris: {number},
	triAreaIds: {number},
	walkableSlopeAngle: number
)
	context.startTimer('markWalkableTriangles')
	const numTris = #tris // 3
	assert(numTris == #triAreaIds)
	const walkableThreshold = math.cos((walkableSlopeAngle / 180) * math.pi)

	for index = 1, numTris do
		const triBase = (index - 1) * 3
		const normal = calcTriNormal(
			vertices[tris[triBase+1]],
			vertices[tris[triBase+2]],
			vertices[tris[triBase+3]]
		)
		if normal.y > walkableThreshold then
			triAreaIds[index] = WALKABLE_AREA
		end
	end
	context.stopTimer('markWalkableTriangles')
end

function MeshInput.clearUnwalkableTriangles(
	context: Types.BuildContext,
	vertices: {vector},
	tris: {number},
	triAreaIds: {number},
	walkableSlopeAngle: number
)
	context.startTimer('clearUnwalkableTriangles')
	const numTris = #tris // 3
	assert(numTris == #triAreaIds)
	const walkableThreshold = math.cos((walkableSlopeAngle / 180) * math.pi)

	for index = 1, numTris do
		const triBase = (index - 1) * 3
		const normal = calcTriNormal(
			vertices[tris[triBase+1]],
			vertices[tris[triBase+2]],
			vertices[tris[triBase+3]]
		)
		if normal.y <= walkableThreshold then
			triAreaIds[index] = NULL_AREA
		end
	end
	context.stopTimer('clearUnwalkableTriangles')
end

return table.freeze(MeshInput)