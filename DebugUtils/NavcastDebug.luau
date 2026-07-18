--!strict
const Types = require('./Types')
const Navcast = require('../Navcast')

const MESH_NULL_INDEX = Navcast.MESH_NULL_INDEX
const EXTERNAL_LINK_FLAG = Navcast.EXTERNAL_LINK_FLAG
const WALKABLE_AREA = Navcast.WALKABLE_AREA
const NULL_AREA = Navcast.NULL_AREA
const BORDER_VERTEX = Navcast.BORDER_VERTEX

const NavcastDebug = {}

type u32 = number
type u8 = number

const function getRGBA(color: Types.Color): (u8, u8, u8, u8)
	const r = bit32.band(color, 0xff)
	const g = bit32.band(bit32.rshift(color, 8), 0xff)
	const b = bit32.band(bit32.rshift(color, 16), 0xff)
	const a = bit32.band(bit32.rshift(color, 24), 0xff)
	return r, g, b, a
end

const function Color(r: u8, g: u8, b: u8, a: u8?): Types.Color
	a = if a == nil then 255 else a
	return bit32.bor(r, bit32.lshift(g, 8), bit32.lshift(b, 16), bit32.lshift(a, 24))
end

const function colorMult(color: Types.Color, d: number): Types.Color
	const r, g, b, a = getRGBA(color)
	return Color(r * d, g * d, b * d, a)
end

const function colorLerp(color0: Types.Color, color1: Types.Color, alpha: number): Types.Color
	const r0, g0, b0, a0 = getRGBA(color0)
	const r1, g1, b1, a1 = getRGBA(color1)
	return Color(
		math.lerp(r0, r1, alpha),
		math.lerp(g0, g1, alpha),
		math.lerp(b0, b1, alpha),
		math.lerp(a0, a1, alpha)
	)
end

const function colorAlpha(color: Types.Color, alpha: u8): Types.Color
	const r, g, b = getRGBA(color)
	return Color(r, g, b, alpha)
end

const function colorDarken(color: Types.Color): Types.Color
	return bit32.bor(bit32.band(bit32.rshift(color, 1), 0x007f7f7f), bit32.band(color, 0xff000000))
end

const function intToColor(i: number): Types.Color
	const r = bit32.extract(i, 1, 1) + bit32.extract(i, 3, 1) * 2 + 1
	const g = bit32.extract(i, 2, 1) + bit32.extract(i, 4, 1) * 2 + 1
	const b = bit32.extract(i, 0, 1) + bit32.extract(i, 5, 1) * 2 + 1
	return Color(r * 63, g * 63, b * 63)
end

const function areaToColor(area: number): Types.Color
	if area == 0 then
		return Color(0, 192, 255)
	else
		return intToColor(area)
	end
end

const function varInsert<T>(t: {T}, ...: T)
	for index = 1, select('#', ...) do
		table.insert(t, (select(index, ...)))
	end
end

const function varInsertAt<T>(t: {T}, start: number, ...:T)
	for index = 1, select('#', ...) do
		t[index + start - 1] = select(index, ...)
	end
end

const function polyEdgePoints(polys: {number}, polyBase: number, maxVertsPerPoly: number): () -> (number, number, number)
	local offset = 0
	return function()
		if offset >= maxVertsPerPoly then
			return nil :: any
		end
		const i0 = polys[polyBase + offset]
		if i0 == nil or i0 == MESH_NULL_INDEX then
			return nil :: any
		end
		const i1 = polys[polyBase + (if offset + 1 >= maxVertsPerPoly or polys[polyBase + offset + 1] == MESH_NULL_INDEX then 0 else offset + 1)]
		const neighbor = polys[polyBase + maxVertsPerPoly + offset]
		offset += 1
		return i0, i1, neighbor
	end
end

const function polyFanPoints(polys: {number}, polyBase: number, maxVertsPerPoly: number): () -> (number, number, number)
	local offset = 2
	return function()
		if offset >= maxVertsPerPoly then
			return nil :: any
		end
		const i0 = polys[polyBase]
		const i1 = polys[polyBase + offset - 1]
		const i2 = polys[polyBase + offset]
		if i2 == MESH_NULL_INDEX or i2 == nil then
			return nil :: any
		end
		offset += 1
		return i0, i1, i2
	end
end

const function bezier(p0: vector, p1: vector, p2: vector, t: number): vector
	const a = vector.lerp(p0, p1, t)
	const b = vector.lerp(p1, p2, t)
	return vector.lerp(a, b, t)
end

const function createArcLines(
	lines: {vector},
	startPoint: vector,
	endPoint: vector,
	segments: number,
	curvature: number,
	minRaise: number,
	maxRaise: number
)
	const center = (startPoint + endPoint) * 0.5
	const distance = vector.magnitude(endPoint - startPoint)
	const rise = math.clamp(distance * curvature, minRaise, maxRaise)
	const middlePoint = center + vector.create(0, rise, 0)
	for i = 0, segments-1 do
		const p0 = bezier(startPoint, middlePoint, endPoint, i / segments)
		const p1 = bezier(startPoint, middlePoint, endPoint, (i + 1) / segments)
		varInsert(lines, p0, p1)
	end
end

const function createBoxLines(boundsMin: vector, boundsMax: vector): {vector}
	const x0, y0, z0 = boundsMin.x, boundsMin.y, boundsMin.z
	const x1, y1, z1 = boundsMax.x, boundsMax.y, boundsMax.z
	return {
		vector.create(x0, y0, z0), vector.create(x0, y1, z0),
		vector.create(x0, y0, z1), vector.create(x0, y1, z1),
		vector.create(x1, y0, z1), vector.create(x1, y1, z1),
		vector.create(x1, y0, z0), vector.create(x1, y1, z0),

		vector.create(x0, y0, z0), vector.create(x1, y0, z0),
		vector.create(x1, y0, z0), vector.create(x1, y0, z1),
		vector.create(x1, y0, z1), vector.create(x0, y0, z1),
		vector.create(x0, y0, z1), vector.create(x0, y0, z0),

		vector.create(x0, y1, z0), vector.create(x1, y1, z0),
		vector.create(x1, y1, z0), vector.create(x1, y1, z1),
		vector.create(x1, y1, z1), vector.create(x0, y1, z1),
		vector.create(x0, y1, z1), vector.create(x0, y1, z0),
	}
end

function NavcastDebug.drawHeightfieldSolid(commands: {Types.DrawCommand}, heightfield: Navcast.Heightfield)
	local totalSpans = 0
	for z = 0, heightfield.height-1 do
		for x = 0, heightfield.width-1 do
			local span = heightfield.spans[x + z * heightfield.width + 1]
			while span do
				totalSpans += 1
				span = span.next
			end
		end
	end
	if totalSpans == 0 then
		return
	end

	const origin = heightfield.boundsMin
	const cellSize = heightfield.cellSize
	const cellHeight = heightfield.cellHeight

	const positions = table.create(totalSpans, vector.zero)
	const sizes = table.create(totalSpans, vector.zero)
	const colors = table.create(totalSpans, Color(255, 255, 255))
	local index = 0

	for z = 0, heightfield.height-1 do
		for x = 0, heightfield.width-1 do
			local span = heightfield.spans[x + z * heightfield.width + 1]
			const fx = origin.x + (x + 0.5) * cellSize
			const fz = origin.z + (z + 0.5) * cellSize
			while span do
				const fy = origin.y + (span.min + (span.max - span.min) * 0.5) * cellHeight
				const spanHeight = (span.max - span.min) * cellHeight

				index += 1
				positions[index] = vector.create(fx, fy, fz)
				sizes[index] = vector.create(cellSize, spanHeight, cellSize)
				span = span.next
			end
		end
	end

	table.insert(commands, {
		type = 'boxes' :: 'boxes',
		positions = positions,
		sizes = sizes,
		colors = colors
	})
end

function NavcastDebug.drawHeightfieldWalkable(commands: {Types.DrawCommand}, heightfield: Navcast.Heightfield)
	local totalSpans = 0
	for z = 0, heightfield.height-1 do
		for x = 0, heightfield.width-1 do
			local span = heightfield.spans[x + z * heightfield.width + 1]
			while span do
				totalSpans += 1
				span = span.next
			end
		end
	end
	if totalSpans == 0 then
		return
	end

	const positions = table.create(totalSpans, vector.zero)
	const sizes = table.create(totalSpans, vector.zero)
	const colors = table.create(totalSpans, Color(0, 0, 0))

	const origin = heightfield.boundsMin
	const cellSize = heightfield.cellSize
	const cellHeight = heightfield.cellHeight
	local index = 0

	for z = 0, heightfield.height-1 do
		for x = 0, heightfield.width-1 do
			local span = heightfield.spans[x + z * heightfield.width + 1]
			const fx = origin.x + (x + 0.5) * cellSize
			const fz = origin.z + (z + 0.5) * cellSize
			while span do
				const fy = origin.y + (span.min + (span.max - span.min) * 0.5) * cellHeight
				const spanHeight = (span.max - span.min) * cellHeight
				const area = span.area

				local color
				if area == WALKABLE_AREA then
					color = Color(64, 128, 160)
				elseif area == NULL_AREA then
					color = Color(64, 64, 64)
				else
					color = colorMult(areaToColor(area), 0.8)
				end

				index += 1
				positions[index] = vector.create(fx, fy, fz)
				sizes[index] = vector.create(cellSize, spanHeight, cellSize)
				colors[index] = color
				span = span.next
			end
		end
	end

	table.insert(commands, {
		type = 'boxes' :: 'boxes',
		positions = positions,
		sizes = sizes,
		colors = colors
	})
end

function NavcastDebug.drawCompactHeightfieldSolid(commands: {Types.DrawCommand}, compactHeightfield: Navcast.CompactHeightfield)
	if compactHeightfield.spanCount == 0 then
		return
	end
	
	const origin = compactHeightfield.boundsMin
	const cellSize = compactHeightfield.cellSize
	const cellHeight = compactHeightfield.cellHeight

	const positions = table.create(compactHeightfield.spanCount * 4, vector.zero)
	const colors = table.create(compactHeightfield.spanCount, Color(0, 0, 0))
	local index = 0

	for z = 0, compactHeightfield.height-1 do
		for x = 0, compactHeightfield.width-1 do
			const fx = origin.x + (x + 0.5) * cellSize
			const fz = origin.z + (z + 0.5) * cellSize
			const cell = compactHeightfield.cells[x + z * compactHeightfield.width + 1]

			for spanIndex = cell.index, cell.index + cell.count - 1 do
				const span = compactHeightfield.spans[spanIndex]
				const fy = origin.y + (span.y + 1) * cellHeight
				const area = compactHeightfield.areas[spanIndex]
				local color
				if area == WALKABLE_AREA then
					color = Color(0, 192, 255, 64)
				elseif area == NULL_AREA then
					color = Color(0, 0, 0, 64)
				else
					color = areaToColor(area)
				end
				index += 1
				colors[index] = color
				varInsertAt(
					positions, (index - 1) * 4 + 1,
					vector.create(fx, fy, fz),
					vector.create(fx, fy, fz + cellSize),
					vector.create(fx + cellSize, fy, fz + cellSize),
					vector.create(fx + cellSize, fy, fz)
				)
			end
		end
	end

	table.insert(commands, {
		type = 'quads' :: 'quads',
		positions = positions,
		colors = colors
	})
end

function NavcastDebug.drawCompactHeightfieldRegions(commands: {Types.DrawCommand}, compactHeightfield: Navcast.CompactHeightfield)
	if compactHeightfield.spanCount == 0 then
		return
	end
	
	const origin = compactHeightfield.boundsMin
	const cellSize = compactHeightfield.cellSize
	const cellHeight = compactHeightfield.cellHeight

	const positions = table.create(compactHeightfield.spanCount * 4, vector.zero)
	const colors = table.create(compactHeightfield.spanCount, Color(0, 0, 0))
	local index = 0

	for z = 0, compactHeightfield.height-1 do
		for x = 0, compactHeightfield.width-1 do
			const fx = origin.x + (x + 0.5) * cellSize
			const fz = origin.z + (z + 0.5) * cellSize
			const cell = compactHeightfield.cells[x + z * compactHeightfield.width + 1]

			for spanIndex = cell.index, cell.index + cell.count - 1 do
				const span = compactHeightfield.spans[spanIndex]
				const fy = origin.y + (span.y + 1) * cellHeight
				const region = span.region
				local color
				if region == 0 then
					color = Color(0, 0, 0, 64)
				else
					color = intToColor(region)
				end
				index += 1
				colors[index] = color
				varInsertAt(
					positions, (index - 1) * 4 + 1,
					vector.create(fx, fy, fz),
					vector.create(fx, fy, fz + cellSize),
					vector.create(fx + cellSize, fy, fz + cellSize),
					vector.create(fx + cellSize, fy, fz)
				)
			end
		end
	end

	table.insert(commands, {
		type = 'quads' :: 'quads',
		positions = positions,
		colors = colors
	})
end

function NavcastDebug.drawCompactHeightfieldDistances(commands: {Types.DrawCommand}, compactHeightfield: Navcast.CompactHeightfield)
	if next(compactHeightfield.distances) == nil then
		return
	end

	const origin = compactHeightfield.boundsMin
	const cellSize = compactHeightfield.cellSize
	const cellHeight = compactHeightfield.cellHeight

	local maxDistance = compactHeightfield.maxDistance
	if maxDistance < 1 then maxDistance = 1 end
	const distanceScale = 255 / maxDistance

	const positions = table.create(compactHeightfield.spanCount * 4, vector.zero)
	const colors = table.create(compactHeightfield.spanCount, Color(0, 0, 0))
	local index = 0

	for z = 0, compactHeightfield.height-1 do
		for x = 0, compactHeightfield.width-1 do
			const fx = origin.x + x * cellSize
			const fz = origin.z + z * cellSize
			const cell = compactHeightfield.cells[x + z * compactHeightfield.width + 1]

			for spanIndex = cell.index, cell.index + cell.count - 1 do
				const span = compactHeightfield.spans[spanIndex]
				const fy = origin.y + (span.y + 1) * cellHeight
				const distance = compactHeightfield.distances[spanIndex]
				const colorValue = math.clamp(math.floor(distance * distanceScale), 0, 255)
				const color = Color(colorValue, colorValue, colorValue)
				index += 1
				colors[index] = color
				varInsertAt(positions, (index - 1) * 4 + 1,
					vector.create(fx, fy, fz),
					vector.create(fx, fy, fz + cellSize),
					vector.create(fx + cellSize, fy, fz + cellSize),
					vector.create(fx + cellSize, fy, fz)
				)
			end
		end
	end

	table.insert(commands, {
		type = 'quads' :: 'quads',
		positions = positions,
		colors = colors
	})
end

function NavcastDebug.drawHeightfieldLayers(commands: {Types.DrawCommand}, heightfieldLayerSet: Navcast.HeightfieldLayerSet)
	for layerIndex, layer in heightfieldLayerSet.layers do
		const cellSize = layer.cellSize
		const cellHeight = layer.cellHeight
		const width = layer.width
		const height = layer.height

		const boundsMin = vector.create(
			layer.boundsMin.x + layer.min.x * cellSize,
			layer.boundsMin.y,
			layer.boundsMin.z + layer.min.z * cellSize
		)

		const boundsMax = vector.create(
			layer.boundsMin.x + (layer.max.x + 1) * cellSize,
			layer.boundsMax.y,
			layer.boundsMin.z + (layer.max.z + 1) * cellSize
		)

		const color = intToColor(layerIndex)
		const walkableColor = colorLerp(color, Color(0, 192, 255), 0.125)
		const nullColor = colorLerp(color, Color(0, 0, 0), 0.125)

		table.insert(
			commands,
			{
				type = 'lines' :: 'lines',
				positions = createBoxLines(boundsMin, boundsMax),
				thickness = 2,
				colors = {
					color, color, color, color, color, color,
					color, color, color, color, color, color,
				}
			}
		)
		
		const quadPositions: {vector} = {}
		const quadColors: {Types.Color} = {}

		for y = 0, height - 1 do
			for x = 0, width - 1 do
				const lidx = x + y * width + 1
				const lh = layer.heights[lidx]
				if lh == 0xff then
					continue
				end
				const area = layer.areas[lidx]
				local col
				if area == WALKABLE_AREA then
					col = walkableColor
				elseif area == NULL_AREA then
					col = nullColor
				else
					col = colorLerp(color, areaToColor(area), 0.125)
				end
				
				const fx = layer.boundsMin.x + x * cellSize
				const fy = layer.boundsMin.y + (lh+1) * cellHeight
				const fz = layer.boundsMin.z + y * cellSize
				varInsert(
					quadPositions,
					vector.create(fx, fy, fz),
					vector.create(fx, fy, fz + cellSize),
					vector.create(fx + cellSize, fy, fz + cellSize),
					vector.create(fx + cellSize, fy, fz)
				)
				table.insert(quadColors, col)
			end
		end

		table.insert(
			commands,
			{
				type = 'quads' :: 'quads',
				positions = quadPositions,
				colors = quadColors
			}
		)

		const portalLinePoints: {vector} = {}
		const portalColors: {Types.Color} = {}
		const portalColor = Color(255, 255, 255)
		const segs = {0, 0, 0, 1, 0, 1, 1, 1, 1, 1, 1, 0, 1, 0, 0, 0}

		for y = 0, height - 1 do
			for x = 0, width - 1 do
				const idx = x + y * width + 1
				const lh = layer.heights[idx]
				if lh == 0xff then
					continue
				end

				for dir = 0, 3 do
					if bit32.btest(layer.connections[idx], bit32.lshift(1, dir+4)) then
						const seg = dir * 4
						varInsert(
							portalLinePoints,
							layer.boundsMin + vector.create((x + segs[seg+1]) * cellSize, (lh+2) * cellHeight, (y + segs[seg+2]) * cellSize),
							layer.boundsMin + vector.create((x + segs[seg+3]) * cellSize, (lh+2) * cellHeight, (y + segs[seg+4]) * cellSize)
						)
						table.insert(portalColors, portalColor)
					end
				end
			end
		end

		table.insert(commands, {
			type = 'lines' :: 'lines',
			positions = portalLinePoints,
			colors = portalColors,
			thickness = 2
		})
	end
end

function NavcastDebug.drawRegionConnections(commands: {Types.DrawCommand}, contourSet: Navcast.ContourSet)
	if #contourSet.contours == 0 then
		return
	end

	const origin = contourSet.boundsMin
	const cellSize = contourSet.cellSize
	const cellHeight = contourSet.cellHeight
	const cellVoxel = vector.create(cellSize, cellHeight, cellSize)

	const connectionArcLines: {vector} = {}
	const connectionArcColors: {Types.Color} = {}
	const connectionArcColor = Color(0, 0, 0, 196)
	const arcOffset = vector.create(0, 4 * cellHeight, 0)

	const contourCenterPoints: {vector} = {}
	const contourCenterColors: {Types.Color} = {}

	for _, contour in contourSet.contours do
		if #contour.vertices == 0 then
			continue
		end
		local center = vector.zero
		for _, vertex in contour.vertices do
			center += vertex
		end
		center = (center / #contour.vertices) * cellVoxel + origin + arcOffset
		table.insert(contourCenterPoints, center)
		table.insert(contourCenterColors, colorDarken(intToColor(contour.region)))
		for _, connection in contour.connections do
			connection = bit32.band(0xffff, connection)
			if connection == 0 or connection < contour.region then
				continue
			end
			for _, otherContour in contourSet.contours do
				if otherContour.region == connection then
					if #otherContour.vertices == 0 then
						break
					end
					local otherCenter = vector.zero
					for _, vertex in otherContour.vertices do
						otherCenter += vertex
					end
					otherCenter = (otherCenter / #otherContour.vertices) * cellVoxel + origin + arcOffset
					createArcLines(
						connectionArcLines, center, otherCenter, 10, 0.25, 0, cellHeight * 10
					)
					for i = 1, 10 do
						table.insert(connectionArcColors, connectionArcColor)
					end
					break
				end
			end
		end
	end

	table.insert(commands, {
		type = 'lines' :: 'lines',
		positions = connectionArcLines,
		colors = connectionArcColors,
		thickness = 2
	})

	table.insert(commands, {
		type = 'points' :: 'points',
		positions = contourCenterPoints,
		colors = contourCenterColors,
		size = 7
	})
end

function NavcastDebug.drawRawContours(commands: {Types.DrawCommand}, contourSet: Navcast.ContourSet, alpha: number)
	if #contourSet.contours == 0 then
		return
	end

	const origin = contourSet.boundsMin
	const cellSize = contourSet.cellSize
	const cellHeight = contourSet.cellHeight

	const a = math.floor(alpha * 255)

	const pointPositions: {vector} = {}
	const pointColors: {Types.Color} = {}
	const linePositions: {vector} = {}
	const lineColors: {Types.Color} = {}

	for contourIndex, contour in contourSet.contours do
		if #contour.rawVertices == 0 then
			continue
		end
		const color = colorAlpha(intToColor(contour.region), a)

		for vertexIndex, vertex in contour.rawVertices do
			const point = vector.create(
				origin.x + vertex.x * cellSize,
				origin.y + (vertex.y + 1 + bit32.band(contourIndex - 1, 1)) * cellHeight,
				origin.z + vertex.z * cellSize
			)
			table.insert(linePositions, point)
			table.insert(lineColors, color)
			table.insert(pointPositions, point)
			if bit32.btest(BORDER_VERTEX, contour.rawConnections[vertexIndex]) then
				table.insert(pointColors, Color(255, 255, 255, a))
			else
				table.insert(pointColors, colorDarken(color))
			end
			if vertexIndex > 1 then
				table.insert(linePositions, point)
			end
		end

		const vertex = contour.rawVertices[1]
		const point = vector.create(
			origin.x + vertex.x * cellSize,
			origin.y + (vertex.y + 1 + bit32.band(contourIndex - 1, 1)) * cellHeight,
			origin.z + vertex.z * cellSize
		)
		table.insert(linePositions, point)
		table.insert(lineColors, color)
	end
	
	table.insert(commands, {
		type = 'lines' :: 'lines',
		positions = linePositions,
		colors = lineColors,
		thickness = 2
	})

	table.insert(commands, {
		type = 'points' :: 'points',
		positions = pointPositions,
		colors = pointColors,
		size = 2
	})
end

function NavcastDebug.drawSimplifiedContours(commands: {Types.DrawCommand}, contourSet: Navcast.ContourSet)
	if #contourSet.contours == 0 then
		return
	end

	const origin = contourSet.boundsMin
	const cellSize = contourSet.cellSize
	const cellHeight = contourSet.cellHeight

	const pointPositions: {vector} = {}
	const pointColors: {Types.Color} = {}
	const linePositions: {vector} = {}
	const lineColors: {Types.Color} = {}

	for contourIndex, contour in contourSet.contours do
		if #contour.vertices == 0 then
			continue
		end
		const color = intToColor(contour.region)

		for vertexIndex, vertex in contour.vertices do
			const point = vector.create(
				origin.x + vertex.x * cellSize,
				origin.y + (vertex.y + 1 + bit32.band(contourIndex - 1, 1)) * cellHeight,
				origin.z + vertex.z * cellSize
			)
			table.insert(linePositions, point)
			table.insert(lineColors, color)
			table.insert(pointPositions, point)
			if bit32.btest(BORDER_VERTEX, contour.connections[vertexIndex]) then
				table.insert(pointColors, Color(255, 255, 255))
			else
				table.insert(pointColors, colorDarken(color))
			end
			if vertexIndex > 1 then
				table.insert(linePositions, point)
			end
		end

		const vertex = contour.vertices[1]
		const point = vector.create(
			origin.x + vertex.x * cellSize,
			origin.y + (vertex.y + 1 + bit32.band(contourIndex - 1, 1)) * cellHeight,
			origin.z + vertex.z * cellSize
		)
		table.insert(linePositions, point)
		table.insert(lineColors, color)
	end
	
	table.insert(commands, {
		type = 'lines' :: 'lines',
		positions = linePositions,
		colors = lineColors,
		thickness = 2
	})

	table.insert(commands, {
		type = 'points' :: 'points',
		positions = pointPositions,
		colors = pointColors,
		size = 2
	})
end

function NavcastDebug.drawPolyMesh(commands: {Types.DrawCommand}, polyMesh: Navcast.PolyMesh)
	if polyMesh.numPolys == 0 then
		return
	end
	const cellSize = polyMesh.cellSize
	const cellHeight = polyMesh.cellHeight
	const maxVertsPerPoly = polyMesh.maxVerticesPerPoly
	const origin = polyMesh.boundsMin
	const cellScale = vector.create(cellSize, cellHeight, cellSize)

	const edgeOffset = vector.create(0, 0.1, 0)
	const vertexOffset = vector.create(0, 1, 0)
	const neighborColor = Color(0, 48, 64, 32)
	const boundaryColor = Color(0, 48, 64, 220)
	const vertexColor = Color(0, 0, 0, 220)

	const triPositions: {vector} = {}
	const triColors: {Types.Color} = {}
	const edgeLinePositions: {vector} = {}
	const edgeLineColors: {Types.Color} = {}
	const neighborLinePositions: {vector} = {}
	const neighborLineColors: {Types.Color} = {}
	const vertexPositions: {vector} = {}
	const vertexColors: {Types.Color} = {}

	for polyIndex = 1, polyMesh.numPolys do
		const polyBase = (polyIndex - 1) * maxVertsPerPoly * 2 + 1
		const area = polyMesh.areas[polyIndex]
		local color
		if area == WALKABLE_AREA then
			color = Color(0, 192, 255, 128)
		elseif area == NULL_AREA then
			color = Color(0, 0, 0, 64)
		else
			color = colorAlpha(areaToColor(area), 128)
		end
		for i0, i1, i2 in polyFanPoints(polyMesh.polys, polyBase, maxVertsPerPoly) do
			varInsert(
				triPositions,
				origin + (polyMesh.vertices[i0] + vertexOffset) * cellScale,
				origin + (polyMesh.vertices[i1] + vertexOffset) * cellScale,
				origin + (polyMesh.vertices[i2] + vertexOffset) * cellScale
			)
			table.insert(triColors, color)
		end
	end

	for polyIndex = 1, polyMesh.numPolys do
		const polyBase = (polyIndex - 1) * maxVertsPerPoly * 2 + 1
		for i0, i1, neighbor in polyEdgePoints(polyMesh.polys, polyBase, maxVertsPerPoly) do
			const p0 = origin + (polyMesh.vertices[i0] + vertexOffset) * cellScale + edgeOffset
			const p1 = origin + (polyMesh.vertices[i1] + vertexOffset) * cellScale + edgeOffset
			if bit32.btest(EXTERNAL_LINK_FLAG, neighbor) then
				local color = boundaryColor
				if bit32.band(neighbor, 0xf) ~= 0xf then
					color = Color(255, 255, 255, 128)
				end
				varInsert(edgeLinePositions, p0, p1)
				table.insert(edgeLineColors, color)
			else
				local color = neighborColor
				varInsert(neighborLinePositions, p0, p1)
				table.insert(neighborLineColors, color)
			end
		end
	end

	for _, vertex in polyMesh.vertices do
		table.insert(vertexPositions, origin + (vertex + vertexOffset) * cellScale + edgeOffset)
		table.insert(vertexColors, vertexColor)
	end

	table.insert(commands, {
		type = 'triangles' :: 'triangles',
		positions = triPositions,
		colors = triColors
	})

	table.insert(commands, {
		type = 'lines' :: 'lines',
		positions = neighborLinePositions,
		colors = neighborLineColors,
		thickness = 1.5
	})

	table.insert(commands, {
		type = 'lines' :: 'lines',
		positions = edgeLinePositions,
		colors = edgeLineColors,
		thickness = 4.5
	})

	table.insert(commands, {
		type = 'points' :: 'points',
		positions = vertexPositions,
		colors = vertexColors,
		size = 3
	})
end

function NavcastDebug.drawPolyMeshNeighbors(commands: {Types.DrawCommand}, polyMesh: Navcast.PolyMesh, portalHeight: number)
	if polyMesh.numPolys == 0 then
		return
	end

	const maxVertsPerPoly = polyMesh.maxVerticesPerPoly
	const cellSize = polyMesh.cellSize
	const cellHeight = polyMesh.cellHeight
	const origin = polyMesh.boundsMin
	
	const vertexOffset = vector.create(0, 1, 0)
	const vertexScale = vector.create(cellSize, cellHeight, cellSize)
	const triColor = Color(180, 180, 180, 64)
	const triEdgeColor = Color(100, 100, 100)
	const internalConnectionColor = Color(255, 128, 0)
	const portalColors = {
		[0] = Color(255, 0, 0),
		[1] = Color(0, 255, 0),
		[2] = Color(0, 0, 255),
		[3] = Color(255, 255, 0)
	}
	const padSide = cellSize * 0.5
	const padForward = cellSize * 0.25
	const padBottom = cellHeight * 0.25

	const centroids = table.create(polyMesh.numPolys, vector.zero)
	for polyIndex = 1, polyMesh.numPolys do
		const polyBase = (polyIndex - 1) * maxVertsPerPoly * 2
		local sum = vector.zero
		local numVerts = 0
		for j = 1, maxVertsPerPoly do
			const vi = polyMesh.polys[polyBase + j]
			if vi == MESH_NULL_INDEX then
				break
			end
			sum += origin + (polyMesh.vertices[vi] + vertexOffset) * vertexScale
			numVerts += 1
		end
		if numVerts > 0 then
			centroids[polyIndex] = sum / numVerts + vector.create(0, padBottom, 0)
		end
	end

	const triPositions: {vector} = {}
	const triColors: {Types.Color} = {}
	const edgeLinePositions: {vector} = {}
	const edgeLineColors: {Types.Color} = {}
	const linkLinePositions: {vector} = {}
	const linkLineColors: {Types.Color} = {}
	const portalLinePositions: {vector} = {}
	const portalLineColors: {Types.Color} = {}

	for polyIndex = 1, polyMesh.numPolys do
		const polyBase = (polyIndex - 1) * maxVertsPerPoly * 2 + 1

		for i0, i1, i2 in polyFanPoints(polyMesh.polys, polyBase, maxVertsPerPoly) do
			varInsert(
				triPositions,
				origin + (polyMesh.vertices[i0] + vertexOffset) * vertexScale,
				origin + (polyMesh.vertices[i1] + vertexOffset) * vertexScale,
				origin + (polyMesh.vertices[i2] + vertexOffset) * vertexScale
			)
			table.insert(triColors, triColor)
		end

		for i0, i1 in polyEdgePoints(polyMesh.polys, polyBase, maxVertsPerPoly) do
			varInsert(
				edgeLinePositions,
				origin + (polyMesh.vertices[i0] + vertexOffset) * vertexScale,
				origin + (polyMesh.vertices[i1] + vertexOffset) * vertexScale
			)
			table.insert(edgeLineColors, triEdgeColor)
		end

		for vertIndex = 0, maxVertsPerPoly-1 do
			const vert = polyMesh.polys[polyBase + vertIndex]
			if vert == MESH_NULL_INDEX then
				break
			end

			const neighbor = polyMesh.polys[polyBase + maxVertsPerPoly + vertIndex]
			if neighbor == MESH_NULL_INDEX then
				continue
			end

			const nextVertIndex = if vertIndex + 1 >= maxVertsPerPoly or polyMesh.polys[polyBase + vertIndex + 1] == MESH_NULL_INDEX then 0 else vertIndex + 1
			const nextVert = polyMesh.polys[polyBase + nextVertIndex]
			const p0 = origin + (polyMesh.vertices[vert] + vertexOffset) * vertexScale
			const p1 = origin + (polyMesh.vertices[nextVert] + vertexOffset) * vertexScale

			if bit32.btest(neighbor, EXTERNAL_LINK_FLAG) then
				const dir = bit32.band(neighbor, 0xff)
				local color = portalColors[dir]
				local a, b, c, d
				if dir == 0 then
					a, b, c, d =
						p0 + vector.create(padForward, padBottom, padSide),
						p0 + vector.create(padForward, padBottom + portalHeight, padSide),
						p1 + vector.create(padForward, padBottom + portalHeight, -padSide),
						p1 + vector.create(padForward, padBottom , -padSide)
				elseif dir == 1 then
					a, b, c, d =
						p0 + vector.create(padSide, padBottom, -padForward),
						p0 + vector.create(padSide, padBottom + portalHeight, -padForward),
						p1 + vector.create(-padSide, padBottom + portalHeight, -padForward),
						p1 + vector.create(-padSide, padBottom , -padForward)
				elseif dir == 2 then
					a, b, c, d =
						p0 + vector.create(-padForward, padBottom, -padSide),
						p0 + vector.create(-padForward, padBottom + portalHeight, -padSide),
						p1 + vector.create(-padForward, padBottom + portalHeight, padSide),
						p1 + vector.create(-padForward, padBottom, padSide)
				elseif dir == 3 then
					a, b, c, d =
						p0 + vector.create(-padSide, padBottom, padForward),
						p0 + vector.create(-padSide, padBottom + portalHeight, padForward),
						p1 + vector.create(padSide, padBottom + portalHeight, padForward),
						p1 + vector.create(padSide, padBottom, padForward)
				else
					continue
				end
				varInsert(
					portalLinePositions,
					a, b, b, c, c, d, d, a
				)
				varInsert(
					portalLineColors,
					color, color, color, color
				)
			else
				const center = centroids[polyIndex]
				const edgeCenter = (p0 + p1) * 0.5
				varInsert(
					linkLinePositions,
					center,
					edgeCenter + vector.create(0, padBottom, 0)
				)
				table.insert(linkLineColors, internalConnectionColor)
			end
		end
	end

	table.insert(commands, {
		type = 'triangles' :: 'triangles',
		positions = triPositions,
		colors = triColors
	})

	table.insert(commands, {
		type = 'lines' :: 'lines',
		positions = edgeLinePositions,
		colors = edgeLineColors,
		thickness = 1
	})

	table.insert(commands, {
		type = 'lines' :: 'lines',
		positions = linkLinePositions,
		colors = linkLineColors,
		thickness = 3
	})

	table.insert(commands, {
		type = 'lines' :: 'lines',
		positions = portalLinePositions,
		colors = portalLineColors,
		thickness = 3
	})

	table.insert(commands, {
		type = 'points' :: 'points',
		positions = centroids,
		colors = table.create(#centroids, Color(255, 255, 255)),
		size = 3
	})
end

function NavcastDebug.drawPolyMeshDetail(commands: {Types.DrawCommand}, polyMeshDetail: Navcast.PolyMeshDetail)
	if polyMeshDetail.numMeshes == 0 then
		return
	end

	const internalEdgeColor = Color(0, 0, 0, 64)
	const externalEdgeColor = internalEdgeColor
	const vertexColor = internalEdgeColor

	const triPositions: {vector} = {}
	const triColors: {Types.Color} = {}
	const internalLinePositions: {vector} = {}
	const internalLineColors: {Types.Color} = {}
	const externalLinePositions: {vector} = {}
	const externalLineColors: {Types.Color} = {}
	const vertexPositions: {vector} = {}
	const vertexColors: {Types.Color} = {}

	for meshIndex = 0, polyMeshDetail.numMeshes-1 do
		const meshBase = meshIndex * 4
		const vertsBase = polyMeshDetail.meshes[meshBase+1]
		const trisBase = (polyMeshDetail.meshes[meshBase+3] - 1) * 4
		const numTris = polyMeshDetail.meshes[meshBase+4]
		const color = colorAlpha(intToColor(meshIndex), 192)

		for triIndex = 0, numTris-1 do
			const triBase = trisBase + triIndex * 4
			varInsert(
				triPositions,
				polyMeshDetail.vertices[vertsBase + polyMeshDetail.triangles[triBase + 1] - 1],
				polyMeshDetail.vertices[vertsBase + polyMeshDetail.triangles[triBase + 2] - 1],
				polyMeshDetail.vertices[vertsBase + polyMeshDetail.triangles[triBase + 3] - 1]
			)
			varInsert(
				triColors,
				color, color, color
			)
		end
	end

	for meshIndex = 0, polyMeshDetail.numMeshes-1 do
		const meshBase = meshIndex * 4
		const vertsBase = polyMeshDetail.meshes[meshBase+1]
		const trisBase = (polyMeshDetail.meshes[meshBase+3] - 1) * 4
		const numTris = polyMeshDetail.meshes[meshBase+4]

		for triIndex = 0, numTris-1 do
			const triBase = trisBase + triIndex * 4
			for vertIndex = 1, 3 do
				const prevVertIndex = (vertIndex - 2) % 3 + 1
				const ef = bit32.band(0x3, bit32.rshift(polyMeshDetail.triangles[triBase + 4], (prevVertIndex - 1) * 2))
				if ef == 0 then
					const vert0 = polyMeshDetail.triangles[triBase + vertIndex]
					const vert1 = polyMeshDetail.triangles[triBase + prevVertIndex]
					if vert1 < vert0 then
						varInsert(
							internalLinePositions,
							polyMeshDetail.vertices[(vertsBase + vert1 - 1)],
							polyMeshDetail.vertices[(vertsBase + vert0 - 1)]
						)
						varInsert(
							internalLineColors,
							internalEdgeColor,
							internalEdgeColor
						)
					end
				end
			end
		end
	end

	for meshIndex = 0, polyMeshDetail.numMeshes-1 do
		const meshBase = meshIndex * 4
		const vertsBase = polyMeshDetail.meshes[meshBase+1]
		const trisBase = (polyMeshDetail.meshes[meshBase+3] - 1) * 4
		const numTris = polyMeshDetail.meshes[meshBase+4]

		for triIndex = 0, numTris-1 do
			const triBase = trisBase + triIndex * 4
			for vertIndex = 1, 3 do
				const prevVertIndex = (vertIndex - 2) % 3 + 1
				const ef = bit32.band(0x3, bit32.rshift(polyMeshDetail.triangles[triBase + 4], (prevVertIndex - 1) * 2))
				if ef ~= 0 then
					const vert0 = polyMeshDetail.triangles[triBase + vertIndex]
					const vert1 = polyMeshDetail.triangles[triBase + prevVertIndex]
					varInsert(
						externalLinePositions,
						polyMeshDetail.vertices[(vertsBase + vert1 - 1)],
						polyMeshDetail.vertices[(vertsBase + vert0 - 1)]
					)
					varInsert(
						externalLineColors,
						externalEdgeColor,
						externalEdgeColor
					)
				end
			end
		end
	end

	for meshIndex = 0, polyMeshDetail.numMeshes-1 do
		const meshBase = meshIndex * 4
		const vertsBase = polyMeshDetail.meshes[meshBase+1]
		const numVerts = polyMeshDetail.meshes[meshBase+2]

		for i = 1, numVerts do
			table.insert(vertexPositions, polyMeshDetail.vertices[vertsBase + i - 1])
			table.insert(vertexColors, vertexColor)
		end
	end

	table.insert(commands, {
		type = 'triangles' :: 'triangles',
		positions = triPositions,
		colors = triColors
	})

	table.insert(commands, {
		type = 'lines' :: 'lines',
		positions = internalLinePositions,
		colors = internalLineColors,
		thickness = 1
	})
	
	table.insert(commands, {
		type = 'lines' :: 'lines',
		positions = externalLinePositions,
		colors = externalLineColors,
		thickness = 2
	})

	table.insert(commands, {
		type = 'points' :: 'points',
		positions = vertexPositions,
		colors = vertexColors,
		size = 3
	})
end

return table.freeze(NavcastDebug)