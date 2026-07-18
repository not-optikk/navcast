--!strict
--!native
--!optimize 2
const Types = require('./Types')
const Common = require('./Common')
const NULL_AREA, NOT_CONNECTED = Common.NULL_AREA, Common.NOT_CONNECTED
const getConnection, getDirOffsetX, getDirOffsetY =
	Common.getConnection, Common.getDirOffsetX, Common.getDirOffsetY

const Layers = {}

const MAX_LAYERS = 63
const MAX_NEIGHBORS = 16

type LayerRegion = {
	Layers: {number},
	Neighbors: {number},
	YMin: number,
	YMax: number,
	LayerId: number,
	Base: number
}

const function contains(a: {number}, v: number)
	return table.find(a, v) ~= nil
end

const function addUnique(a: {number}, aMax: number, v: number)
	if contains(a, v) then
		return true
	end
	if #a >= aMax then
		return false
	end
	table.insert(a, v)
	return true
end

const function overlapRange(aMin: number, aMax: number, bMin: number, bMax: number)
	return if aMin > bMax or aMax < bMin then false else true
end

function Layers.buildHeightfieldLayers(
	context: Types.BuildContext,
	compactHeightfield: Types.CompactHeightfield,
	borderSize: number,
	walkableHeight: number
): Types.HeightfieldLayerSet
	context.startTimer('buildHeightfieldLayers')
	const width = compactHeightfield.width
	const height = compactHeightfield.height

	const heightfieldLayerSet: Types.HeightfieldLayerSet = {
		layers = {}
	}

	const sourceRegion = table.create(compactHeightfield.spanCount, 0xff)

	-- Sweeps are destructured to a flat array with offsets for each field.
	-- e.g. `sweeps[index].nei` becomes `sweeps[(index - 1) * sweepSize + _nei]`
	const sweepSize = 3
	const _ns, _id, _nei = 1, 2, 3
	const sweeps = table.create(compactHeightfield.width * sweepSize, 0)

	const prevCount = table.create(256, 0)
	local regId = 0

	for y = borderSize, height - borderSize - 1 do
		table.clear(prevCount)
		for i = 1, regId do
			prevCount[i] = 0
		end
		local sweepId = 0
		for x = borderSize, width - borderSize - 1 do
			const cell = compactHeightfield.cells[x + y * width + 1]
			for index = cell.index, cell.index + cell.count - 1 do
				if compactHeightfield.areas[index] == NULL_AREA then
					continue
				end
				const span = compactHeightfield.spans[index]
				local sid = 0xff
				if getConnection(span, 0) ~= NOT_CONNECTED then
					const ax = x + getDirOffsetX(0)
					const ay = y + getDirOffsetY(0)
					const ai = compactHeightfield.cells[ax + ay * width + 1].index + getConnection(span, 0)
					if compactHeightfield.areas[ai] ~= NULL_AREA and sourceRegion[ai] ~= 0xff then
						sid = sourceRegion[ai]
					end
				end
				if sid == 0xff then
					sid = sweepId
					sweepId += 1
					sweeps[sid * sweepSize + _nei] = 0xff
					sweeps[sid * sweepSize + _ns] = 0
				end
				if getConnection(span, 3) ~= NOT_CONNECTED then
					const ax = x + getDirOffsetX(3)
					const ay = y + getDirOffsetY(3)
					const ai = compactHeightfield.cells[ax + ay * width + 1].index + getConnection(span, 3)
					const nr = sourceRegion[ai]
					if nr ~= 0xff then
						if sweeps[sid * sweepSize + _ns] == 0 then
							sweeps[sid * sweepSize + _nei] = nr
						end
						if sweeps[sid * sweepSize + _nei] == nr then
							sweeps[sid * sweepSize + _ns] += 1
							prevCount[nr+1] += 1
						else
							sweeps[sid * sweepSize + _nei] = 0xff
						end
					end
				end
				sourceRegion[index] = sid
			end
		end

		for i = 0, sweepId - 1 do
			const sweepBase = i * sweepSize
			const nei = sweeps[sweepBase + _nei]
			if nei ~= 0xff and prevCount[nei+1] == sweeps[sweepBase + _ns] then
				sweeps[sweepBase + _id] = nei
			else
				if regId >= 0xff then
					context.log('error', 'buildHeightfieldLayers: Region ID overflow.')
					context.stopTimer('buildHeightfieldLayers')
					return heightfieldLayerSet
				end
				sweeps[sweepBase + _id] = regId
				regId += 1
			end
		end

		for x = borderSize, width - borderSize - 1 do
			const cell = compactHeightfield.cells[x + y * width + 1]
			for index = cell.index, cell.index + cell.count - 1 do
				if sourceRegion[index] ~= 0xff then
					sourceRegion[index] = sweeps[sourceRegion[index] * sweepSize + _id]
				end
			end
		end
	end

	const numRegions = regId
	const regions = table.create(numRegions) :: {LayerRegion}
	for i = 1, numRegions do
		regions[i] = {
			Layers = {},
			Neighbors = {},
			YMin = 0xffff,
			YMax = 0,
			LayerId = 0xff,
			Base = 0,
		}
	end

	for y = 0, height - 1 do
		for x = 0, width - 1 do
			const cell = compactHeightfield.cells[x + y * width + 1]
			const lregs = {}

			for i = cell.index, cell.index + cell.count - 1 do
				const span = compactHeightfield.spans[i]
				const ri = sourceRegion[i]
				if ri == 0xff then
					continue
				end

				const region = regions[ri+1]
				region.YMin = math.min(region.YMin, span.y)
				region.YMax = math.max(region.YMax, span.y)

				if #lregs < MAX_LAYERS then
					table.insert(lregs, ri)
				end

				for dir = 0, 3 do
					if getConnection(span, dir) ~= NOT_CONNECTED then
						const ax = x + getDirOffsetX(dir)
						const ay = y + getDirOffsetY(dir)
						const ai = compactHeightfield.cells[ax + ay * width + 1].index + getConnection(span, dir)
						const rai = sourceRegion[ai]
						if rai ~= 0xff and rai ~= ri then
							addUnique(region.Neighbors, MAX_NEIGHBORS, rai)
						end
					end
				end
			end

			const nlregs = #lregs
			for i = 1, nlregs - 1 do
				for j = i + 1, nlregs do
					if lregs[i] ~= lregs[j] then
						const ri = regions[lregs[i]+1]
						const rj = regions[lregs[j]+1]
						if not addUnique(ri.Layers, MAX_LAYERS, lregs[j]) or not addUnique(rj.Layers, MAX_LAYERS, lregs[i]) then
							context.log('error', 'buildHeightfieldLayers: layer overflow (too many overlapping walkable platforms). Try increasing MAX_LAYERS.')
							context.stopTimer('buildHeightfieldLayers')
							return heightfieldLayerSet
						end
					end
				end
			end
		end
	end

	local layerId = 0
	const MAX_STACK = 64
	const stack = table.create(MAX_STACK, 0)
	local stackLen = 0

	for i = 1, numRegions do
		const root = regions[i]
		if root.LayerId ~= 0xff then
			continue
		end

		root.LayerId = layerId
		root.Base = 1

		stackLen = 1
		stack[1] = i

		while stackLen > 0 do
			const region = regions[stack[1]]
			stackLen -= 1
			for j = 1, stackLen do
				stack[j] = stack[j + 1]
			end

			for j = 1, #region.Neighbors do
				const neighbor = region.Neighbors[j]
				const neighborRegion = regions[neighbor+1]
				if neighborRegion.LayerId ~= 0xff then
					continue
				end
				if contains(root.Layers, neighbor) then
					continue
				end
				const ymin = math.min(root.YMin, neighborRegion.YMin)
				const ymax = math.max(root.YMax, neighborRegion.YMax)
				if (ymax - ymin) >= 255 then
					continue
				end

				if stackLen < MAX_STACK then
					stackLen += 1
					stack[stackLen] = neighbor+1
					neighborRegion.LayerId = layerId
					for k = 1, #neighborRegion.Layers do
						if not addUnique(root.Layers, MAX_LAYERS, neighborRegion.Layers[k]) then
							context.log('error', 'buildHeightfieldLayers: layer overflow (too many overlapping walkable platforms). Try increasing MAX_LAYERS.')
							context.stopTimer('buildHeightfieldLayers')
							return heightfieldLayerSet
						end
					end
					root.YMin = math.min(root.YMin, neighborRegion.YMin)
					root.YMax = math.max(root.YMax, neighborRegion.YMax)
				end
			end
		end
		layerId += 1
	end

	const mergeHeight = walkableHeight * 4
	for i = 1, numRegions do
		const region = regions[i]
		if region.Base == 0 then
			continue
		end
		const newId = region.LayerId
		while true do
			local oldId = 0xff
			for j = 1, numRegions do
				if i == j then
					continue
				end
				const otherRegion = regions[j]
				if otherRegion.Base == 0 then
					continue
				end
				if not overlapRange(region.YMin, region.YMax + mergeHeight, otherRegion.YMin, otherRegion.YMax + mergeHeight) then
					continue
				end
				const ymin = math.min(region.YMin, otherRegion.YMin)
				const ymax = math.max(region.YMax, otherRegion.YMax)
				if (ymax - ymin) >= 255 then
					continue
				end

				local overlap = false
				for k = 1, numRegions do
					if regions[k].LayerId ~= otherRegion.LayerId then
						continue
					end
					if contains(region.Layers, k-1) then
						overlap = true
						break
					end
				end
				if overlap then
					continue
				end

				oldId = otherRegion.LayerId
				break
			end

			if oldId == 0xff then
				break
			end

			for j = 1, numRegions do
				const otherRegion = regions[j]
				if otherRegion.LayerId == oldId then
					otherRegion.Base = 0
					otherRegion.LayerId = newId
					for k = 1, #otherRegion.Layers do
						if not addUnique(region.Layers, MAX_LAYERS, otherRegion.Layers[k]) then
							context.log('error', 'buildHeightfieldLayers: layer overflow (too many overlapping walkable platforms). Try increasing MAX_LAYERS.')
							context.stopTimer('buildHeightfieldLayers')
							return heightfieldLayerSet
						end
					end
					region.YMin = math.min(region.YMin, otherRegion.YMin)
					region.YMax = math.max(region.YMax, otherRegion.YMax)
				end
			end
		end
	end

	const remap = table.create(256, 0)

	layerId = 0
	for i = 1, numRegions do
		remap[regions[i].LayerId+1] = 1
	end
	for i = 1, 256 do
		if remap[i] ~= 0 then
			remap[i] = layerId
			layerId += 1
		else
			remap[i] = 0xff
		end
	end
	for i = 1, numRegions do
		regions[i].LayerId = remap[regions[i].LayerId+1]
	end

	if layerId == 0 then
		context.stopTimer('buildHeightfieldLayers')
		return heightfieldLayerSet
	end

	const localWidth = width - borderSize * 2
	const localHeight = height - borderSize * 2
	const gridSize = localWidth * localHeight

	const cellSize = compactHeightfield.cellSize
	const cellHeight = compactHeightfield.cellHeight

	const boundsMin = compactHeightfield.boundsMin
	const boundsMax = compactHeightfield.boundsMax
	const bminX = boundsMin.x + borderSize * cellSize
	const bminY = boundsMin.y
	const bminZ = boundsMin.z + borderSize * cellSize
	const bmaxX = boundsMax.x - borderSize * cellSize
	const bmaxZ = boundsMax.z - borderSize * cellSize

	const nlayers = layerId

	for li = 1, nlayers do
		const curId = li - 1
		const heights = table.create(gridSize, 0xff)
		const areas = table.create(gridSize, 0)
		const cons = table.create(gridSize, 0)

		local hmin, hmax = 0, 0
		for j = 1, numRegions do
			if regions[j].Base ~= 0 and regions[j].LayerId == curId then
				hmin = regions[j].YMin
				hmax = regions[j].YMax
			end
		end

		local minx, maxx = localWidth, 0
		local miny, maxy = localHeight, 0

		for y = 0, localHeight - 1 do
			for x = 0, localWidth - 1 do
				const cx = borderSize + x
				const cy = borderSize + y
				const cell = compactHeightfield.cells[cx + cy * width + 1]
				for j = cell.index, cell.index + cell.count - 1 do
					if sourceRegion[j] == 0xff then
						continue
					end
					const lid = regions[sourceRegion[j]+1].LayerId
					if lid ~= curId then
						continue
					end

					const span = compactHeightfield.spans[j]
					minx = math.min(minx, x)
					maxx = math.max(maxx, x)
					miny = math.min(miny, y)
					maxy = math.max(maxy, y)

					const idx = x + y * localWidth + 1
					heights[idx] = span.y - hmin
					areas[idx] = compactHeightfield.areas[j]

					local portal = 0
					local con = 0
					for dir = 0, 3 do
						if getConnection(span, dir) ~= NOT_CONNECTED then
							const ax = cx + getDirOffsetX(dir)
							const ay = cy + getDirOffsetY(dir)
							const ai = compactHeightfield.cells[ax + ay * width + 1].index + getConnection(span, dir)
							const alid = if sourceRegion[ai] ~= 0xff then regions[sourceRegion[ai]+1].LayerId else 0xff
							if compactHeightfield.areas[ai] ~= NULL_AREA and lid ~= alid then
								portal = bit32.bor(portal, bit32.lshift(1, dir))
								const adjacentSpan = compactHeightfield.spans[ai]
								if adjacentSpan.y > hmin then
									heights[idx] = math.max(heights[idx], adjacentSpan.y - hmin)
								end
							end
							if compactHeightfield.areas[ai] ~= NULL_AREA and lid == alid then
								const nx = ax - borderSize
								const ny = ay - borderSize
								if nx >= 0 and ny >= 0 and nx < localWidth and ny < localHeight then
									con = bit32.bor(con, bit32.lshift(1, dir))
								end
							end
						end
					end

					cons[idx] = bit32.bor(bit32.lshift(portal, 4), con)
				end
			end
		end

		if minx > maxx then
			minx = 0
			maxx = 0
		end
		if miny > maxy then
			miny = 0
			maxy = 0
		end

		heightfieldLayerSet.layers[li] = {
			boundsMin = vector.create(bminX, bminY + hmin * cellHeight, bminZ),
			boundsMax = vector.create(bmaxX, bminY + hmax * cellHeight, bmaxZ),
			cellSize = cellSize,
			cellHeight = cellHeight,
			width = localWidth,
			height = localHeight,
			min = vector.create(minx, hmin, miny),
			max = vector.create(maxx, hmax, maxy),
			heights = heights,
			areas = areas,
			connections = cons,
		}
	end

	context.stopTimer('buildHeightfieldLayers')
	return heightfieldLayerSet
end

return table.freeze(Layers)