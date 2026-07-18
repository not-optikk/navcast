--!strict
--!native
--!optimize 2
const Types = require('./Types')
const Common = require('./Common')
const MESH_NULL_INDEX, MULTIPLE_REGIONS, BORDER_VERTEX, EXTERNAL_LINK_FLAG
	= Common.MESH_NULL_INDEX, Common.MULTIPLE_REGIONS, Common.BORDER_VERTEX, Common.EXTERNAL_LINK_FLAG

const Mesh = {}

const VERTEX_Y_TOLERANCE = 2

const function addVertex(mesh: Types.PolyMesh, vertex: vector, vflags: {number}, vertexMap: {[vector]: {number}}): number
	const key = vector.create(vertex.x, 0, vertex.z)
	local bucket = vertexMap[key]
	
	if bucket then
		for _, index in bucket do
			const other = mesh.vertices[index]
			if math.abs(other.y - vertex.y) <= VERTEX_Y_TOLERANCE then
				return index
			end
		end
	else
		bucket = {}
		vertexMap[key] = bucket
	end

	const index = mesh.numVertices + 1
	mesh.vertices[index] = vertex
	mesh.numVertices = index
	table.insert(bucket, index)
	table.insert(vflags, 0)
	return index
end

const function prevIndex(i: number, n: number)
	return if i > 1 then i - 1 else n
end

const function nextIndex(i: number, n: number)
	return if i < n then i + 1 else 1
end

const function area2(a: vector, b: vector, c: vector)
	return (b.x - a.x) * (c.z - a.z) - (c.x - a.x) * (b.z - a.z)
end

const function xorb(x: boolean, y: boolean): boolean
	return not x ~= not y
end

const function left(a: vector, b: vector, c: vector): boolean
	return area2(a, b, c) < 0
end

const function leftOn(a: vector, b: vector, c: vector): boolean
	return area2(a, b, c) <= 0
end

const function collinear(a: vector, b: vector, c: vector): boolean
	return area2(a, b, c) == 0
end

const function intersectProp(a: vector, b: vector, c: vector, d: vector): boolean
	if collinear(a, b, c) or collinear(a, b, d) or collinear(c, d, a) or collinear(c, d, b) then
		return false
	end
	return xorb(left(a, b, c), left(a, b, d)) and xorb(left(c, d, a), left(c, d, b))
end

const function between(a: vector, b: vector, c: vector): boolean
	if not collinear(a, b, c) then
		return false
	end
	if a.x ~= b.x then
		return (a.x <= c.x and c.x <= b.x) or (a.x >= c.x and c.x >= b.x)
	end
	return (a.z <= c.z and c.z <= b.z) or (a.z >= c.z and c.z >= b.z)
end

const function intersect(a: vector, b: vector, c: vector, d: vector): boolean
	if intersectProp(a, b, c, d) then
		return true
	end
	return between(a, b, c) or between(a, b, d) or between(c, d, a) or between(c, d, b)
end

const function vecEqualXZ(a: vector, b: vector): boolean
	return a.x == b.x and a.z == b.z
end

const function diagonalie(i: number, j: number, numVerts: number, verts: {vector}, indices: {number}): boolean
	local d0 = verts[bit32.band(indices[i], 0x0fffffff)]
	local d1 = verts[bit32.band(indices[j], 0x0fffffff)]
	for k = 1, numVerts do
		local k1 = nextIndex(k, numVerts)
		if not ((k == i) or (k1 == i) or (k == j) or (k1 == j)) then
			local p0 = verts[bit32.band(indices[k], 0x0fffffff)]
			local p1 = verts[bit32.band(indices[k1], 0x0fffffff)]
			if not (vecEqualXZ(d0, p0) or vecEqualXZ(d1, p0) or vecEqualXZ(d0, p1) or vecEqualXZ(d1, p1)) then
				if intersect(d0, d1, p0, p1) then
					return false
				end
			end
		end
	end
	return true
end

const function inCone(i: number, j: number, numVerts: number, verts: {vector}, indices: {number}): boolean
	local coneVert = verts[bit32.band(indices[i], 0x0fffffff)]
	local testVert = verts[bit32.band(indices[j], 0x0fffffff)]
	local nextVert = verts[bit32.band(indices[nextIndex(i, numVerts)], 0x0fffffff)]
	local prevVert = verts[bit32.band(indices[prevIndex(i, numVerts)], 0x0fffffff)]
	if leftOn(prevVert, coneVert, nextVert) then
		return left(coneVert, testVert, prevVert) and left(testVert, coneVert, nextVert)
	end
	return not (leftOn(coneVert, testVert, nextVert) and leftOn(testVert, coneVert, prevVert))
end

const function diagonal(i: number, j: number, numVerts: number, verts: {vector}, indices: {number}): boolean
	return inCone(i, j, numVerts, verts, indices) and diagonalie(i, j, numVerts, verts, indices)
end

const function diagonalieLoose(i: number, j: number, numVerts: number, verts: {vector}, indices: {number}): boolean
	local d0 = verts[bit32.band(indices[i], 0x0fffffff)]
	local d1 = verts[bit32.band(indices[j], 0x0fffffff)]
	for k = 1, numVerts do
		local k1 = nextIndex(k, numVerts)
		if not (k == i or k1 == i or k == j or k1 == j) then
			local p0 = verts[bit32.band(indices[k], 0x0fffffff)]
			local p1 = verts[bit32.band(indices[k1], 0x0fffffff)]

			if vecEqualXZ(d0, p0) or vecEqualXZ(d1, p0) or vecEqualXZ(d0, p1) or vecEqualXZ(d1, p1) then
				continue
			end

			if intersectProp(d0, d1, p0, p1) then
				return false
			end
		end
	end
	return true
end

const function inConeLoose(i: number, j: number, numVerts: number, verts: {vector}, indices: {number}): boolean
	local coneVert = verts[bit32.band(indices[i], 0x0fffffff)]
	local testVert = verts[bit32.band(indices[j], 0x0fffffff)]
	local nextVert = verts[bit32.band(indices[nextIndex(i, numVerts)], 0x0fffffff)]
	local prevVert = verts[bit32.band(indices[prevIndex(i, numVerts)], 0x0fffffff)]

	if leftOn(prevVert, coneVert, nextVert) then
		return leftOn(coneVert, testVert, prevVert) and leftOn(testVert, coneVert, nextVert)
	end

	return not (leftOn(coneVert, testVert, nextVert) and leftOn(testVert, coneVert, prevVert))
end

const function diagonalLoose(i: number, j: number, numVerts: number, verts: {vector}, indices: {number}): boolean
	return inConeLoose(i, j, numVerts, verts, indices) and diagonalieLoose(i, j, numVerts, verts, indices)
end

const function triangulate(vertexCount: number, vertices: {vector}, vertexIndices: {number}, triangleIndices: {number})
	local numTris = 0
	local dst = 0

	for i = 1, vertexCount do
		local i1 = nextIndex(i, vertexCount)
		local i2 = nextIndex(i1, vertexCount)
		if diagonal(i, i2, vertexCount, vertices, vertexIndices) then
			vertexIndices[i1] = bit32.bor(vertexIndices[i1], 0x80000000)
		end
	end

	local nv = vertexCount
	while nv > 3 do
		local minLen = -1
		local minIndex = -1
		for i = 1, nv do
			local i1 = nextIndex(i, nv)
			if bit32.btest(vertexIndices[i1], 0x80000000) then
				local p0 = vertices[bit32.band(vertexIndices[i], 0x0fffffff)]
				local p2 = vertices[bit32.band(vertexIndices[nextIndex(i1, nv)], 0x0fffffff)]
				local d = p2 - p0
				local len = d.x^2 + d.z^2
				if minLen < 0 or len < minLen then
					minLen = len
					minIndex = i
				end
			end
		end

		if minIndex == -1 then
			for i = 1, nv do
				local i1 = nextIndex(i, nv)
				local i2 = nextIndex(i1, nv)
				if diagonalLoose(i, i2, nv, vertices, vertexIndices) then
					local p0 = vertices[bit32.band(vertexIndices[i], 0x0fffffff)]
					local p2 = vertices[bit32.band(vertexIndices[nextIndex(i2, nv)], 0x0fffffff)]
					local d = p2 - p0
					local len = d.x^2 + d.z^2
					if minLen < 0 or len < minLen then
						minLen = len
						minIndex = i
					end
				end
			end
			if minIndex == -1 then
				return -numTris
			end
		end

		local i = minIndex
		local i1 = nextIndex(i, nv)
		local i2 = nextIndex(i1, nv)
		triangleIndices[dst+1] = bit32.band(vertexIndices[i], 0x0fffffff)
		triangleIndices[dst+2] = bit32.band(vertexIndices[i1], 0x0fffffff)
		triangleIndices[dst+3] = bit32.band(vertexIndices[i2], 0x0fffffff)
		dst += 3
		numTris += 1
		nv -= 1
		table.remove(vertexIndices, i1)
		if i1 > nv then
			i1 = 1
		end
		local prev = prevIndex(i1, nv)
		if diagonal(prevIndex(prev, nv), i1, nv, vertices, vertexIndices) then
			vertexIndices[prev] = bit32.bor(vertexIndices[prev], 0x80000000)
		else
			vertexIndices[prev] = bit32.band(vertexIndices[prev], 0x0fffffff)
		end

		if diagonal(prev, nextIndex(i1, nv), nv, vertices, vertexIndices) then
			vertexIndices[i1] = bit32.bor(vertexIndices[i1], 0x80000000)
		else
			vertexIndices[i1] = bit32.band(vertexIndices[i1], 0x0fffffff)
		end
	end

	triangleIndices[dst+1] = bit32.band(vertexIndices[1], 0x0fffffff)
	triangleIndices[dst+2] = bit32.band(vertexIndices[2], 0x0fffffff)
	triangleIndices[dst+3] = bit32.band(vertexIndices[3], 0x0fffffff)
	dst += 3
	numTris += 1

	return numTris
end

const function countPolyVerts(polygons: {number}, startIndex: number, maxVerticesPerPoly: number)
	for i = 1, maxVerticesPerPoly do
		if polygons[startIndex + i - 1] == MESH_NULL_INDEX then
			return i-1
		end
	end
	return maxVerticesPerPoly
end

const function uleft(a: vector, b: vector, c: vector)
	return area2(a, b, c) < 0
end

const function getPolyMergeValue(polygons: {number}, polyAStartIndex: number, polyBStartIndex: number, vertices: {vector}, maxVerticesPerPoly: number): vector
	local numVertsA = countPolyVerts(polygons, polyAStartIndex, maxVerticesPerPoly)
	local numVertsB = countPolyVerts(polygons, polyBStartIndex, maxVerticesPerPoly)

	if numVertsA + numVertsB - 2 > maxVerticesPerPoly then
		return vector.create(-1, -1, -1)
	end

	local ea = -1
	local eb = -1

	for i = 1, numVertsA do
		local va0 = polygons[((polyAStartIndex - 1) + (i - 1)) + 1]
		local va1 = polygons[((polyAStartIndex - 1) + (((i - 1) + 1) % numVertsA)) + 1]
		if va0 > va1 then
			va0, va1 = va1, va0
		end
		for j = 1, numVertsB do
			local vb0 = polygons[((polyBStartIndex - 1) + (j - 1)) + 1]
			local vb1 = polygons[((polyBStartIndex - 1) + (((j - 1) + 1) % numVertsB)) + 1]
			if vb0 > vb1 then
				vb0, vb1 = vb1, vb0
			end
			if va0 == vb0 and va1 == vb1 then
				ea = i
				eb = j
				break
			end
		end
	end
	
	if ea == -1 or eb == -1 then
		return vector.create(-1, -1, -1)
	end

	local va = polygons[1 + ((polyAStartIndex - 1) + (((ea - 1) + numVertsA - 1) % numVertsA))]
	local vb = polygons[1 + ((polyAStartIndex - 1) + (ea - 1))]
	local vc = polygons[1 + ((polyBStartIndex - 1) + (((eb - 1) + 2) % numVertsB))]

	if not uleft(
		vertices[va] * vector.create(1, 0, 1),
		vertices[vb] * vector.create(1, 0, 1),
		vertices[vc] * vector.create(1, 0, 1)
		) then
		return vector.create(-1, -1, -1)
	end

	local va2 = polygons[1 + ((polyBStartIndex - 1) + (((eb - 1) + numVertsB - 1) % numVertsB))]
	local vb2 = polygons[1 + ((polyBStartIndex - 1) + (eb - 1))]
	local vc2 = polygons[1 + ((polyAStartIndex - 1) + (((ea - 1) + 2) % numVertsA))]

	if not uleft(
		vertices[va2] * vector.create(1, 0, 1),
		vertices[vb2] * vector.create(1, 0, 1),
		vertices[vc2] * vector.create(1, 0, 1)
		) then
		return vector.create(-1, -1, -1)
	end

	local vaEdge = polygons[1 + ((polyAStartIndex - 1) + (((ea - 1) + 1) % numVertsA))]
	local vbEdge = polygons[1 + ((polyAStartIndex - 1) + (ea - 1))]
	local d = vertices[vaEdge] - vertices[vbEdge]
	return vector.create(d.x * d.x + d.z * d.z, ea, eb)
end

const function mergePolyVerts(polygons: {number}, polyAStartIndex: number, polyBStartIndex: number, edgeIndexA: number, edgeIndexB: number, tempStartIndex: number, maxVerticesPerPoly: number)
	local numVertsA = countPolyVerts(polygons, polyAStartIndex, maxVerticesPerPoly)
	local numVertsB = countPolyVerts(polygons, polyBStartIndex, maxVerticesPerPoly)

	for i = 1, maxVerticesPerPoly do
		polygons[tempStartIndex + i - 1] = MESH_NULL_INDEX
	end

	local n = 0

	for i = 1, numVertsA - 1 do
		polygons[tempStartIndex + n] = polygons[1 + ((polyAStartIndex - 1) + (((edgeIndexA - 1) + 1 + (i - 1)) % numVertsA))]
		n += 1
	end

	for i = 1, numVertsB - 1 do
		polygons[tempStartIndex + n] = polygons[1 + ((polyBStartIndex - 1) + (((edgeIndexB - 1) + 1 + (i - 1)) % numVertsB))]
		n += 1
	end

	for i = 1, maxVerticesPerPoly do
		polygons[polyAStartIndex + i - 1] = polygons[tempStartIndex + i - 1]
	end
end

const function canRemoveVertex(mesh: Types.PolyMesh, removeIndex: number)
	local maxVertsPerPoly = mesh.maxVerticesPerPoly
	local polygons = mesh.polys

	local numTouchedVerts = 0
	local numRemainingEdges = 0

	for i = 1, mesh.numPolys do
		const polyStart = (i - 1) * maxVertsPerPoly * 2 + 1
		const numVerts = countPolyVerts(mesh.polys, polyStart, maxVertsPerPoly)
		
		local numRemoved = 0
		for j = 1, numVerts do
			if polygons[polyStart + j - 1] == removeIndex then
				numTouchedVerts += 1
				numRemoved += 1
			end
		end
		
		if numRemoved ~= 0 then
			numRemainingEdges += numVerts - (numRemoved + 1)
		end
	end

	if numRemainingEdges <= 2 then
		return false
	end

	local maxEdges = numTouchedVerts*2
	local edges = table.create(maxEdges * 3) :: {number}
	local numEdges = 0

	for i = 1, mesh.numPolys do
		const polyStart = (i - 1) * maxVertsPerPoly * 2 + 1
		const numVerts = countPolyVerts(mesh.polys, polyStart, maxVertsPerPoly)
		
		local j = 1
		local k = numVerts
		
		while j <= numVerts do
			if mesh.polys[polyStart + j - 1] == removeIndex or mesh.polys[polyStart + k - 1] == removeIndex then
				local a = mesh.polys[polyStart + j - 1]
				local b = mesh.polys[polyStart + k - 1]
				if b == removeIndex then
					a, b = b, a
				end
				
				local exists = false
				for m = 1, numEdges do
					const e = (m - 1) * 3
					if edges[e + 2] == b then
						edges[e + 3] += 1
						exists = true
						break
					end
				end
				
				if not exists then
					const e = numEdges * 3
					edges[e+1] = a
					edges[e+2] = b
					edges[e+3] = 1
					numEdges += 1
				end
			end
			k = j
			j += 1
		end
	end

	local numOpenEdges = 0
	for i = 1, numEdges do
		if edges[(i - 1) * 3 + 3] < 2 then
			numOpenEdges += 1
		end
	end
	
	return numOpenEdges <= 2
end

const function pushFront(value: number, arr: {number}, an: number): number
	an += 1
	for i = an+1, 1, -1 do
		arr[i] = arr[i-1]
	end
	arr[1] = value
	return an
end

const function pushBack(value: number, arr: {number}, an: number): number
	an += 1
	arr[an] = value
	return an
end

const function removeVertex(context: Types.BuildContext, mesh: Types.PolyMesh, removeIndex: number)
	const maxVertsPerPoly = mesh.maxVerticesPerPoly
	
	local numRemovedVerts = 0
	for i = 1, mesh.numPolys do
		local polyStart = (i - 1) * maxVertsPerPoly * 2 + 1
		local numVerts = countPolyVerts(mesh.polys, polyStart, maxVertsPerPoly)
		for j = 1, numVerts do
			if mesh.polys[polyStart + j - 1] == removeIndex then
				numRemovedVerts += 1
			end
		end
	end
	
	const edges = table.create(numRemovedVerts * maxVertsPerPoly * 4, 0)
	local numEdges = 0
	const hole = table.create(numRemovedVerts * maxVertsPerPoly, 0)
	local numHoles = 0
	const hRegion = table.create(numRemovedVerts * maxVertsPerPoly, 0)
	const hArea = table.create(numRemovedVerts * maxVertsPerPoly, 0)
	
	do
		local i = 1
		while i <= mesh.numPolys do
			const polyStart = (i - 1) * maxVertsPerPoly * 2 + 1
			const numVerts = countPolyVerts(mesh.polys, polyStart, maxVertsPerPoly)
			local hasRemove = false
			
			for j = 1, maxVertsPerPoly do
				if mesh.polys[polyStart + j - 1] == removeIndex then
					hasRemove = true
					break
				end
			end
			
			if hasRemove then
				do
					local j = 1
					local k = numVerts
					while j <= numVerts do
						if mesh.polys[polyStart + j - 1] ~= removeIndex and mesh.polys[polyStart + k - 1] ~= removeIndex then
							const e = 4 * numEdges
							edges[e+1] = mesh.polys[polyStart + k - 1]
							edges[e+2] = mesh.polys[polyStart + j - 1]
							edges[e+3] = mesh.regions[i]
							edges[e+4] = mesh.areas[i]
							numEdges += 1
						end
						k = j
						j += 1
					end
				end
				
				const lastPolyStart = (mesh.numPolys - 1) * maxVertsPerPoly * 2 + 1
				if polyStart ~= lastPolyStart then
					for j = 1, maxVertsPerPoly do
						mesh.polys[polyStart + j - 1] = mesh.polys[lastPolyStart + j - 1]
					end
				end
				
				for j = 1, maxVertsPerPoly do
					mesh.polys[lastPolyStart + j - 1] = MESH_NULL_INDEX
				end
				
				mesh.regions[i] = mesh.regions[mesh.numPolys]
				mesh.areas[i] = mesh.areas[mesh.numPolys]
				mesh.numPolys -= 1
				continue
			end
			i += 1
		end
	end

	table.remove(mesh.vertices, removeIndex)
	mesh.numVertices -= 1
	
	for i = 1, mesh.numPolys do
		const polyStart = (i - 1) * maxVertsPerPoly * 2 + 1
		const numVerts = countPolyVerts(mesh.polys, polyStart, maxVertsPerPoly)
		for j = 1, numVerts do
			if mesh.polys[polyStart + j - 1] > removeIndex then
				mesh.polys[polyStart + j - 1] -= 1
			end
		end
	end
	
	for i = 1, numEdges do
		local baseIndex = (i - 1) * 4
		if edges[baseIndex + 1] > removeIndex then
			edges[baseIndex + 1] -= 1
		end
		if edges[baseIndex + 2] > removeIndex then
			edges[baseIndex + 2] -= 1
		end
	end
	
	if numEdges == 0 then
		return
	end
	
	local numHolesRegion = 0
	local numHolesArea = 0

	numHoles = pushBack(edges[1], hole, numHoles)
	numHolesRegion = pushBack(edges[3], hRegion, numHolesRegion)
	numHolesArea = pushBack(edges[4], hArea, numHolesArea)
	
	while numEdges > 0 do
		local match = false
		local i = 1
		
		while i <= numEdges do
			const e = (i - 1) * 4
			const ea = edges[e+1]
			const eb = edges[e+2]
			const r = edges[e+3]
			const a = edges[e+4]
			local add = false
			
			if hole[1] == eb then
				numHoles = pushFront(ea, hole, numHoles)
				numHolesRegion = pushFront(r, hRegion, numHolesRegion)
				numHolesArea = pushFront(a, hArea, numHolesArea)
				add = true
			elseif hole[numHoles] == ea then
				numHoles = pushBack(eb, hole, numHoles)
				numHolesRegion = pushBack(r, hRegion, numHolesRegion)
				numHolesArea = pushBack(a, hArea, numHolesArea)
				add = true
			end
			
			if add then
				const e1 = (numEdges - 1) * 4
				edges[e+1] = edges[e1+1]
				edges[e+2] = edges[e1+2]
				edges[e+3] = edges[e1+3]
				edges[e+4] = edges[e1+4]
				numEdges -= 1
				match = true
			else
				i += 1
			end
		end
		
		if not match then
			break
		end
	end
	
	const tris = table.create(numHoles * 3) :: {number}
	const triVerts = table.create(numHoles) :: {vector}
	const triHoles = table.create(numHoles) :: {number}
	
	for i = 1, numHoles do
		const pi = hole[i]
		triVerts[i] = mesh.vertices[pi]
		triHoles[i] = i
	end
	local numTris = triangulate(numHoles, triVerts, triHoles, tris)
	if numTris < 0 then
		numTris = -numTris
		context.log('warning', 'removeVertex: triangulate() returned bad results.')
	end
	
	const polys = table.create((numTris + 1) * maxVertsPerPoly, MESH_NULL_INDEX)
	const polyRegions = table.create(numTris) :: {number}
	const polyAreas = table.create(numTris) :: {number}
	
	local numPolys = 0
	for j = 1, numTris do
		const ti = (j - 1) * 3
		const t0, t1, t2 = tris[ti+1], tris[ti+2], tris[ti+3]
		if t0 ~= t1 and t0 ~= t2 and t1 ~= t2 then
			polys[numPolys * maxVertsPerPoly + 1] = hole[t0]
			polys[numPolys * maxVertsPerPoly + 2] = hole[t1]
			polys[numPolys * maxVertsPerPoly + 3] = hole[t2]
			
			if hRegion[t0] ~= hRegion[t1] or hRegion[t1] ~= hRegion[t2] then
				polyRegions[numPolys+1] = MULTIPLE_REGIONS
			else
				polyRegions[numPolys+1] = hRegion[t0]
			end
			
			polyAreas[numPolys+1] = hArea[t0]
			numPolys += 1
		end
	end
	
	if numPolys == 0 then
		return
	end
	
	if maxVertsPerPoly > 3 then
		while true do
			local bestMergeVal = 0
			local bestPa = 0
			local bestPb = 0
			local bestEa = 0
			local bestEb = 0

			for j = 1, numPolys - 1 do
				for k = j + 1, numPolys do
					local paStart = (j - 1) * maxVertsPerPoly + 1
					local pbStart = (k - 1) * maxVertsPerPoly + 1
					local result = getPolyMergeValue(polys, paStart, pbStart, mesh.vertices, maxVertsPerPoly)
					if result.x > bestMergeVal then
						bestMergeVal = result.x
						bestPa = j
						bestPb = k
						bestEa = result.y
						bestEb = result.z
					end
				end
			end

			if bestMergeVal > 0 then
				local paStart = (bestPa - 1) * maxVertsPerPoly + 1
				local pbStart = (bestPb - 1) * maxVertsPerPoly + 1
				mergePolyVerts(polys, paStart, pbStart, bestEa, bestEb, numTris * maxVertsPerPoly + 1, maxVertsPerPoly)
				
				if polyRegions[bestPa] ~= polyRegions[bestPb] then
					polyRegions[bestPa] = MULTIPLE_REGIONS
				end
				
				const lastStart = (numPolys - 1) * maxVertsPerPoly + 1
				if pbStart ~= lastStart then
					for m = 1, maxVertsPerPoly do
						polys[pbStart + m - 1] = polys[lastStart + m - 1]
					end
				end
				polyRegions[bestPb] = polyRegions[numPolys]
				polyAreas[bestPb] = polyAreas[numPolys]
				numPolys -= 1
			else
				break
			end
		end
	end
	
	for i = 1, numPolys do
		const meshPolyStart = mesh.numPolys * maxVertsPerPoly * 2 + 1
		const polyStart = (i - 1) * maxVertsPerPoly + 1
		
		for j = 1, maxVertsPerPoly do
			mesh.polys[meshPolyStart + j - 1] = MESH_NULL_INDEX
		end
		
		for j = 1, maxVertsPerPoly do
			mesh.polys[meshPolyStart + j - 1] = polys[polyStart + j - 1]
		end
		
		mesh.numPolys += 1
		mesh.regions[mesh.numPolys] = polyRegions[i]
		mesh.areas[mesh.numPolys] = polyAreas[i]
	end
end

type Edge = {
	Vert: {number},
	PolyEdge: {number},
	Poly: {number}
}

const function buildMeshAdjacency(polys: {number}, numPolys: number, numVerts: number, maxVerticesPerPoly: number)
	const maxEdgeCount = numPolys * maxVerticesPerPoly
	const firstEdge = table.create(numVerts, MESH_NULL_INDEX)
	const nextEdge = table.create(maxEdgeCount, MESH_NULL_INDEX)
	
	const edges = table.create(maxEdgeCount) :: {Edge}
	local edgeCount = 0

	for polyIndex = 1, numPolys do
		const polyStart = (polyIndex - 1) * maxVerticesPerPoly * 2
		for vertIndex = 1, maxVerticesPerPoly do
			if polys[polyStart+vertIndex] == MESH_NULL_INDEX then
				break
			end
			const v0 = polys[polyStart+vertIndex]
			const v1 = if vertIndex+1 > maxVerticesPerPoly or polys[polyStart+vertIndex+1] == MESH_NULL_INDEX
				then polys[polyStart+1]
				else polys[polyStart+vertIndex+1]
			if v0 < v1 then
				const edge: Edge = {
					Vert = {v0, v1},
					Poly = {polyIndex, polyIndex},
					PolyEdge = {vertIndex, 1}
				}
				edgeCount += 1
				edges[edgeCount] = edge
				nextEdge[edgeCount] = firstEdge[v0]
				firstEdge[v0] = edgeCount
			end
		end
	end

	for polyIndex = 1, numPolys do
		const polyStart = (polyIndex - 1) * maxVerticesPerPoly * 2
		for vertIndex = 1, maxVerticesPerPoly do
			if polys[polyStart + vertIndex] == MESH_NULL_INDEX then
				break
			end
			const v0 = polys[polyStart + vertIndex]
			const v1 = if vertIndex+1 > maxVerticesPerPoly or polys[polyStart+vertIndex+1] == MESH_NULL_INDEX
				then polys[polyStart+1]
				else polys[polyStart+vertIndex+1]
			if v0 > v1 then
				local e = firstEdge[v1]
				while e ~= MESH_NULL_INDEX do
					const edge = edges[e]
					if edge.Vert[2] == v0 and edge.Poly[1] == edge.Poly[2] then
						edge.Poly[2] = polyIndex
						edge.PolyEdge[2] = vertIndex
						break
					end
					e = nextEdge[e]
				end
			end
		end
	end

	for i = 1, edgeCount do
		const edge = edges[i]
		if edge.Poly[1] ~= edge.Poly[2] then
			polys[(edge.Poly[1] - 1) * maxVerticesPerPoly * 2 + maxVerticesPerPoly + edge.PolyEdge[1]] = edge.Poly[2]
			polys[(edge.Poly[2] - 1) * maxVerticesPerPoly * 2 + maxVerticesPerPoly + edge.PolyEdge[2]] = edge.Poly[1]
		end
	end
end

function Mesh.buildPolyMesh(context: Types.BuildContext, contourSet: Types.ContourSet, maxVerticesPerPoly: number)
	context.startTimer('buildPolyMesh')
	local maxVertices = 0
	local maxTris = 0
	local maxVertsPerCont = 0

	for _, contour in contourSet.contours do
		if #contour.vertices < 3 then
			continue
		end
		maxVertices += #contour.vertices
		maxTris += #contour.vertices - 2
		maxVertsPerCont = math.max(maxVertsPerCont, #contour.vertices)
	end

	const mesh: Types.PolyMesh = {
		vertices = table.create(maxVertices, vector.zero),
		polys = table.create(maxTris * maxVerticesPerPoly * 2, MESH_NULL_INDEX),
		regions = table.create(maxTris, 0),
		areas = table.create(maxTris, 0),
		flags = {},
		numVertices = 0,
		numPolys = 0,
		maxPolys = maxTris,
		maxVerticesPerPoly = maxVerticesPerPoly,
		boundsMin = contourSet.boundsMin,
		boundsMax = contourSet.boundsMax,
		cellSize = contourSet.cellSize,
		cellHeight = contourSet.cellHeight,
		borderSize = contourSet.borderSize,
		maxEdgeError = contourSet.maxError
	}

	const vertexFlags: {number} = table.create(maxVertices, 0)
	const vertexMap: {[vector]: {number}} = {}
	const vertexIndices: {number} = table.create(maxVertsPerCont, -1)
	const triIndices: {number} = table.create(maxVertsPerCont * 3, -1)
	const polyIndices: {number} = table.create((maxVertsPerCont + 1) * maxVerticesPerPoly, MESH_NULL_INDEX)

	const tempPolyStart = maxVertsPerCont * maxVerticesPerPoly + 1

	for contourIndex, contour in contourSet.contours do
		if #contour.vertices < 3 then
			continue
		end

		for i = 1, #contour.vertices do
			vertexIndices[i] = i
		end

		local numTris = triangulate(#contour.vertices, contour.vertices, vertexIndices, triIndices)
		if numTris <= 0 then
			context.log('warning', 'Bad triangulation on contour %d.', contourIndex)
			numTris = math.abs(numTris)
		end

		for vertIndex, vertex in contour.vertices do
			local flags = contour.connections[vertIndex]
			local vertexId = addVertex(mesh, vertex, vertexFlags, vertexMap)
			vertexIndices[vertIndex] = vertexId
			if bit32.band(flags, BORDER_VERTEX) ~= 0 then
				vertexFlags[vertexId] = 1
			end
		end

		local numPolys = 0
		for i = 1, maxVertsPerCont * maxVerticesPerPoly do
			polyIndices[i] = MESH_NULL_INDEX
		end

		for i = 1, numTris*3, 3 do
			local v0, v1, v2 = triIndices[i], triIndices[i+1], triIndices[i+2]
			if v0 ~= v1 and v0 ~= v2 and v1 ~= v2 then
				polyIndices[numPolys * maxVerticesPerPoly + 1] = vertexIndices[v0]
				polyIndices[numPolys * maxVerticesPerPoly + 2] = vertexIndices[v1]
				polyIndices[numPolys * maxVerticesPerPoly + 3] = vertexIndices[v2]
				numPolys += 1
			end
		end

		if numPolys == 0 then
			continue
		end
		
		if maxVerticesPerPoly > 3 then
			while true do
				local bestMergeVal = 0
				local bestPa = 0
				local bestPb = 0
				local bestEa = 0
				local bestEb = 0

				for j = 1, numPolys - 1 do
					for k = j + 1, numPolys do
						local paStart = (j - 1) * maxVerticesPerPoly + 1
						local pbStart = (k - 1) * maxVerticesPerPoly + 1
						local result = getPolyMergeValue(polyIndices, paStart, pbStart, mesh.vertices, maxVerticesPerPoly)
						if result.x > bestMergeVal then
							bestMergeVal = result.x
							bestPa = j
							bestPb = k
							bestEa = result.y
							bestEb = result.z
						end
					end
				end
				
				if bestMergeVal > 0 then
					local paStart = (bestPa - 1) * maxVerticesPerPoly + 1
					local pbStart = (bestPb - 1) * maxVerticesPerPoly + 1
					mergePolyVerts(polyIndices, paStart, pbStart, bestEa, bestEb, tempPolyStart, maxVerticesPerPoly)
					for m = 1, maxVerticesPerPoly do
						polyIndices[pbStart + m - 1] = polyIndices[(numPolys - 1) * maxVerticesPerPoly + m]
					end
					numPolys -= 1
				else
					break
				end
			end
		end

		for j = 1, numPolys do
			local pbStart = mesh.numPolys * maxVerticesPerPoly * 2 + 1
			local qStart = (j - 1) * maxVerticesPerPoly + 1
			for k = 1, maxVerticesPerPoly do
				mesh.polys[pbStart + k - 1] = polyIndices[qStart + k - 1]
			end
			mesh.numPolys += 1
			mesh.regions[mesh.numPolys] = contour.region
			mesh.areas[mesh.numPolys] = contour.area
		end
	end

	mesh.numVertices = #mesh.vertices
	do
		local i = 1
		while i <= mesh.numVertices do
			if vertexFlags[i] ~= 0 then
				if not canRemoveVertex(mesh, i) then
					i += 1
					continue
				end
				removeVertex(context, mesh, i)
				table.remove(vertexFlags, i)
			else
				i += 1
			end
		end
	end

	buildMeshAdjacency(mesh.polys, mesh.numPolys, mesh.numVertices, mesh.maxVerticesPerPoly)

	if mesh.borderSize > 0 then
		const width = contourSet.width
		const height = contourSet.height
		const polys = mesh.polys
		const verts = mesh.vertices

		for polyIndex = 1, mesh.numPolys do
			const polyStart = (polyIndex - 1) * maxVerticesPerPoly * 2
			for vertIndex = 1, maxVerticesPerPoly do
				if polys[polyStart + vertIndex] == MESH_NULL_INDEX then
					break
				end
				if polys[polyStart + maxVerticesPerPoly + vertIndex] ~= MESH_NULL_INDEX then
					continue
				end
				local nextVertIndex = vertIndex + 1
				if nextVertIndex > maxVerticesPerPoly or polys[polyStart + nextVertIndex] == MESH_NULL_INDEX then
					nextVertIndex = 1
				end
				const va = verts[polys[polyStart + vertIndex]]
				const vb = verts[polys[polyStart + nextVertIndex]]
				if va.x == 0 and vb.x == 0 then
					polys[polyStart + maxVerticesPerPoly + vertIndex] = bit32.bor(EXTERNAL_LINK_FLAG, 0)
				elseif va.z == height and vb.z == height then
					polys[polyStart + maxVerticesPerPoly + vertIndex] = bit32.bor(EXTERNAL_LINK_FLAG, 1)
				elseif va.x == width and vb.x == width then
					polys[polyStart + maxVerticesPerPoly + vertIndex] = bit32.bor(EXTERNAL_LINK_FLAG, 2)
				elseif va.z == 0 and vb.z == 0 then
					polys[polyStart + maxVerticesPerPoly + vertIndex] = bit32.bor(EXTERNAL_LINK_FLAG, 3)
				end
			end
		end
	end

	-- Clear up unused keys
	for i = #mesh.polys, mesh.numPolys*maxVerticesPerPoly*2+1, -1 do
		mesh.polys[i] = nil
	end
	for i = #mesh.regions, mesh.numPolys+1, -1 do
		mesh.regions[i] = nil
	end
	for i = #mesh.areas, mesh.numPolys+1, -1 do
		mesh.areas[i] = nil
	end
	for i = #mesh.vertices, mesh.numVertices+1, -1 do
		mesh.vertices[i] = nil
	end

	if mesh.numVertices > 0xffff then
		context.log('error', 'buildPolyMesh: The resulting mesh has too many vertices (%d, max %d).', mesh.numVertices, 0xffff)
	end

	if mesh.numPolys > 0xffff then
		context.log('error', 'buildPolyMesh: The resulting mesh has too many polygons (%d, max %d).', mesh.numPolys, 0xffff)
	end

	mesh.flags = table.create(mesh.numPolys, 0)
	context.stopTimer('buildPolyMesh')
	return mesh
end

function Mesh.mergePolyMeshes(
	context: Types.BuildContext,
	polyMeshes: {Types.PolyMesh}
): Types.PolyMesh
	-- TODO
	error('not implemented')
end

function Mesh.copyPolyMesh(
	context: Types.BuildContext,
	polyMesh: Types.PolyMesh
): Types.PolyMesh
	return {
		vertices = table.clone(polyMesh.vertices),
		polys = table.clone(polyMesh.polys),
		regions = table.clone(polyMesh.regions),
		flags = table.clone(polyMesh.flags),
		areas = table.clone(polyMesh.areas),
		numVertices = polyMesh.numVertices,
		numPolys = polyMesh.numPolys,
		maxPolys = polyMesh.maxPolys,
		maxVerticesPerPoly = polyMesh.maxVerticesPerPoly,
		boundsMin = polyMesh.boundsMin,
		boundsMax = polyMesh.boundsMax,
		cellSize = polyMesh.cellSize,
		cellHeight = polyMesh.cellHeight,
		borderSize = polyMesh.borderSize,
		maxEdgeError = polyMesh.maxEdgeError
	}
end

return table.freeze(Mesh)
