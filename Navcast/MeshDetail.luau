--!strict
--!native
--!optimize 2
const Types = require('./Types')
const Common = require('./Common')
const MESH_NULL_INDEX, NOT_CONNECTED, DETAIL_EDGE_BOUNDARY, MULTIPLE_REGIONS =
	Common.MESH_NULL_INDEX, Common.NOT_CONNECTED, Common.DETAIL_EDGE_BOUNDARY, Common.MULTIPLE_REGIONS
const getDirOffsetX, getDirOffsetY, getConnection =
	Common.getDirOffsetX, Common.getDirOffsetY, Common.getConnection

const MeshDetail = {}

const UNSET_HEIGHT = 0xffff
const MAX_VERTS = 127
const MAX_TRIS = 255
const MAX_VERTS_PER_EDGE = 32
const RETRACT_SIZE = 256

const EV_UNDEF = -1
const EV_HULL = -2

type HeightPatch = {
	data: {number},
	xMin: number,
	yMin: number,
	width: number,
	height: number,
}

const function vecDotXZ(p0: vector, p1: vector)
	return vector.dot(vector.create(p0.x, 0, p0.z), vector.create(p1.x, 0, p1.z))
end

const function vecDistSqXZ(p: vector, q: vector): number
	return (q.x - p.x)^2 + (q.z - p.z)^2
end

const function vecDistZX(p: vector, q: vector): number
	return math.sqrt(vecDistSqXZ(p, q))
end

const function vecCrossXZ(p0: vector, p1: vector, p2: vector): number
	local u0 = p1.x - p0.x
	local v0 = p1.z - p0.z
	local u1 = p2.x - p0.x
	local v1 = p2.z - p0.z
	return u0 * v1 - v0 * u1
end

const function circumcircle(p0: vector, p1: vector, p2: vector): (vector, number)
	const v0 = vector.zero
	const v1 = p1 - p0
	const v2 = p2 - p0

	const cross = vecCrossXZ(v0, v1, v2)

	if math.abs(cross) > 1e-6 then
		const v0sq = vecDotXZ(v0, v0)
		const v1sq = vecDotXZ(v1, v1)
		const v2sq = vecDotXZ(v2, v2)
		const c = vector.create(
			(v0sq * (v1.z - v2.z) + v1sq * (v2.z - v0.z) + v2sq * (v0.z - v1.z)) / (2*cross),
			0,
			(v0sq * (v2.x - v1.x) + v1sq * (v0.x - v2.x) + v2sq * (v1.x - v0.x)) / (2*cross)
		)
		const r = vecDistZX(c, v0)
		return c + p0, r
	end

	return p0, 0
end

const function distancePtTri(p: vector, a: vector, b: vector, c: vector): number
	const v0 = c - a
	const v1 = b - a
	const v2 = p - a

	const dot00 = vecDotXZ(v0, v0)
	const dot01 = vecDotXZ(v0, v1)
	const dot02 = vecDotXZ(v0, v2)
	const dot11 = vecDotXZ(v1, v1)
	const dot12 = vecDotXZ(v1, v2)

	const invDenom = 1 / (dot00 * dot11 - dot01 * dot01)
	const u = (dot11 * dot02 - dot01 * dot12) * invDenom
	local v = (dot00 * dot12 - dot01 * dot02) * invDenom

	if u >= -1e-4 and v >= -1e-4 and (u+v) <= 1+1e-4 then
		const y = a.y + v0.y*u + v1.y*v
		return math.abs(y-p.y)
	end
	return math.huge
end

const function distancePtSeg(pt: vector, p: vector, q: vector)
	const pq = q - p
	local dv = pt - p

	const d = vector.dot(pq, pq)
	local t = vector.dot(pq, dv)

	if d > 0 then
		t /= d
	end
	if t < 0 then
		t = 0
	elseif t > 1 then
		t = 1
	end

	dv = (p + t*pq - pt)
	return vector.dot(dv, dv)
end

const function distancePtSeg2d(pt: vector, p: vector, q: vector)
	return distancePtSeg(vector.create(pt.x, 0, pt.z), vector.create(p.x, 0, p.z), vector.create(q.x, 0, q.z))
end

const function distanceToTriMesh(point: vector, verts: {vector}, tris: {number}, numTris: number)
	local dmin = math.huge
	for i = 0, numTris-1 do
		const va = verts[tris[i*4+1]]
		const vb = verts[tris[i*4+2]]
		const vc = verts[tris[i*4+3]]
		local d = distancePtTri(point, va, vb, vc)
		if d < dmin then
			dmin = d
		end
	end
	if dmin == math.huge then
		return -1
	end
	return dmin
end

const function distanceToPoly(verts: {vector}, numVerts: number, point: vector)
	local dmin = math.huge
	local j = numVerts
	local c = false
	for i = 1, numVerts do
		local vi = verts[i]
		local vj = verts[j]
		if (vi.z > point.z) ~= (vj.z > point.z) and point.x < (vj.x - vi.x) * (point.z - vi.z) / (vj.z - vi.z) + vi.x then
			c = not c
		end
		dmin = math.min(dmin, distancePtSeg2d(point, vj, vi))
		j = i
	end
	return if c then -dmin else dmin
end

const function getHeight(point: vector,
	cellSize: number, inverseCellSize: number,
	cellHeight: number, radius: number,
	heightPatch: HeightPatch
)
	local ix = math.floor(point.x * inverseCellSize + 0.01)
	local iz = math.floor(point.z * inverseCellSize + 0.01)
	ix = math.clamp(ix - heightPatch.xMin, 0, heightPatch.width - 1)
	iz = math.clamp(iz - heightPatch.yMin, 0, heightPatch.height - 1)
	local h = heightPatch.data[ix + iz * heightPatch.width + 1]

	if h == UNSET_HEIGHT then
		local x = 1
		local z = 0
		local dx = 1
		local dz = 0
		local maxSize = radius * 2 + 1
		local maxIter = maxSize * maxSize - 1

		local nextRingIterStart = 8
		local nextRingIters = 16

		local dmin = math.huge
		for i = 0, maxIter - 1 do
			const nx = ix + x
			const nz = iz + z
			if nx >= 0 and nz >= 0 and nx < heightPatch.width and nz < heightPatch.height then
				const nh = heightPatch.data[nx + nz * heightPatch.width + 1]
				if nh ~= UNSET_HEIGHT then
					const d = math.abs(nh * cellHeight - point.y)
					if d < dmin then
						h = nh
						dmin = d
					end
				end
			end

			if i + 1 == nextRingIterStart then
				if h ~= UNSET_HEIGHT then break end
				nextRingIterStart = nextRingIterStart + nextRingIters
				nextRingIters = nextRingIters + 8
			end

			if x == z or (x < 0 and x == -z) or (x > 0 and x == 1 - z) then
				dx, dz = -dz, dx
			end
			x = x + dx
			z = z + dz
		end
	end
	return h
end

const function findEdge(edges: {number}, s: number, t: number): number
	for i = 0, (#edges // 4) - 1 do
		local e = i * 4
		if (edges[e + 1] == s and edges[e + 2] == t) or (edges[e + 1] == t and edges[e + 2] == s) then
			return i + 1
		end
	end
	return EV_UNDEF
end

const function addEdge(context: Types.BuildContext, edges: {number}, maxEdges: number, s: number, t: number, l: number, r: number)
	if (#edges // 4) >= maxEdges then
		context.log('error', 'addEdge: Too many edges')
		return EV_UNDEF
	end
	local e = findEdge(edges, s, t)
	if e == EV_UNDEF then
		local edgeIdx = #edges
		edges[edgeIdx + 1] = s
		edges[edgeIdx + 2] = t
		edges[edgeIdx + 3] = l
		edges[edgeIdx + 4] = r
		return #edges // 4
	end
	return EV_UNDEF
end

const function updateLeftFace(edges: {number}, e: number, s: number, t: number, f: number)
	local eo = (e - 1) * 4
	if edges[eo+1] == s and edges[eo+2] == t and edges[eo+3] == EV_UNDEF then
		edges[eo+3] = f
	elseif edges[eo+2] == s and edges[eo+1] == t and edges[eo+4] == EV_UNDEF then
		edges[eo+4] = f
	end
end

const function overlapSegSeg2d(a: vector, b: vector, c: vector, d: vector): boolean
	const a0 = vecCrossXZ(a, b, d)
	const a1 = vecCrossXZ(a, b, c)
	if a0*a1 < 0 then
		local a2 = vecCrossXZ(c, d, a)
		local a3 = a2 + a1 - a0
		if a2 * a3 < 0 then
			return true
		end
	end
	return false
end

const function overlapEdges(points: {vector}, edges: {number}, s1: number, t1: number): boolean
	for i = 0, (#edges // 4 - 1) do
		const s0 = edges[i*4+1]
		const t0 = edges[i*4+2]
		if s0 == s1 or s0 == t1 or t0 == s1 or t0 == t1 then
			continue
		end
		if overlapSegSeg2d(points[s0], points[t0], points[s1], points[t1]) then
			return true
		end
	end
	return false
end

const function completeFacet(
	context: Types.BuildContext,
	points: {vector},
	numPoints: number,
	edges: {number},
	maxEdges: number,
	numFaces: number,
	e: number
): number
	local EPS_FACET = 1e-5
	local edgeIdx = (e - 1) * 4
	
	local s
	local t
	if edges[edgeIdx + 3] == EV_UNDEF then
		s = edges[edgeIdx + 1]
		t = edges[edgeIdx + 2]
	elseif edges[edgeIdx + 4] == EV_UNDEF then
		s = edges[edgeIdx + 2]
		t = edges[edgeIdx + 1]
	else
		return numFaces
	end

	local pt = numPoints+1
	local c = vector.zero
	local r = -1
	
	for u = 1, numPoints do
		if u == s or u == t then
			continue
		end
		if vecCrossXZ(points[s], points[t], points[u]) > EPS_FACET then
			if r < 0 then
				pt = u
				c, r = circumcircle(points[s], points[t], points[u])
				continue
			end
			const d = vecDistZX(c, points[u])
			if d > r * 1.001 then
				continue
			elseif d < r * 0.999 then
				pt = u
				c, r = circumcircle(points[s], points[t], points[u])
			else
				if overlapEdges(points, edges, s, u) then
					continue
				end
				if overlapEdges(points, edges, t, u) then
					continue
				end
				pt = u
				c, r = circumcircle(points[s], points[t], points[u])
			end
		end
	end

	if pt <= numPoints then
		numFaces += 1
		updateLeftFace(edges, e, s, t, numFaces)

		local newEdge = findEdge(edges, pt, s)
		if newEdge == EV_UNDEF then
			addEdge(context, edges, maxEdges, pt, s, numFaces, EV_UNDEF)
		else
			updateLeftFace(edges, newEdge, pt, s, numFaces)
		end

		newEdge = findEdge(edges, t, pt)
		if newEdge == EV_UNDEF then
			addEdge(context, edges, maxEdges, t, pt, numFaces, EV_UNDEF)
		else
			updateLeftFace(edges, newEdge, t, pt, numFaces)
		end
	else
		updateLeftFace(edges, e, s, t, EV_HULL)
	end

	return numFaces
end

const function delaunayHull(
	context: Types.BuildContext,
	points: {vector},
	numPoints: number,
	hull: {number},
	numHull: number,
	tris: {number},
	edges: {number}
)
	local maxEdges = numPoints * 10
	local numFaces = 0

	for i = 1, numHull do
		local j = (i - 2) % numHull + 1
		addEdge(context, edges, maxEdges, hull[j], hull[i], EV_HULL, EV_UNDEF)
	end

	local currentEdge = 0
	while currentEdge < (#edges // 4) do
		if edges[currentEdge * 4 + 3] == EV_UNDEF then
			numFaces = completeFacet(context, points, numPoints, edges, maxEdges, numFaces, currentEdge+1)
		end
		if edges[currentEdge * 4 + 4] == EV_UNDEF then
			numFaces = completeFacet(context, points, numPoints, edges, maxEdges, numFaces, currentEdge+1)
		end
		currentEdge += 1
	end

	table.clear(tris)
	for i = 1, numFaces * 4 do
		tris[i] = -1
	end

	for i = 1, #edges // 4 do
		const e = (i - 1) * 4
		if edges[e+4] > 0 then
			const t = (edges[e+4] - 1) * 4
			if tris[t+1] == -1 then
				tris[t+1] = edges[e+1]
				tris[t+2] = edges[e+2]
			elseif tris[t+1] == edges[e+2] then
				tris[t+3] = edges[e+1]
			elseif tris[t+2] == edges[e+1] then
				tris[t+3] = edges[e+2]
			end
		end
		if edges[e+3] > 0 then
			const t = (edges[e+3] - 1) * 4
			if tris[t+1] == -1 then
				tris[t+1] = edges[e+2]
				tris[t+2] = edges[e+1]
			elseif tris[t+1] == edges[e+1] then
				tris[t+3] = edges[e+2]
			elseif tris[t+2] == edges[e+2] then
				tris[t+3] = edges[e+1]
			end
		end
	end

	do
		local i = 0
		while i < (#tris // 4) do
			const t = i * 4
			if tris[t+1] == -1 or tris[t+2] == -1 or tris[t+3] == -1 then
				context.log('warning', 'delaunayHull: Removing dangling face %d [%d, %d, %d].', i, {tris[t+1]}, {tris[t+2]}, {tris[t+3]})
				tris[t+1] = tris[#tris-3]
				tris[t+2] = tris[#tris-2]
				tris[t+3] = tris[#tris-1]
				tris[t+4] = tris[#tris]
				table.remove(tris)
				table.remove(tris)
				table.remove(tris)
				table.remove(tris)
				i -= 1
			end
			i += 1
		end
	end
end

const function polyMinExtent(verts: {vector}, numVerts: number)
	local minDist = math.huge
	for i = 1, numVerts do
		local ni = i % #verts + 1
		const p1 = verts[i]
		const p2 = verts[ni]
		local maxEdgeDist = 0
		for j = 1, numVerts do
			if j == i or j == ni then
				continue
			end
			local d = distancePtSeg2d(verts[j], p1, p2)
			maxEdgeDist = math.max(maxEdgeDist, d)
		end
		minDist = math.min(minDist, maxEdgeDist)
	end
	return math.sqrt(minDist)
end

const function triangulateHull(verts: {vector}, hull: {number}, numHull: number, nin: number, tris: {number})
	local start = 0
	local left = 1
	local right = numHull - 1

	local dmin = math.huge

	for i = 0, numHull-1 do
		if hull[i+1] >= nin then continue end
		const pi = if i-1 >= 0 then i-1 else numHull-1
		const ni = if i+1 < numHull then i+1 else 0
		const pv = verts[hull[pi+1]]
		const cv = verts[hull[i+1]]
		const nv = verts[hull[ni+1]]

		const d = vecDistZX(pv, cv) + vecDistZX(cv, nv) + vecDistZX(nv, pv)
		if d < dmin then
			start = i
			left = ni
			right = pi
			dmin = d
		end
	end

	table.insert(tris, hull[start+1])
	table.insert(tris, hull[left+1])
	table.insert(tris, hull[right+1])
	table.insert(tris, 0)

	while right ~= (if left+1 < numHull then left+1 else 0) do
		local nleft = if left+1 < numHull then left+1 else 0
		local nright = if right-1 >= 0 then right-1 else numHull-1

		const cvleft = verts[hull[left+1]]
		const nvleft = verts[hull[nleft+1]]
		const cvright = verts[hull[right+1]]
		const nvright = verts[hull[nright+1]]
		const dleft = vecDistZX(cvleft, nvleft) + vecDistZX(nvleft, cvright)
		const dright = vecDistZX(cvright, nvright) + vecDistZX(cvleft, nvright)

		if dleft < dright then
			table.insert(tris, hull[left+1])
			table.insert(tris, hull[nleft+1])
			table.insert(tris, hull[right+1])
			table.insert(tris, 0)
			left = nleft
		else
			table.insert(tris, hull[left+1])
			table.insert(tris, hull[nright+1])
			table.insert(tris, hull[right+1])
			table.insert(tris, 0)
			right = nright
		end
	end
end

const function getJitterX(i: number)
	return ((bit32.band((i * 0x8da6b343), 0xffff)) / 65535.0) * 2.0 - 1.0
end

const function getJitterY(i: number)
	return ((bit32.band((i * 0xd8163841), 0xffff)) / 65535.0) * 2.0 - 1.0
end

const function onHull(a: number, b: number, hull: {number}, numHull: number): boolean
	if a > numHull or b > numHull then return false end
	for j = numHull, 1, -1 do
		const i = ((j - 1) % numHull) + 1
		const prev = if i == 1 then numHull else i - 1
		if a == hull[prev] and b == hull[i] then return true end
	end
	return false
end

const function setTriFlags(tris: {number}, hull: {number}, numHull: number)
	for i = 1, #tris, 4 do
		const a = tris[i]
		const b = tris[i + 1]
		const c = tris[i + 2]
		local flags = 0
		flags = bit32.bor(flags, bit32.lshift((onHull(a, b, hull, numHull) and DETAIL_EDGE_BOUNDARY or 0), 0))
		flags = bit32.bor(flags, bit32.lshift((onHull(b, c, hull, numHull) and DETAIL_EDGE_BOUNDARY or 0), 2))
		flags = bit32.bor(flags, bit32.lshift((onHull(c, a, hull, numHull) and DETAIL_EDGE_BOUNDARY or 0), 4))
		tris[i + 3] = flags
	end
end

const SEED_ARRAY_WITH_POLY_CENTER_OFFSET = {
	{0, 0}, {-1, -1}, {0, -1}, {1, -1}, {1, 0}, {1, 1}, {0, 1}, {-1, 1}, {-1, 0}
}

const function seedArrayWithPolyCenter(
	context: Types.BuildContext,
	compactHeightfield: Types.CompactHeightfield,
	poly: {number},
	polyStart: number,
	numPolys: number,
	verts: {vector},
	borderSize: number,
	heightPatch: HeightPatch,
	array: {number}
)
	const offset = SEED_ARRAY_WITH_POLY_CENTER_OFFSET

	local startCellX = 0
	local startCellY = 0
	local startSpanIndex = -1
	local dmin = UNSET_HEIGHT

	for j = 1, numPolys do
		if dmin <= 0 then break end
		for k = 1, 9 do
			if dmin <= 0 then break end
			local a = verts[poly[polyStart + j - 1]] + vector.create(offset[k][1], 0, offset[k][2])
			if a.x < heightPatch.xMin or a.x >= heightPatch.xMin + heightPatch.width or a.z < heightPatch.yMin or a.z >= heightPatch.yMin + heightPatch.height then
				continue
			end
			local c = compactHeightfield.cells[a.x + borderSize + (a.z + borderSize) * compactHeightfield.width + 1]
			for i = c.index, c.index + c.count - 1 do
				if dmin <= 0 then break end
				local s = compactHeightfield.spans[i]
				local d = math.abs(a.y - s.y)
				if d < dmin then
					startCellX = a.x
					startCellY = a.z
					startSpanIndex = i
					dmin = d
				end
			end
		end
	end

	local pcx = 0
	local pcy = 0
	for j = 1, numPolys do
		pcx += verts[poly[polyStart + j - 1]].x
		pcy += verts[poly[polyStart + j - 1]].z
	end
	pcx = math.floor(pcx / numPolys)
	pcy = math.floor(pcy / numPolys)

	table.clear(array)
	table.insert(array, startCellX)
	table.insert(array, startCellY)
	table.insert(array, startSpanIndex)

	local dirs = {0, 1, 2, 3}
	for i = 1, #heightPatch.data do heightPatch.data[i] = 0 end

	local cx, cy, ci = -1, -1, -1
	while true do
		if #array < 3 then
			context.log('warning', 'Walk towards polygon center failed to reach center')
			break
		end
		ci = table.remove(array) :: number
		cy = table.remove(array) :: number
		cx = table.remove(array) :: number
		if cx == pcx and cy == pcy then break end

		local directDir
		if cx == pcx then
			directDir = if pcy > cy then 1 else 3
		else
			directDir = if pcx > cx then 0 else 2
		end

		dirs[directDir+1], dirs[4] = dirs[4], dirs[directDir+1]

		local cs = compactHeightfield.spans[ci]
		for i = 1, 4 do
			local dir = dirs[i]
			if getConnection(cs, dir) == NOT_CONNECTED then continue end
			local newX = cx + getDirOffsetX(dir)
			local newY = cy + getDirOffsetY(dir)
			local hpx = newX - heightPatch.xMin
			local hpy = newY - heightPatch.yMin
			if hpx < 0 or hpx >= heightPatch.width or hpy < 0 or hpy >= heightPatch.height then continue end
			if heightPatch.data[hpx + hpy * heightPatch.width + 1] ~= 0 then continue end
			heightPatch.data[hpx + hpy * heightPatch.width + 1] = 1
			table.insert(array, newX)
			table.insert(array, newY)
			table.insert(array, compactHeightfield.cells[newX + borderSize + (newY + borderSize) * compactHeightfield.width + 1].index + getConnection(cs, dir))
		end
		
		dirs[directDir+1], dirs[4] = dirs[4], dirs[directDir+1]
	end

	table.clear(array)
	table.insert(array, cx + borderSize)
	table.insert(array, cy + borderSize)
	table.insert(array, ci)

	for i = 1, #heightPatch.data do heightPatch.data[i] = UNSET_HEIGHT end
	local csSpan = compactHeightfield.spans[ci]
	heightPatch.data[cx - heightPatch.xMin + (cy - heightPatch.yMin) * heightPatch.width + 1] = csSpan.y
end

const function getHeightData(
	context: Types.BuildContext,
	compactHeightfield: Types.CompactHeightfield,
	poly: {number},
	polyStart: number,
	numPolys: number,
	verts: {vector},
	borderSize: number,
	heightPatch: HeightPatch,
	queue: {number},
	region: number
)
	table.clear(queue)
	
	for index = 1, heightPatch.width * heightPatch.height do
		heightPatch.data[index] = UNSET_HEIGHT
	end
	
	local empty = true
	if region ~= MULTIPLE_REGIONS then
		for hy = 0, heightPatch.height - 1 do
			const y = heightPatch.yMin + hy + borderSize
			for hx = 0, heightPatch.width - 1 do
				const x = heightPatch.xMin + hx + borderSize
				const c = compactHeightfield.cells[x + y * compactHeightfield.width + 1]
				for i = c.index, c.index + c.count - 1 do
					const s = compactHeightfield.spans[i]
					if s.region == region then
						heightPatch.data[hx + hy * heightPatch.width + 1] = s.y
						empty = false
						
						local border = false
						for dir = 0, 3 do
							if getConnection(s, dir) ~= NOT_CONNECTED then
								const ax = x + getDirOffsetX(dir)
								const ay = y + getDirOffsetY(dir)
								const ai = compactHeightfield.cells[ax + ay * compactHeightfield.width + 1].index + getConnection(s, dir)
								const as = compactHeightfield.spans[ai]
								if as.region ~= region then
									border = true
									break
								end
							end
						end
						
						if border then
							table.insert(queue, x)
							table.insert(queue, y)
							table.insert(queue, i)
							break
						end
					end
				end
			end
		end
	end
	
	if empty then
		seedArrayWithPolyCenter(context, compactHeightfield, poly, polyStart, numPolys, verts, borderSize, heightPatch, queue)
	end
	
	local head = 0
	while head * 3 < #queue do
		local cx = queue[head * 3 + 1]
		local cy = queue[head * 3 + 2]
		local ci = queue[head * 3 + 3]
		head += 1
		if head >= RETRACT_SIZE then
			head = 0
			for i = 1, RETRACT_SIZE * 3 do table.remove(queue, 1) end
		end
		local cs = compactHeightfield.spans[ci]
		for dir = 0, 3 do
			if getConnection(cs, dir) == NOT_CONNECTED then
				continue
			end
			local ax = cx + getDirOffsetX(dir)
			local ay = cy + getDirOffsetY(dir)
			local hx = ax - heightPatch.xMin - borderSize
			local hy = ay - heightPatch.yMin - borderSize
			if hx < 0 or hx >= heightPatch.width or hy < 0 or hy >= heightPatch.height then
				continue
			end
			if heightPatch.data[hx + hy * heightPatch.width + 1] ~= UNSET_HEIGHT then
				continue
			end
			local ai = compactHeightfield.cells[ax + ay * compactHeightfield.width + 1].index + getConnection(cs, dir)
			local as = compactHeightfield.spans[ai]
			heightPatch.data[hx + hy * heightPatch.width + 1] = as.y
			table.insert(queue, ax)
			table.insert(queue, ay)
			table.insert(queue, ai)
		end
	end
end

const function buildPolyDetail(
	context: Types.BuildContext,
	inVerts: {vector},
	numInVerts: number,
	sampleDist: number,
	sampleMaxError: number,
	heightSearchRadius: number,
	compactHeightfield: Types.CompactHeightfield,
	heightPatch: HeightPatch,
	outVerts: {vector},
	outTris: {number},
	outEdges: {number},
	outSamples: {number}
): boolean
	local edge = table.create((MAX_VERTS_PER_EDGE + 1)) :: {vector}
	local hull = table.create(MAX_VERTS) :: {number}
	local numHull = 0
	local numVerts = numInVerts
	
	for index = 1, numInVerts do
		outVerts[index] = inVerts[index]
	end
	
	table.clear(outEdges)
	table.clear(outTris)
	
	const cellSize = compactHeightfield.cellSize
	const inverseCellSize = 1.0 / cellSize
	
	const minExtent = polyMinExtent(outVerts, numVerts)
	
	if sampleDist > 0 then
		for i = 1, numInVerts do
			local j = (i - 2) % numInVerts + 1
			local vjStart = j
			local viStart = i
			local swapped = false
			if math.abs(inVerts[vjStart].x - inVerts[viStart].x) < 1e-6 then
				if inVerts[vjStart].z > inVerts[viStart].z then
					local tmp = viStart
					viStart = vjStart
					vjStart = tmp
					swapped = true
				end
			else
				if inVerts[vjStart].x > inVerts[viStart].x then
					local tmp = viStart
					viStart = vjStart
					vjStart = tmp
					swapped = true
				end
			end
			
			local vj = inVerts[vjStart]
			local vi = inVerts[viStart]
			local dv = vi - vj

			local d = math.sqrt(dv.x * dv.x + dv.z * dv.z)
			local nn = 1 + math.floor(d / sampleDist)
			if nn >= MAX_VERTS_PER_EDGE then
				nn = MAX_VERTS_PER_EDGE - 1
			end
			if numVerts + nn >= MAX_VERTS then
				nn = MAX_VERTS - 1 - numVerts
			end
			for k = 0, nn do
				const u = k / nn
				local ev = vj + dv * u
				ev = vector.create(
					ev.x,
					getHeight(
						ev,
						cellSize,
						inverseCellSize,
						compactHeightfield.cellHeight,
						heightSearchRadius,
						heightPatch
					) * compactHeightfield.cellHeight,
					ev.z
				)
				edge[k+1] = ev
			end
			
			const idx = table.create(MAX_VERTS_PER_EDGE, 0)
			idx[1] = 0
			idx[2] = nn
			local nidx = 2
			
			do
				local k = 0
				while k < nidx - 1 do
					const a = idx[k+1]
					const b = idx[k+2]
					
					local maxd = 0
					local maxi = -1
					for m = a + 1, b - 1 do
						const pt = edge[m+1]
						const va = edge[a+1]
						const vb = edge[b+1]
						const dev = distancePtSeg(pt, va, vb)
						if dev > maxd then
							maxd = dev
							maxi = m
						end
					end
					
					if maxi ~= -1 and maxd > sampleMaxError * sampleMaxError then
						table.insert(idx, k+2, maxi)
						nidx += 1
					else
						k += 1
					end
				end
			end
			
			numHull += 1
			hull[numHull] = j
			
			if swapped then
				for k = nidx - 2, 1, -1 do
					numVerts += 1
					outVerts[numVerts] = edge[idx[k+1]+1]
					numHull += 1
					hull[numHull] = numVerts
				end
			else
				for k = 1, nidx - 2, 1 do
					numVerts += 1
					outVerts[numVerts] = edge[idx[k+1]+1]
					numHull += 1
					hull[numHull] = numVerts
				end
			end
		end
	end

	if minExtent < sampleDist * 2 then
		triangulateHull(outVerts, hull, numHull, numInVerts, outTris)
		setTriFlags(outTris, hull, numHull)
		return true
	end
	
	triangulateHull(outVerts, hull, numHull, numInVerts, outTris)
	if #outTris == 0 then
		context.log('warning', 'buildPolyDetail: Could not triangulate polygon (%d verts).', numVerts)
		return true
	end

	if sampleDist > 0 then
		local bmin = inVerts[1]
		local bmax = inVerts[1]
		for i = 2, numInVerts do
			bmin = vector.min(bmin, inVerts[i])
			bmax = vector.max(bmax, inVerts[i])
		end
		const x0 = math.floor(bmin.x / sampleDist)
		const x1 = math.ceil(bmax.x / sampleDist)
		const z0 = math.floor(bmin.z / sampleDist)
		const z1 = math.ceil(bmax.z / sampleDist)
		table.clear(outSamples)

		for z = z0, z1-1 do
			for x = x0, x1-1 do
				const pt = vector.create(x * sampleDist, (bmax.y + bmin.y) * 0.5, z * sampleDist)
				if distanceToPoly(inVerts, numInVerts, pt) > -sampleDist / 2 then
					continue
				end
				table.insert(outSamples, x)
				table.insert(outSamples,
					getHeight(
						pt,
						cellSize,
						inverseCellSize,
						compactHeightfield.cellHeight,
						heightSearchRadius,
						heightPatch
					)
				)
				table.insert(outSamples, z)
				table.insert(outSamples, 0)
			end
		end

		const numSamples = #outSamples // 4
		for iter = 1, numSamples do
			if numVerts > MAX_VERTS then
				break
			end

			local bestPoint = vector.zero
			local bestDistance = 0
			local bestIndex = -1

			for i = 0, numSamples-1 do
				const sampleBase = i * 4
				if outSamples[sampleBase+4] ~= 0 then
					continue
				end
				const point = vector.create(
					outSamples[sampleBase+1] * sampleDist + getJitterX(i) * cellSize * 0.1,
					outSamples[sampleBase+2] * compactHeightfield.cellHeight,
					outSamples[sampleBase+3] * sampleDist + getJitterY(i) * cellSize * 0.1
				)
				const distance = distanceToTriMesh(point, outVerts, outTris, #outTris // 4)
				if distance < 0 then
					continue
				end
				if distance > bestDistance then
					bestDistance = distance
					bestIndex = i
					bestPoint = point
				end
			end

			if bestDistance <= sampleMaxError or bestIndex == -1 then
				break
			end

			outSamples[bestIndex * 4 + 4] = 1
			numVerts += 1
			outVerts[numVerts] = bestPoint

			table.clear(outEdges)
			table.clear(outTris)
			delaunayHull(context, outVerts, numVerts, hull, numHull, outTris, outEdges)
		end
	end

	const numTris = #outTris // 4
	if #outTris > MAX_TRIS then
		for i = numTris * 4, MAX_TRIS * 4 + 1, -1 do
			outTris[i] = nil
		end
		context.log('error', 'buildPolyMeshDetail: Shrinking triangle count from %d to max %d.', numTris, MAX_TRIS)
	end

	setTriFlags(outTris, hull, numHull)
	return true
end

function MeshDetail.buildPolyMeshDetail(
	context: Types.BuildContext,
	polyMesh: Types.PolyMesh,
	compactHeightfield: Types.CompactHeightfield,
	sampleDist: number,
	sampleMaxError: number
): Types.PolyMeshDetail
	context.startTimer('buildPolyMeshDetail')
	const polyMeshDetail: Types.PolyMeshDetail = {
		meshes = {},
		vertices = {},
		triangles = {},
		numMeshes = 0,
		numVertices = 0,
		numTriangles = 0
	}
	if polyMesh.numVertices == 0 or polyMesh.numPolys == 0 then
		context.stopTimer('buildPolyMeshDetail')
		return polyMeshDetail
	end
	
	const maxVertsPerPoly = polyMesh.maxVerticesPerPoly
	const cellSize = polyMesh.cellSize
	const cellHeight = polyMesh.cellHeight
	const origin = polyMesh.boundsMin
	const borderSize = polyMesh.borderSize
	const heightSearchRadius = math.max(1, math.ceil(polyMesh.maxEdgeError))
	
	const heightPatch: HeightPatch = {
		data = {},
		xMin = 0,
		yMin = 0,
		width = 0,
		height = 0
	}
	
	local maxhw = 0
	local maxhh = 0
	
	const bounds: {number} = {}
	const poly: {vector} = {}
	
	for i = 0, polyMesh.numPolys-1 do
		const p = i * maxVertsPerPoly * 2
		local xmin = compactHeightfield.width
		local xmax = 0
		local ymin = compactHeightfield.height
		local ymax = 0
		for j = 0, maxVertsPerPoly-1 do
			if polyMesh.polys[p + j + 1] == MESH_NULL_INDEX then
				break
			end
			const v = polyMesh.vertices[polyMesh.polys[p + j + 1]]
			xmin = math.min(xmin, v.x)
			xmax = math.max(xmax, v.x)
			ymin = math.min(ymin, v.z)
			ymax = math.max(ymax, v.z)
		end
		
		bounds[i * 4 + 1] = math.max(0, xmin - 1)
		bounds[i * 4 + 2] = math.min(compactHeightfield.width, xmax + 1)
		bounds[i * 4 + 3] = math.max(0, ymin - 1)
		bounds[i * 4 + 4] = math.min(compactHeightfield.height, ymax + 1)
		
		if bounds[i * 4 + 1] >= bounds[i * 4 + 2] or bounds[i * 4 + 3] >= bounds[i * 4 + 4] then
			continue
		end

		maxhw = math.max(maxhw, bounds[i * 4 + 2] - bounds[i * 4 + 1])
		maxhh = math.max(maxhh, bounds[i * 4 + 4] - bounds[i * 4 + 3])
	end
	
	heightPatch.data = table.create(maxhw * maxhh) :: {number}
	
	polyMeshDetail.meshes = table.create(polyMesh.numPolys * 4) :: {number}
	polyMeshDetail.numMeshes = polyMesh.numPolys
	
	for i = 0, polyMesh.numPolys-1 do
		table.clear(poly)
		const p = i * maxVertsPerPoly * 2		
		const edges: {number} = {}
		const tris: {number} = {}
		const arr: {number} = {}
		const samples: {number} = {}
		const verts: {vector} = {}
		
		local numPoly = 0 
		for j = 0, maxVertsPerPoly-1 do
			if polyMesh.polys[p + j + 1] == MESH_NULL_INDEX then
				break
			end
			const v = polyMesh.vertices[polyMesh.polys[p + j + 1]]
			poly[j + 1] = v * vector.create(cellSize, cellHeight, cellSize)
			numPoly += 1
		end
		
		heightPatch.xMin = bounds[i * 4 + 1]
		heightPatch.yMin = bounds[i * 4 + 3]
		heightPatch.width = bounds[i * 4 + 2] - bounds[i * 4 + 1]
		heightPatch.height = bounds[i * 4 + 4] - bounds[i * 4 + 3]
		
		getHeightData(
			context,
			compactHeightfield,
			polyMesh.polys,
			p+1,
			numPoly,
			polyMesh.vertices,
			borderSize,
			heightPatch,
			arr,
			polyMesh.regions[i+1]
		)
		
		if not buildPolyDetail(
				context,
				poly,
				numPoly,
				sampleDist,
				sampleMaxError,
				heightSearchRadius,
				compactHeightfield,
				heightPatch,
				verts,
				tris,
				edges,
				samples
			)
		then
			context.log('error', 'buildPolyMeshDetail: Failed to build detail mesh for poly %d.', i)
			continue
		end

		for index, vert in verts do
			verts[index] += origin + vector.create(0, compactHeightfield.cellHeight, 0)
		end
		
		for index = 1, numPoly do
			poly[index] += origin
		end
		
		const numTris = #tris // 4
		
		polyMeshDetail.meshes[i * 4 + 1] = polyMeshDetail.numVertices + 1
		polyMeshDetail.meshes[i * 4 + 2] = #verts
		polyMeshDetail.meshes[i * 4 + 3] = polyMeshDetail.numTriangles + 1
		polyMeshDetail.meshes[i * 4 + 4] = numTris
		
		for _, vert in verts do
			table.insert(polyMeshDetail.vertices, vert)
			polyMeshDetail.numVertices += 1
		end
		
		for index = 1, #tris, 4 do
			table.insert(polyMeshDetail.triangles, tris[index])
			table.insert(polyMeshDetail.triangles, tris[index+1])
			table.insert(polyMeshDetail.triangles, tris[index+2])
			table.insert(polyMeshDetail.triangles, tris[index+3])
			polyMeshDetail.numTriangles += 1
		end
	end
	
	context.stopTimer('buildPolyMeshDetail')
	return polyMeshDetail
end

function MeshDetail.mergePolyMeshDetails(
	context: Types.BuildContext,
	meshes: {Types.PolyMeshDetail}
): Types.PolyMeshDetail
	-- TODO
	error('not implemented')
end

return table.freeze(MeshDetail)