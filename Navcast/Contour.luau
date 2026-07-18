--!strict
--!native
--!optimize 2
const Types = require('./Types')
const Common = require('./Common')
const BORDER_REGION, NOT_CONNECTED, BORDER_VERTEX, AREA_BORDER =
	Common.BORDER_REGION, Common.NOT_CONNECTED, Common.BORDER_VERTEX, Common.AREA_BORDER
const CONTOUR_REGION_MASK = Common.CONTOUR_REGION_MASK
const getConnection, getDirOffsetX, getDirOffsetY =
	Common.getConnection, Common.getDirOffsetX, Common.getDirOffsetY
const CONTOUR_TESS_WALL_EDGES, CONTOUR_TESS_AREA_EDGES =
	Common.CONTOUR_TESS_WALL_EDGES, Common.CONTOUR_TESS_AREA_EDGES

const Contour = {}

const function distancePtSeg(x: number, z: number, px: number, pz: number, qx: number, qz: number)
	local pqx = qx - px
	local pqz = qz - pz
	local dx = x - px
	local dz = z - pz
	local d = pqx * pqx + pqz * pqz
	local t = pqx*dx + pqz * dz
	if d > 0 then
		t /= d
	end
	if t < 0 then
		t = 0
	elseif t > 1 then
		t = 1
	end
	dx = px + t*pqx - x
	dz = pz + t*pqz - z
	return dx*dx + dz*dz
end

const function removeDegenerateSegments(contour: Types.Contour)
	const vertices = contour.vertices
	const connections = contour.connections
	local i = 1
	while i <= #vertices do
		const ni = if i < #vertices then i + 1 else 1
		const a, b = vertices[i], vertices[ni]
		if a.x == b.x and a.z == b.z then
			table.remove(vertices, i)
			table.remove(connections, i)
		else
			i += 1
		end
	end
end

const function area2(a: vector, b: vector, c: vector)
	return (b.x - a.x) * (c.z - a.z) - (c.x - a.x) * (b.z - a.z)
end

const function prevIndex(i: number, n: number)
	return if i > 1 then i - 1 else n
end

const function nextIndex(i: number, n: number)
	return if i < n then i + 1 else 1
end

const function left(a: vector, b: vector, c: vector): boolean
	return area2(a, b, c) < 0
end

const function leftOn(a: vector, b: vector, c: vector): boolean
	return area2(a, b, c) <= 0
end

const function vecEqualsXZ(vec0: vector, vec1: vector): boolean
	return vec0.x == vec1.x and vec0.z == vec1.z
end

const function collinear(a: vector, b: vector, c: vector): boolean
	return area2(a, b, c) == 0
end

const function xorb(x: boolean, y: boolean): boolean
	return (not x) ~= (not y)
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

const function intersectSegContour(d0: vector, d1: vector, i: number, numVertices: number, vertices: {vector})
	for k = 1, numVertices do
		const k1 = nextIndex(k, numVertices)
		if i == k or i == k1 then
			continue
		end
		
		const p0 = vertices[k]
		const p1 = vertices[k1]
		
		if vecEqualsXZ(d0, p0) or vecEqualsXZ(d1, p0) or vecEqualsXZ(d0, p1) or vecEqualsXZ(d1, p1) then
			continue
		end
		
		if intersect(d0, d1, p0, p1) then
			return true
		end
	end
	return false
end

const function inCone(i: number, numVertices: number, vertices: {vector}, pj: vector)
	const nextVertexIndex = nextIndex(i, numVertices)
	const prevVertexIndex = prevIndex(i, numVertices)
	
	const pi = vector.create(vertices[i].x, 0, vertices[i].z)
	const pi1 = vector.create(vertices[nextVertexIndex].x, 0, vertices[nextVertexIndex].z)
	const pin1 = vector.create(vertices[prevVertexIndex].x, 0, vertices[prevVertexIndex].z)
	
	if leftOn(pin1, pi, pi1) then
		return left(pi, pj, pin1) and left(pj, pi, pi1)
	end
	
	return not (leftOn(pi, pj, pi1) and leftOn(pj, pi, pin1))
end

const function calcAreaOfPolygon2D(vertices: {vector}): number
	local area = 0
	local j = #vertices
	for i = 1, #vertices do
		area += vertices[i].x * vertices[j].z - vertices[j].x * vertices[i].z
		j = i
	end
	return area
end

const function findLeftMostVertex(contour: Types.Contour): (vector, number)
	local min = contour.vertices[1]
	local leftmost = 1
	for index, vertex in contour.vertices do
		if vertex.x < min.x or (vertex.x == min.x and vertex.z < min.z) then
			min = vertex
			leftmost = index
		end
	end
	return min, leftmost
end

const function mergeContours(ca: Types.Contour, cb: Types.Contour, ia: number, ib: number)
	const maxVerts = #ca.vertices + #cb.vertices + 2
	const vertices = table.create(maxVerts, vector.zero)
	const connections = table.create(maxVerts, -1)

	local numVerts = 0
	
	for i = 1, #ca.vertices+1 do
		const srcIndex = (((ia - 1) + (i - 1)) % #ca.vertices) + 1
		numVerts += 1
		vertices[numVerts] = ca.vertices[srcIndex]
		connections[numVerts] = ca.connections[srcIndex]
	end
	
	for i = 1, #cb.vertices+1 do
		const srcIndex = (((ib - 1) + (i - 1)) % #cb.vertices) + 1
		numVerts += 1
		vertices[numVerts] = cb.vertices[srcIndex]
		connections[numVerts] = cb.connections[srcIndex]
	end
	
	ca.vertices = vertices
	ca.connections = connections
	for index = maxVerts, numVerts + 1, -1 do
		vertices[index] = nil
		connections[index] = nil
	end
	table.clear(cb.vertices)
	table.clear(cb.connections)
end

const function compareHoles(a: Types.ContourHole, b: Types.ContourHole): boolean
	if a.minX == b.minX then
		if a.minZ < b.minZ then
			return true
		end
		if a.minZ > b.minZ then
			return false
		end
	else
		if a.minX < b.minX then
			return true
		end
		if a.minX > b.minX then
			return false
		end
	end
	return false
end

const function mergeRegionHoles(context: Types.BuildContext, region: Types.ContourRegion)
	for _, hole in region.holes do
		const min, minIndex = findLeftMostVertex(hole.contour)
		hole.minX, hole.minZ, hole.leftmost = min.x, min.z, minIndex
	end
	
	table.sort(region.holes, compareHoles)
	
	local maxVerts = #region.outline.vertices
	for _, hole in region.holes do
		maxVerts += #hole.contour.vertices
	end
	
	-- x = vertex index, y = distance
	const diags: {vector} = table.create(maxVerts, vector.create(-1, 0, 0))
	const outline = region.outline
	
	for holeIndex = 1, #region.holes do
		const hole = region.holes[holeIndex]
		const holeContour = hole.contour
		local index = -1
		local bestVertex = hole.leftmost
		for iter = 1, #holeContour.vertices do
			local numDiagonals = 0
			const corner = vector.create(holeContour.vertices[bestVertex].x, 0, holeContour.vertices[bestVertex].z)
			for j = 1, #outline.vertices do
				if inCone(j, #outline.vertices, outline.vertices, corner) then
					const d = outline.vertices[j] - corner
					numDiagonals += 1
					diags[numDiagonals] = vector.create(j, d.x*d.x + d.z*d.z, 0)
				end
			end
			
			if numDiagonals > 1 then
				for a = 1, numDiagonals-1 do
					for b = a+1, numDiagonals do
						if diags[a].y > diags[b].y then
							diags[a], diags[b] = diags[b], diags[a]
						end
					end
				end
			end
			
			index = -1
			for j = 1, numDiagonals do
				const pt = outline.vertices[diags[j].x]
				local intersects = intersectSegContour(pt, corner, diags[j].x, #outline.vertices, outline.vertices)
				if not intersects then
					for otherHoleIndex = holeIndex, #region.holes do
						const otherHole = region.holes[otherHoleIndex]
						intersects = intersects or intersectSegContour(pt, corner, -1, #otherHole.contour.vertices, otherHole.contour.vertices)
						if intersects then
							break
						end
					end
				end
				if not intersects then
					index = diags[j].x
					break
				end
			end
			
			if index ~= -1 then
				break
			end
			
			bestVertex = (bestVertex % #holeContour.vertices) + 1
		end
		
		if index == -1 then
			context.log('warning', `mergeRegionHoles: Failed to find merge points for %s and %s.`, tostring(region.outline), tostring(hole))
			continue
		end

		mergeContours(region.outline, holeContour, index, bestVertex)
	end
end

const function getCornerHeight(compactHeightfield: Types.CompactHeightfield, x: number, y: number, index: number, direction: number): (number, boolean)
	const spans = compactHeightfield.spans
	const cells = compactHeightfield.cells
	const areas = compactHeightfield.areas
	const width = compactHeightfield.width
	const span = spans[index]
	const nextDirection = bit32.band(direction+1, 3)
	local cornerHeight = span.y
	local isBorderVertex = false
	
	local regs = {0, 0, 0, 0}
	regs[1] = bit32.bor(span.region, bit32.lshift(areas[index], 16))
	
	if getConnection(span, direction) ~= NOT_CONNECTED then
		const ax = x + getDirOffsetX(direction)
		const ay = y + getDirOffsetY(direction)
		const ai = cells[ax + ay * width + 1].index + getConnection(span, direction)
		const as = spans[ai]
		cornerHeight = math.max(cornerHeight, as.y)
		regs[2] = bit32.bor(as.region, bit32.lshift(areas[ai], 16))
		if getConnection(as, nextDirection) ~= NOT_CONNECTED then
			const ax2 = ax + getDirOffsetX(nextDirection)
			const ay2 = ay + getDirOffsetY(nextDirection)
			const ai2 = cells[ax2 + ay2 * width + 1].index + getConnection(as, nextDirection)
			const as2 = spans[ai2]
			cornerHeight = math.max(cornerHeight, as2.y)
			regs[3] = bit32.bor(as2.region, bit32.lshift(areas[ai2], 16))
		end
	end
	if getConnection(span, nextDirection) ~= NOT_CONNECTED then
		const ax = x + getDirOffsetX(nextDirection)
		const ay = y + getDirOffsetY(nextDirection)
		const ai = cells[ax + ay * width + 1].index + getConnection(span, nextDirection)
		const as = spans[ai]
		cornerHeight = math.max(cornerHeight, as.y)
		regs[4] = bit32.bor(as.region, bit32.lshift(areas[ai], 16))
		if getConnection(as, direction) ~= NOT_CONNECTED then
			const ax2 = ax + getDirOffsetX(direction)
			const ay2 = ay + getDirOffsetY(direction)
			const ai2 = cells[ax2 + ay2 * width + 1].index + getConnection(as, direction)
			const as2 = spans[ai2]
			cornerHeight = math.max(cornerHeight, as2.y)
			regs[3] = bit32.bor(as2.region, bit32.lshift(areas[ai2], 16))
		end
	end
	for i = 0, 3 do
		const a = i+1
		const b = bit32.band(i+1, 3)+1
		const c = bit32.band(i+2, 3)+1
		const d = bit32.band(i+3, 3)+1
		const twoSameExts = bit32.band(bit32.band(regs[a], regs[b]), BORDER_REGION) ~= 0 and regs[a] == regs[b]
		const twoInts = bit32.band(bit32.bor(regs[c], regs[d]), BORDER_REGION) == 0
		const intsSameArea = bit32.rshift(regs[c], 16) == bit32.rshift(regs[d], 16)
		const noZeros = regs[a] ~= 0 and regs[b] ~= 0 and regs[c] ~= 0 and regs[d] ~= 0
		if twoSameExts and twoInts and intsSameArea and noZeros then
			isBorderVertex = true
			break
		end
	end
	return cornerHeight, isBorderVertex
end

const function walkContour(compactHeightfield: Types.CompactHeightfield, x: number, z: number, index: number, flags: {number}): Types.Contour
	local dir = 0
	while bit32.band(flags[index], bit32.lshift(1, dir)) == 0 do
		dir += 1
	end

	local contour: Types.Contour = {
		vertices = {},
		connections = {},
		rawVertices = {},
		rawConnections = {},
		region = 0,
		area = 0
	}

	const width = compactHeightfield.width
	const cells = compactHeightfield.cells
	const spans = compactHeightfield.spans
	const areas = compactHeightfield.areas
	
	const vertices = contour.rawVertices
	const connections = contour.rawConnections
	const startDir = dir
	const startIndex = index
	
	local area = areas[index]
	for _ = 1, 40000 do
		if bit32.btest(flags[index], bit32.lshift(1, dir)) then
			local isAreaBorder = false
			local px = x
			local py, isBorderVertex = getCornerHeight(compactHeightfield, x, z, index, dir)
			local pz = z
			if dir == 0 then
				pz += 1
			elseif dir == 1 then
				px += 1
				pz += 1
			elseif dir == 2 then
				px += 1
			end
			local r = 0
			local span = spans[index]
			if getConnection(span, dir) ~= NOT_CONNECTED then
				const ax = x + getDirOffsetX(dir)
				const az = z + getDirOffsetY(dir)
				const ai = cells[ax + az * width + 1].index + getConnection(span, dir)
				r = spans[ai].region
				if area ~= areas[ai] then
					isAreaBorder = true
				end
			end
			if isBorderVertex then
				r = bit32.bor(r, BORDER_VERTEX)
			end
			if isAreaBorder then
				r = bit32.bor(r, AREA_BORDER)
			end
			table.insert(vertices, vector.create(px, py, pz))
			table.insert(connections, r)
			flags[index] = bit32.band(flags[index], bit32.bnot(bit32.lshift(1, dir)))
			dir = bit32.band(dir+1, 3)
		else
			local ni = -1
			local nx = x + getDirOffsetX(dir)
			local nz = z + getDirOffsetY(dir)
			local span = spans[index]
			if getConnection(span, dir) ~= NOT_CONNECTED then
				local nc = cells[nx + nz * width + 1]
				ni = nc.index + getConnection(span, dir)
			end
			if ni == -1 then
				break
			end
			x = nx
			z = nz
			index = ni
			dir = bit32.band(dir+3, 3)
		end
		if startIndex == index and startDir == dir then
			break
		end
	end
	
	return contour
end

const function simplifyContour(contour: Types.Contour, maxError: number, maxEdgeLen: number, buildFlags: number)
	local hasConnections = false
	
	const rawVertices = contour.rawVertices
	const rawConnections = contour.rawConnections
	
	const simplifiedVertices = contour.vertices
	const simplifiedConnections = contour.connections
	
	for _, region in rawConnections do
		if bit32.btest(region, CONTOUR_REGION_MASK) then
			hasConnections = true
			break
		end
	end
	
	if hasConnections then
		for index, point in rawVertices do
			const nextIndex = (index % #rawVertices) + 1
			const differentRegions = bit32.band(rawConnections[nextIndex], CONTOUR_REGION_MASK) ~= bit32.band(rawConnections[index], CONTOUR_REGION_MASK)
			const areaBorders = bit32.band(rawConnections[nextIndex], AREA_BORDER) ~= bit32.band(rawConnections[index], AREA_BORDER)
			if differentRegions or areaBorders then
				table.insert(simplifiedVertices, point)
				table.insert(simplifiedConnections, index)
			end
		end
	end
	
	if #simplifiedVertices == 0 then
		local lowerLeft = rawVertices[1]
		local lowerLeftIndex = 1
		local upperRight = rawVertices[1]
		local upperRightIndex = 1
		
		for index, point in rawVertices do
			if point.x < lowerLeft.x or (point.x == lowerLeft.x and point.z < lowerLeft.z) then
				lowerLeft = point
				lowerLeftIndex = index
			end
			if point.x > upperRight.x or (point.x == upperRight.x and point.z > upperRight.z) then
				upperRight = point
				upperRightIndex = index
			end
		end
		table.insert(simplifiedVertices, lowerLeft)
		table.insert(simplifiedConnections, lowerLeftIndex)
		table.insert(simplifiedVertices, upperRight)
		table.insert(simplifiedConnections, upperRightIndex)
	end
	
	local index = 1
	while index <= #simplifiedVertices do
		local nextIndex = index % #simplifiedVertices + 1
		local a = simplifiedVertices[index]
		local ai = simplifiedConnections[index]
		local b = simplifiedVertices[nextIndex]
		local bi = simplifiedConnections[nextIndex]
		local maxd = 0
		local maxi = -1
		local ci: number
		local cinc: number
		local endi: number
		
		if b.x > a.x or (b.x == a.x and b.z > a.z) then
			cinc = 1
			ci = (ai + cinc - 1) % #rawVertices + 1
			endi = bi
		else
			cinc = -1
			ci = (bi + cinc - 1) % #rawVertices + 1
			endi = ai
			a, b = b, a
		end
		
		if bit32.band(rawConnections[ci], CONTOUR_REGION_MASK) == 0 or bit32.btest(rawConnections[ci], AREA_BORDER) then
			while ci ~= endi do
				local d = distancePtSeg(rawVertices[ci].x, rawVertices[ci].z, a.x, a.z, b.x, b.z)
				if d > maxd then
					maxd = d
					maxi = ci
				end
				ci = (ci + cinc - 1) % #rawVertices + 1
			end
		end
		
		if maxi ~= -1 and maxd > (maxError*maxError) then
			table.insert(simplifiedVertices, index+1, rawVertices[maxi])
			table.insert(simplifiedConnections, index+1, maxi)
		else
			index += 1
		end
	end
	
	if maxEdgeLen > 0 and bit32.btest(buildFlags, bit32.bor(CONTOUR_TESS_WALL_EDGES, CONTOUR_TESS_AREA_EDGES)) then
		local i = 1
		while i <= #simplifiedVertices do
			local a = simplifiedVertices[i]
			local ai = simplifiedConnections[i]
			
			local ii = i % #simplifiedVertices + 1
			local b = simplifiedVertices[ii]
			local bi = simplifiedConnections[ii]
			
			local maxi = -1
			local ci = ai % #rawVertices
			
			local tess = false
			
			if bit32.btest(buildFlags, CONTOUR_TESS_WALL_EDGES) and bit32.band(rawConnections[ci+1], CONTOUR_REGION_MASK) == 0 then
				tess = true
			end
			if bit32.btest(buildFlags, CONTOUR_TESS_AREA_EDGES) and bit32.band(rawConnections[ci+1], AREA_BORDER) ~= 0 then
				tess = true
			end
			if tess then
				local d = b - a
				if d.x*d.x + d.z*d.z > maxEdgeLen*maxEdgeLen then
					local n = if bi < ai then bi + #rawVertices - ai else bi - ai
					if n > 1 then
						if b.x > a.x or (b.x == a.x and b.z > a.z) then
							maxi = ((ai - 1 + n // 2) % #rawVertices) + 1
						else
							maxi = ((ai - 1 + (n + 1) // 2) % #rawVertices) + 1
						end
					end
				end
			end
			if maxi ~= -1 then
				table.insert(simplifiedVertices, i+1, rawVertices[maxi])
				table.insert(simplifiedConnections, i+1, maxi)
			else
				i += 1
			end
		end
	end
	
	for i = 1, #simplifiedConnections do
		local ai = simplifiedConnections[i] % #rawVertices + 1
		local bi = simplifiedConnections[i]
		simplifiedConnections[i] = bit32.bor(
			bit32.band(
				rawConnections[ai],
				bit32.bor(
					CONTOUR_REGION_MASK,
					AREA_BORDER
				)
			),
			bit32.band(
				rawConnections[bi],
				BORDER_VERTEX
			)
		)
	end
end

function Contour.buildContours(context: Types.BuildContext, compactHeightfield: Types.CompactHeightfield, maxError: number, maxEdgeLen: number, buildFlags: number?): Types.ContourSet
	context.startTimer('buildContours')
	const height = compactHeightfield.height
	const width = compactHeightfield.width
	const borderSize = compactHeightfield.borderSize
	const cells = compactHeightfield.cells
	const spans = compactHeightfield.spans
	const areas = compactHeightfield.areas
	
	const contourSet: Types.ContourSet = {
		boundsMin = compactHeightfield.boundsMin,
		boundsMax = compactHeightfield.boundsMax,
		cellSize = compactHeightfield.cellSize,
		cellHeight = compactHeightfield.cellHeight,
		width = compactHeightfield.width - borderSize * 2,
		height = compactHeightfield.height - borderSize * 2,
		borderSize = borderSize,
		maxError = maxError,
		contours = table.create(math.max(8, compactHeightfield.maxRegions)) :: {Types.Contour}
	}
	
	if borderSize > 0 then
		const pad = borderSize * compactHeightfield.cellSize
		contourSet.boundsMin += vector.create(pad, 0, pad)
		contourSet.boundsMax -= vector.create(pad, 0, pad)
	end
	
	const flags = table.create(#spans, 0)
	
	for z = 0, height-1 do
		for x = 0, width-1 do
			local cell = cells[x + z * width + 1]
			if not cell then
				continue
			end
			for index = cell.index, cell.index + cell.count - 1 do
				local res = 0
				local span = spans[index]
				if span.region == 0 or bit32.btest(span.region, BORDER_REGION) then
					continue
				end
				for dir = 0, 3 do
					local region = 0
					if getConnection(span, dir) ~= NOT_CONNECTED then
						local ax = x + getDirOffsetX(dir)
						local ay = z + getDirOffsetY(dir)
						local ai = cells[ax + ay * width + 1].index + getConnection(span, dir)
						region = spans[ai].region
					end
					if region == spans[index].region then
						res = bit32.bor(res, bit32.lshift(1, dir))
					end
				end
				flags[index] = bit32.bxor(res, 0xf)
			end
		end
	end
	
	for z = 0, height-1 do
		for x = 0, width-1 do
			local cell = cells[x + z * width + 1]
			if not cell then
				continue
			end
			for index = cell.index, cell.index + cell.count - 1 do
				if flags[index] == 0 or flags[index] == 0xf then
					flags[index] = 0
					continue
				end
				local region = spans[index].region
				if region == 0 or bit32.btest(region, BORDER_REGION) then
					continue
				end
				local area = areas[index]
				context.startTimer('walkContour')
				local contour = walkContour(compactHeightfield, x, z, index, flags)
				context.stopTimer('walkContour')

				context.startTimer('simplifyContour')
				simplifyContour(contour, maxError, maxEdgeLen, buildFlags or 0)
				removeDegenerateSegments(contour)
				context.stopTimer('simplifyContour')
				
				if #contour.vertices >= 3 then
					if borderSize > 0 then
						local pad = vector.create(borderSize, 0, borderSize)
						for i, vert in contour.vertices do
							contour.vertices[i] -= pad
						end
						for i, vert in contour.rawVertices do
							contour.rawVertices[i] -= pad
						end
					end
					contour.region = region
					contour.area = area
					table.insert(contourSet.contours, contour)
				end
			end
		end
	end
	
	if #contourSet.contours > 0 then
		const winding = table.create(#contourSet.contours, 0)
		local numHoles = 0
		for index, contour in contourSet.contours do
			winding[index] = if calcAreaOfPolygon2D(contour.vertices) < 0 then -1 else 1
			if winding[index] < 0 then
				numHoles += 1
			end
		end
		
		if numHoles > 0 then
			const numRegions = compactHeightfield.maxRegions + 1
			const regions: {Types.ContourRegion} = table.create(numRegions) :: any
			for i = 1, numRegions do
				regions[i] = {
					outline = nil :: any,
					holes = {}
				}
			end
			
			const holes: {Types.ContourHole} = table.create(#contourSet.contours) :: any
			for index, contour in contourSet.contours do
				holes[index] = {
					contour = contour,
					minX = 0,
					minZ = 0,
					leftmost = 0
				}
			end
			
			for index, contour in contourSet.contours do
				const region = regions[contour.region+1]
				if winding[index] > 0 then
					if region.outline then
						context.log('error', 'buildContours: Multiple outlines for region %d.', contour.region)
					end
					region.outline = contour
				else
					table.insert(region.holes, holes[index])
				end
			end
			
			for index = 1, numRegions do
				const region = regions[index]
				if #region.holes == 0 then
					continue
				end
				
				if region.outline then
					mergeRegionHoles(context, region)
				else
					context.log('error', `buildContours: Bad outline for region %d, contour simplification is likely too aggressive.`, index)
				end
			end
		end
	end
	
	context.stopTimer('buildContours')
	return contourSet
end

return table.freeze(Contour)