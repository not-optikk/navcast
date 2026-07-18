--!strict
--!native
--!optimize 2
const Types = require('./Types')
const Common = require('./Common')
const NULL_AREA, NOT_CONNECTED, BORDER_REGION =
	Common.NULL_AREA, Common.NOT_CONNECTED, Common.BORDER_REGION
const getDirOffsetX, getDirOffsetY, getConnection =
	Common.getDirOffsetX, Common.getDirOffsetY, Common.getConnection

const Region = {}

const LOG_NB_STACKS = 3
const NB_STACKS = bit32.lshift(1, LOG_NB_STACKS)
const EXPAND_ITERS = 8
const NULL_REGION = 0
const NULL_NEIGHBOR = 0xff

-- vector.x -> LevelStackEntry.x
-- vector.y -> LevelStackEntry.y
-- vector.z -> LevelStackEntry.index
type LevelStackEntry = vector

-- vector.x -> DirtyEntry.region
-- vector.y -> DirtyEntry.distance2
-- vector.z -> DirtyEntry.index
type DirtyEntry = vector

type Region = {
	spanCount: number,
	id: number,
	areaType: number,
	remap: boolean,
	visited: boolean,
	overlap: boolean,
	connectsToBorder: boolean,
	yMin: number,
	yMax: number,
	connections: {number},
	floors: {number}
}

const function newRegion(id: number): Region
	return {
		spanCount = 0,
		id = id,
		areaType = 0,
		remap = false,
		visited = false,
		overlap = false,
		connectsToBorder = false,
		yMin = 0xffff,
		yMax = 0,
		connections = {},
		floors = {}
	}
end

const function calculateDistanceField(compactHeightfield: Types.CompactHeightfield, distances: {number})
	const width = compactHeightfield.width
	const height = compactHeightfield.height
	const cells = compactHeightfield.cells
	const spans = compactHeightfield.spans
	const areas = compactHeightfield.areas

	for i = 1, compactHeightfield.spanCount do
		distances[i] = 0xffff
	end

	for z = 0, height-1 do
		for x = 0, width-1 do
			const cell = cells[x + z * width + 1]
			if not cell then
				continue
			end
			for index = cell.index, cell.index + cell.count - 1 do
				const span = spans[index]
				const area = areas[index]

				local neighborCount = 0
				for dir = 0, 3 do
					if getConnection(span, dir) ~= NOT_CONNECTED then
						const ax = x + getDirOffsetX(dir)
						const az = z + getDirOffsetY(dir)
						const ai = cells[ax + az * width + 1].index + getConnection(span, dir)
						if area == areas[ai] then
							neighborCount += 1
						end
					end
				end
				if neighborCount ~= 4 then
					distances[index] = 0
				end
			end
		end
	end

	for z = 0, height-1 do
		for x = 0, width-1 do
			const cell = cells[x + z * width + 1]
			if not cell then
				continue
			end
			for index = cell.index, cell.index + cell.count - 1 do
				const span = spans[index]
				if getConnection(span, 0) ~= NOT_CONNECTED then
					const ax = x + getDirOffsetX(0)
					const az = z + getDirOffsetY(0)
					const ai = cells[ax + az * width + 1].index + getConnection(span, 0)
					const as = spans[ai]
					if distances[ai]+2 < distances[index] then
						distances[index] = distances[ai]+2
					end

					if getConnection(as, 3) ~= NOT_CONNECTED then
						const aax = ax + getDirOffsetX(3)
						const aaz = az + getDirOffsetY(3)
						const aai = cells[aax + aaz * width + 1].index + getConnection(as, 3)
						if distances[aai]+3 < distances[index] then
							distances[index] = distances[aai]+3
						end
					end
				end
				if getConnection(span, 3) ~= NOT_CONNECTED then
					const ax = x + getDirOffsetX(3)
					const az = z + getDirOffsetY(3)
					const ai = cells[ax + az * width + 1].index + getConnection(span, 3)
					const as = spans[ai]
					if distances[ai]+2 < distances[index] then
						distances[index] = distances[ai]+2
					end

					if getConnection(as, 2) ~= NOT_CONNECTED then
						const aax = ax + getDirOffsetX(2)
						const aaz = az + getDirOffsetY(2)
						const aai = cells[aax + aaz * width + 1].index + getConnection(as, 2)
						if distances[aai]+3 < distances[index] then
							distances[index] = distances[aai]+3
						end
					end
				end
			end
		end
	end

	for z = height-1, 0, -1 do
		for x = width-1, 0, -1 do
			const cell = cells[x + z * width + 1]
			if not cell then
				continue
			end
			for index = cell.index, cell.index + cell.count - 1 do
				const span = spans[index]
				if getConnection(span, 2) ~= NOT_CONNECTED then
					const ax = x + getDirOffsetX(2)
					const az = z + getDirOffsetY(2)
					const ai = cells[ax + az * width + 1].index + getConnection(span, 2)
					const as = spans[ai]
					if distances[ai]+2 < distances[index] then
						distances[index] = distances[ai]+2
					end

					if getConnection(as, 1) ~= NOT_CONNECTED then
						const aax = ax + getDirOffsetX(1)
						const aaz = az + getDirOffsetY(1)
						const aai = cells[aax + aaz * width + 1].index + getConnection(as, 1)
						if distances[aai]+3 < distances[index] then
							distances[index] = distances[aai]+3
						end
					end
				end
				if getConnection(span, 1) ~= NOT_CONNECTED then
					const ax = x + getDirOffsetX(1)
					const az = z + getDirOffsetY(1)
					const ai = cells[ax + az * width + 1].index + getConnection(span, 1)
					const as = spans[ai]
					if distances[ai]+2 < distances[index] then
						distances[index] = distances[ai]+2
					end

					if getConnection(as, 0) ~= NOT_CONNECTED then
						const aax = ax + getDirOffsetX(0)
						const aaz = az + getDirOffsetY(0)
						const aai = cells[aax + aaz * width + 1].index + getConnection(as, 0)
						if distances[aai]+3 < distances[index] then
							distances[index] = distances[aai]+3
						end
					end
				end
			end
		end
	end

	local maxDistance = 0
	for index = 1, compactHeightfield.spanCount do
		maxDistance = math.max(maxDistance, distances[index])
	end

	return maxDistance
end

const function boxBlur(compactHeightfield: Types.CompactHeightfield, threshold: number, source: {number}, destination: {number})
	const width = compactHeightfield.width
	const height = compactHeightfield.height
	const cells = compactHeightfield.cells
	const spans = compactHeightfield.spans

	threshold *= 2

	for z = 0, height-1 do
		for x = 0, width-1 do
			const cell = cells[x + z * width + 1]
			if not cell then
				continue
			end
			for index = cell.index, cell.index + cell.count - 1 do
				const span = spans[index]
				const distance = source[index]
				if distance <= threshold then
					destination[index] = distance
					continue
				end

				local d = distance
				for dir = 0, 3 do
					if getConnection(span, dir) ~= NOT_CONNECTED then
						const ax = x + getDirOffsetX(dir)
						const az = z + getDirOffsetY(dir)
						const ai = cells[ax + az * width + 1].index + getConnection(span, dir)
						d += source[ai]

						const as = spans[ai]
						const nextDir = bit32.band(dir+1, 3)
						if getConnection(as, nextDir) ~= NOT_CONNECTED then
							const aax = ax + getDirOffsetX(nextDir)
							const aaz = az + getDirOffsetY(nextDir)
							const aai = cells[aax + aaz * width + 1].index + getConnection(as, nextDir)
							d += source[aai]
						else
							d += distance
						end
					else
						d += distance*2
					end
				end
				destination[index] = ((d+5)//9)
			end
		end
	end
	return destination
end

const function paintRectRegion(minX: number, maxX: number, minY: number, maxY: number, regionId: number, compactHeightfield: Types.CompactHeightfield, sourceRegion: {number})
	const width = compactHeightfield.width
	const cells = compactHeightfield.cells
	const areas = compactHeightfield.areas
	for y = minY, maxY-1 do
		for x = minX, maxX-1 do
			const cell = cells[x + y * width + 1]
			if not cell then
				continue
			end
			for index = cell.index, cell.index + cell.count - 1 do
				if areas[index] ~= NULL_AREA then
					sourceRegion[index] = regionId
				end
			end
		end
	end
end

const function sortCellsByLevel(startLevel: number, compactHeightfield: Types.CompactHeightfield, sourceRegion: {number}, nbStacks: number, stacks: {{LevelStackEntry}}, loglevelsPerStack: number)
	const width = compactHeightfield.width
	const height = compactHeightfield.height
	const cells = compactHeightfield.cells
	const areas = compactHeightfield.areas
	const distances = compactHeightfield.distances
	startLevel = bit32.rshift(startLevel, loglevelsPerStack)

	for i = 1, nbStacks do
		table.clear(stacks[i])
	end

	for y = 0, height-1 do
		for x = 0, width-1 do
			const cell = cells[x + y * width + 1]
			if not cell then
				continue
			end
			for index = cell.index, cell.index + cell.count - 1 do
				if areas[index] == NULL_AREA or sourceRegion[index] ~= 0 then
					continue
				end

				const level = bit32.rshift(distances[index], loglevelsPerStack)
				local sId = startLevel - level
				if sId >= nbStacks then
					continue
				end
				if sId < 0 then
					sId = 0
				end
				table.insert(stacks[sId+1], vector.create(x, y, index))
			end
		end
	end
end

const function appendStacks(sourceStack: {LevelStackEntry}, destinationStack: {LevelStackEntry}, sourceRegion: {number})
	for _, entry in sourceStack do
		const index = entry.z
		if index < 1 or sourceRegion[index] ~= NULL_REGION then
			continue
		end
		table.insert(destinationStack, entry)
	end
end

const function expandRegions(maxIter: number, level: number, compactHeightfield: Types.CompactHeightfield, sourceRegion: {number}, sourceDistance: {number}, stack: {LevelStackEntry}, fillStack: boolean)
	const w = compactHeightfield.width
	const h = compactHeightfield.height
	const cells = compactHeightfield.cells
	const areas = compactHeightfield.areas
	const distances = compactHeightfield.distances

	if fillStack then
		table.clear(stack)
		for y = 0, h-1 do
			for x = 0, w-1 do
				const c = cells[x + y * w + 1]
				if not c then
					continue
				end
				for i = c.index, c.index + c.count - 1 do
					if distances[i] >= level and sourceRegion[i] == NULL_REGION and areas[i] ~= NULL_AREA then
						table.insert(stack, vector.create(x, y, i))
					end
				end
			end
		end
	else
		for i, entry in stack do
			if sourceRegion[entry.z] ~= NULL_REGION then
				-- entry.index = -1
				stack[i] = vector.create(entry.x, entry.y, -1)
			end
		end
	end

	const dirtyEntries: {DirtyEntry} = {}
	local iter = 0
	while #stack > 0 do
		local failed = 0
		table.clear(dirtyEntries)

		for index, entry in stack do
			const x = entry.x
			const y = entry.y
			const i = entry.z
			if i < 1 then
				failed += 1
				continue
			end

			local r = sourceRegion[i]
			local d2 = 0xffff
			const area = compactHeightfield.areas[i]
			const s = compactHeightfield.spans[i]
			for dir = 0, 3 do
				if getConnection(s, dir) == NOT_CONNECTED then
					continue
				end
				const ax = x + getDirOffsetX(dir)
				const ay = y + getDirOffsetY(dir)
				const ai = cells[ax + ay * w + 1].index + getConnection(s, dir)
				if compactHeightfield.areas[ai] ~= area then
					continue
				end
				if sourceRegion[ai] > NULL_REGION and not bit32.btest(sourceRegion[ai], BORDER_REGION) then
					if sourceDistance[ai] + 2 < d2 then
						r = sourceRegion[ai]
						d2 = sourceDistance[ai]+2
					end
				end
			end
			if r ~= NULL_REGION then
				-- entry.index = -1
				stack[index] = vector.create(entry.x, entry.y, -1)
				table.insert(dirtyEntries, vector.create(r, d2, i))
			else
				failed += 1
			end
		end

		for _, entry in dirtyEntries do
			const index = entry.z
			sourceRegion[index] = entry.x
			sourceDistance[index] = entry.y
		end

		if failed == #stack then
			break
		end

		if level > 0 then
			iter += 1
			if iter >= maxIter then
				break
			end
		end
	end
end

const function floodRegion(x: number, y: number, index: number, level: number, r: number, compactHeightfield: Types.CompactHeightfield, sourceRegion: {number}, sourceDistance: {number}, stack: {LevelStackEntry})
	const width = compactHeightfield.width
	const cells = compactHeightfield.cells
	const spans = compactHeightfield.spans
	const areas = compactHeightfield.areas
	const distances = compactHeightfield.distances
	const area = areas[index]

	table.clear(stack)
	table.insert(stack, vector.create(x, y, index))

	sourceRegion[index] = r
	sourceDistance[index] = 0

	const lev = if level >= 2 then level - 2 else 0
	local count = 0

	while #stack > 0 do
		const back = stack[#stack]
		const cx = back.x
		const cy = back.y
		const ci = back.z
		table.remove(stack)

		const cs = spans[ci]
		local ar = 0
		for dir = 0, 3 do
			if getConnection(cs, dir) ~= NOT_CONNECTED then
				const ax = cx + getDirOffsetX(dir)
				const ay = cy + getDirOffsetY(dir)
				const ai = cells[ax + ay * width + 1].index + getConnection(cs, dir)
				if areas[ai] ~= area then
					continue
				end
				const nr = sourceRegion[ai]
				if bit32.btest(nr, BORDER_REGION) then
					continue
				end
				if nr ~= NULL_REGION and nr ~= r then
					ar = nr
					break
				end
				const as = spans[ai]
				const dir2 = bit32.band(dir+1, 0x3)
				if getConnection(as, dir2) ~= NOT_CONNECTED then
					const ax2 = ax + getDirOffsetX(dir2)
					const ay2 = ay + getDirOffsetY(dir2)
					const ai2 = cells[ax2 + ay2 * width + 1].index + getConnection(as, dir2)
					if areas[ai2] ~= area then
						continue
					end
					const nr2 = sourceRegion[ai2]
					if nr2 ~= NULL_REGION and nr2 ~= r then
						ar = nr2
						break
					end
				end
			end
		end
		if ar ~= NULL_REGION then
			sourceRegion[ci] = NULL_REGION
			continue
		end
		count += 1
		for dir = 0, 3 do
			if getConnection(cs, dir) ~= NOT_CONNECTED then
				const ax = cx + getDirOffsetX(dir)
				const ay = cy + getDirOffsetY(dir)
				const ai = cells[ax + ay * width + 1].index + getConnection(cs, dir)
				if areas[ai] ~= area then
					continue
				end
				if distances[ai] >= lev and sourceRegion[ai] == NULL_REGION then
					sourceRegion[ai] = r
					sourceDistance[ai] = 0
					table.insert(stack, vector.create(ax, ay, ai))
				end
			end
		end
	end

	return count > 0
end

const function addUniqueFloorRegion(reg: Region, n: number)
	for i = 1, #reg.floors do
		if reg.floors[i] == n then
			return
		end
	end
	table.insert(reg.floors, n)
end

const function isSolidEdge(compactHeightfield: Types.CompactHeightfield, sourceRegion: {number}, x: number, y: number, i: number, dir: number)
	const span = compactHeightfield.spans[i]
	local r = NULL_REGION
	if getConnection(span, dir) ~= NOT_CONNECTED then
		const ax = x + getDirOffsetX(dir)
		const ay = y + getDirOffsetY(dir)
		const ai = compactHeightfield.cells[ax + ay * compactHeightfield.width + 1].index + getConnection(span, dir)
		r = sourceRegion[ai]
	end
	if r == sourceRegion[i] then
		return false
	end
	return true
end

const function walkContour(x: number, y: number, i: number, dir: number, compactHeightfield: Types.CompactHeightfield, sourceRegion: {number}, cont: {number})
	const startDir = dir
	const startI = i
	const cells = compactHeightfield.cells
	const spans = compactHeightfield.spans
	const width = compactHeightfield.width
	const startSpan = spans[i]
	
	local curReg = NULL_REGION
	if getConnection(startSpan, dir) ~= NOT_CONNECTED then
		const ax = x + getDirOffsetX(dir)
		const ay = y + getDirOffsetY(dir)
		const ai = cells[ax + ay * width + 1].index + getConnection(startSpan, dir)
		curReg = sourceRegion[ai]
	end
	table.insert(cont, curReg)
	
	local currentX = x
	local currentY = y
	local currentI = i
	local currentDir = dir
	
	for iter = 1, 40000 do
		const s = spans[currentI]
		
		if isSolidEdge(compactHeightfield, sourceRegion, currentX, currentY, currentI, currentDir) then
			local r = NULL_REGION
			if getConnection(s, currentDir) ~= NOT_CONNECTED then
				const ax = currentX + getDirOffsetX(currentDir)
				const ay = currentY + getDirOffsetY(currentDir)
				const ai = cells[ax + ay * width + 1].index + getConnection(s, currentDir)
				r = sourceRegion[ai]
			end
			if r ~= curReg then
				curReg = r
				table.insert(cont, curReg)
			end
			currentDir = bit32.band(currentDir+1, 3)
		else
			local ni = -1
			const nx = currentX + getDirOffsetX(currentDir)
			const ny = currentY + getDirOffsetY(currentDir)
			if getConnection(s, currentDir) ~= NOT_CONNECTED then
				const nc = cells[nx + ny * width + 1]
				ni = nc.index + getConnection(s, currentDir)
			end
			if ni == -1 then
				return
			end
			currentX = nx
			currentY = ny
			currentI = ni
			currentDir = bit32.band(currentDir+3, 3)
		end

		if startI == currentI and startDir == currentDir then
			break
		end
	end

	if #cont > 1 then
		local j = 0
		while j < #cont do
			const nj = (j + 1) % #cont
			if cont[j+1] == cont[nj+1] then
				table.remove(cont, j+1)
			else
				j += 1
			end
		end
	end
end

const function isRegionConnectedToBorder(reg: Region)
	for _, connection in reg.connections do
		if connection == NULL_REGION then
			return true
		end
	end
	return false
end

const function canMergeWithRegion(rega: Region, regb: Region)
	if rega.areaType ~= regb.areaType then
		return false
	end
	local n = 0
	for _, connection in rega.connections do
		if connection == regb.id then
			n += 1
		end
	end
	if n > 1 then
		return false
	end
	for _, floor in rega.floors do
		if floor == regb.id then
			return false
		end
	end
	return true
end

const function removeAdjacentNeighbors(reg: Region)
	local i = 0
	while i < #reg.connections and #reg.connections > 1 do
		const ni = (i + 1) % #reg.connections
		if reg.connections[i+1] == reg.connections[ni+1] then
			table.remove(reg.connections, i+1)
		else
			i += 1
		end
	end
end

const function replaceNeighbor(reg: Region, oldId: number, newId: number)
	local neiChanged = false
	for i, connection in reg.connections do
		if connection == oldId then
			reg.connections[i] = newId
			neiChanged = true
		end
	end
	for i, floor in reg.floors do
		if floor == oldId then
			reg.floors[i] = newId
		end
	end
	if neiChanged then
		removeAdjacentNeighbors(reg)
	end
end

const function mergeRegions(rega: Region, regb: Region)
	const aid = rega.id
	const bid = regb.id

	const acon = table.clone(rega.connections)
	const bcon = regb.connections

	local insa = -1
	for i = 0, #acon-1 do
		if acon[i+1] == bid then
			insa = i
			break
		end
	end
	if insa == -1 then return false end

	local insb = -1
	for i = 0, #bcon-1 do
		if bcon[i+1] == aid then
			insb = i
			break
		end
	end
	if insb == -1 then return false end
	
	table.clear(rega.connections)
	for i = 0, #acon - 2 do
		table.insert(rega.connections, acon[(insa + 1 + i) % #acon + 1])
	end

	for i = 0, #bcon - 2 do
		table.insert(rega.connections, bcon[(insb + 1 + i) % #bcon + 1])
	end
	
	removeAdjacentNeighbors(rega)

	for _, floor in regb.floors do
		addUniqueFloorRegion(rega, floor)
	end

	rega.spanCount += regb.spanCount
	regb.spanCount = 0
	table.clear(regb.connections)
	return true
end

const function mergeAndFilterRegions(minRegionArea: number, mergeRegionSize: number, compactHeightfield: Types.CompactHeightfield, sourceRegion: {number}, overlaps: {number})
	const width = compactHeightfield.width
	const height = compactHeightfield.height
	const cells = compactHeightfield.cells
	const areas = compactHeightfield.areas

	const nreg = compactHeightfield.maxRegions+1
	const regions: {Region} = table.create(nreg) :: {Region}

	for i = 1, nreg do
		regions[i] = newRegion(i-1)
	end

	for y = 0, height-1 do
		for x = 0, width-1 do
			const cell = cells[x + y * width + 1]
			if not cell then
				continue
			end
			for index = cell.index, cell.index + cell.count - 1 do
				const r = sourceRegion[index]
				if r == NULL_REGION or r >= nreg then
					continue
				end
				const reg = regions[r+1]
				reg.spanCount += 1

				for j = cell.index, cell.index + cell.count - 1 do
					if index == j then continue end
					const floorId = sourceRegion[j]
					if floorId == NULL_REGION or floorId >= nreg then continue end
					if floorId == r then reg.overlap = true end
					addUniqueFloorRegion(reg, floorId)
				end

				if #reg.connections > 0 then
					continue
				end

				reg.areaType = areas[index]

				local ndir = -1
				for dir = 0, 3 do
					if isSolidEdge(compactHeightfield, sourceRegion, x, y, index, dir) then
						ndir = dir
						break
					end
				end

				if ndir ~= -1 then
					walkContour(x, y, index, ndir, compactHeightfield, sourceRegion, reg.connections)
				end
			end
		end
	end

	const stack = table.create(32, 0)
	const trace = table.create(32, 0)
	for i = 0, nreg-1 do
		const reg = regions[i+1]
		if reg.id == NULL_REGION or bit32.band(reg.id, BORDER_REGION) ~= 0 then
			continue
		end
		if reg.spanCount == 0 then
			continue
		end
		if reg.visited then
			continue
		end

		local connectsToBorder = false
		local spanCount = 0
		table.clear(stack)
		table.clear(trace)

		reg.visited = true
		table.insert(stack, i)

		while #stack > 0 do
			const ri = assert(table.remove(stack))
			const creg = regions[ri+1]
			spanCount += creg.spanCount
			table.insert(trace, ri)

			for j = 1, #creg.connections do
				if bit32.btest(creg.connections[j], BORDER_REGION) then
					connectsToBorder = true
					continue
				end
				const neireg = regions[creg.connections[j]+1]
				if neireg.visited then continue end
				if neireg.id == NULL_REGION or bit32.btest(neireg.id, BORDER_REGION) then
					continue
				end
				table.insert(stack, neireg.id)
				neireg.visited = true
			end
		end

		if spanCount < minRegionArea and not connectsToBorder then
			for j = 1, #trace do
				regions[trace[j]+1].spanCount = 0
				regions[trace[j]+1].id = NULL_REGION
			end
		end
	end

	local mergeCount = 0
	repeat
		mergeCount = 0
		for i = 1, nreg do
			const reg = regions[i]
			if reg.id == 0 or bit32.btest(reg.id, BORDER_REGION) then
				continue
			end
			if reg.overlap then
				continue
			end
			if reg.spanCount == 0 then
				continue
			end
			if reg.spanCount > mergeRegionSize and isRegionConnectedToBorder(reg) then
				continue
			end

			local smallest = 0xffffffff
			local mergeId = reg.id
			for j = 1, #reg.connections do
				if bit32.btest(reg.connections[j], BORDER_REGION) then
					continue
				end
				const mreg = regions[reg.connections[j]+1]
				if mreg.id == NULL_REGION or bit32.btest(mreg.id, BORDER_REGION) or mreg.overlap then continue end
				if mreg.spanCount < smallest and canMergeWithRegion(reg, mreg) and canMergeWithRegion(mreg, reg) then
					smallest = mreg.spanCount
					mergeId = mreg.id
				end 
			end
			if mergeId ~= reg.id then
				const oldId = reg.id
				const target = regions[mergeId+1]
				if mergeRegions(target, reg) then
					for j = 1, nreg do
						if regions[j].id == NULL_REGION or bit32.btest(regions[j].id, BORDER_REGION) then
							continue
						end
						if regions[j].id == oldId then
							regions[j].id = mergeId
						end
						replaceNeighbor(regions[j], oldId, mergeId)
					end
					mergeCount += 1
				end
			end
		end
	until mergeCount <= 0

	for i = 1, nreg do
		regions[i].remap = false
		if regions[i].id == NULL_REGION then
			continue
		end
		if bit32.btest(regions[i].id, BORDER_REGION) then
			continue
		end
		regions[i].remap = true
	end

	local regIdGen = 0
	for i = 1, nreg do
		if not regions[i].remap then
			continue
		end
		const oldId = regions[i].id
		const newId = regIdGen + 1
		regIdGen = newId
		for j = i, nreg do
			if regions[j].id == oldId then
				regions[j].id = newId
				regions[j].remap = false
			end
		end
	end
	compactHeightfield.maxRegions = regIdGen

	for i = 1, compactHeightfield.spanCount do
		if not bit32.btest(sourceRegion[i], BORDER_REGION) then
			sourceRegion[i] = regions[sourceRegion[i]+1].id
		end
	end

	for i = 1, nreg do
		if regions[i].overlap then
			table.insert(overlaps, regions[i].id)
		end
	end
end

const function addUniqueConnection(reg: Region, n: number)
	for i = 1, #reg.connections do
		if reg.connections[i] == n then
			return
		end
	end
	table.insert(reg.connections, n)
end

const function mergeAndFilterLayerRegions(context: Types.BuildContext, minRegionArea: number, maxRegionId: number, compactHeightfield: Types.CompactHeightfield, sourceRegion: {number})
	const width = compactHeightfield.width
	const height = compactHeightfield.height
	const cells = compactHeightfield.cells
	const spans = compactHeightfield.spans
	const areas = compactHeightfield.areas

	const numRegions = maxRegionId + 1

	const regions = table.create(numRegions) :: {Region}
	for i = 1, numRegions do
		regions[i] = newRegion(i-1)
	end

	const lregs: {number} = {}
	for y = 0, height-1 do
		for x = 0, width-1 do
			const cell = cells[x + y * width + 1]
			table.clear(lregs)

			for i = cell.index, cell.index + cell.count - 1 do
				const span = spans[i]
				const area = areas[i]
				const ri = sourceRegion[i]
				if ri == NULL_REGION or ri >= numRegions then
					continue
				end

				const reg = regions[ri+1]
				reg.spanCount += 1
				reg.areaType = area

				reg.yMin = math.min(reg.yMin, span.y)
				reg.yMax = math.max(reg.yMax, span.y)

				table.insert(lregs, ri)

				for dir = 0, 3 do
					if getConnection(span, dir) ~= NOT_CONNECTED then
						const ax = x + getDirOffsetX(dir)
						const ay = y + getDirOffsetY(dir)
						const ai = cells[ax + ay * width + 1].index + getConnection(span, dir)
						const rai = sourceRegion[ai]
						if rai > NULL_REGION and rai < numRegions and rai ~= ri then
							addUniqueConnection(reg, rai)
						end
						if bit32.btest(rai, BORDER_REGION) then
							reg.connectsToBorder = true
						end
					end
				end
			end

			for i = 1, #lregs - 1 do
				for j = i + 1, #lregs do
					if lregs[i] ~= lregs[j] then
						addUniqueFloorRegion(regions[lregs[i]+1], lregs[j])
						addUniqueFloorRegion(regions[lregs[j]+1], lregs[i])
					end
				end
			end
		end
	end

	local layerId = 1
	for i = 1, numRegions do
		regions[i].id = 0
	end

	const stack: {number} = {}
	for i = 2, numRegions do
		const root = regions[i]
		if root.id ~= 0 then
			continue
		end

		root.id = layerId

		table.clear(stack)
		table.insert(stack, i - 1)

		while #stack > 0 do
			const reg = regions[assert(table.remove(stack, 1)) + 1]
			for j = 1, #reg.connections do
				const nei = reg.connections[j]
				const regn = regions[nei+1]
				if regn.id ~= 0 then
					continue
				end
				if reg.areaType ~= regn.areaType then
					continue
				end
				local overlap = false
				for k = 1, #root.floors do
					if root.floors[k] == nei then
						overlap = true
						break
					end
				end
				if overlap then
					continue
				end
				table.insert(stack, nei)
				regn.id = layerId
				for k = 1, #regn.floors do
					addUniqueFloorRegion(root, regn.floors[k])
				end
				root.yMin = math.min(root.yMin, regn.yMin)
				root.yMax = math.max(root.yMax, regn.yMax)
				root.spanCount += regn.spanCount
				regn.spanCount = 0
				root.connectsToBorder = root.connectsToBorder or regn.connectsToBorder
			end
		end

		layerId += 1
	end

	for i = 1, numRegions do
		if regions[i].spanCount > 0 and regions[i].spanCount < minRegionArea and not regions[i].connectsToBorder then
			const removeId = regions[i].id
			for j = 1, numRegions do
				if regions[j].id == removeId then
					regions[j].id = NULL_REGION
				end
			end
		end
	end

	for i = 1, numRegions do
		regions[i].remap = false
		if regions[i].id == NULL_REGION then
			continue
		end
		if bit32.btest(regions[i].id, BORDER_REGION) then
			continue
		end
		regions[i].remap = true
	end

	local regIdGen = 0
	for i = 1, numRegions do
		if not regions[i].remap then
			continue
		end
		const oldId = regions[i].id
		const newId = regIdGen + 1
		regIdGen = newId
		for j = i, numRegions do
			if regions[j].id == oldId then
				regions[j].id = newId
				regions[j].remap = false
			end
		end
	end
	compactHeightfield.maxRegions = regIdGen

	for i = 1, compactHeightfield.spanCount do
		if not bit32.btest(sourceRegion[i], BORDER_REGION) then
			sourceRegion[i] = regions[sourceRegion[i]+1].id
		end
	end
end

function Region.buildRegionsMonotone(context: Types.BuildContext, compactHeightfield: Types.CompactHeightfield, borderSize: number, minRegionArea: number, mergeRegionArea: number)
	context.startTimer('buildRegionsMonotone')
	const width = compactHeightfield.width
	const height = compactHeightfield.height
	const cells = compactHeightfield.cells
	const spans = compactHeightfield.spans
	const areas = compactHeightfield.areas
	local id = 1

	const sourceRegion = table.create(compactHeightfield.spanCount, 0)

	-- Sweeps are destructured to a flat array with offsets for each field.
	-- e.g. `sweeps[index].nei` becomes `sweeps[(index - 1) * sweepSize + _nei]`
	const sweepSize = 4
	const sweeps = table.create(width * height * sweepSize, 0)
	const _rid, _id, _ns, _nei = 1, 2, 3, 4

	if borderSize > 0 then
		const bw = math.min(width, borderSize)
		const bh = math.min(height, borderSize)

		paintRectRegion(0, bw, 0, height, bit32.bor(id, BORDER_REGION), compactHeightfield, sourceRegion)
		id += 1
		paintRectRegion(width - bw, width, 0, height, bit32.bor(id, BORDER_REGION), compactHeightfield, sourceRegion)
		id += 1
		paintRectRegion(0, width, 0, bh, bit32.bor(id, BORDER_REGION), compactHeightfield, sourceRegion)
		id += 1
		paintRectRegion(0, width, height - bh, height, bit32.bor(id, BORDER_REGION), compactHeightfield, sourceRegion)
		id += 1
	end

	compactHeightfield.borderSize = borderSize
	const prev = table.create(256, 0)

	for y = borderSize, height - borderSize - 1 do
		table.clear(prev)
		for i = 1, id+1 do
			prev[i] = 0
		end
		local rid = 1
		for x = borderSize, width - borderSize - 1 do
			const cell = cells[x + y * width + 1]
			for index = cell.index, cell.index+cell.count-1 do
				if areas[index] == NULL_AREA then
					continue
				end
				const span = spans[index]
				local prevId = 0
				if getConnection(span, 0) ~= NOT_CONNECTED then
					const ax = x + getDirOffsetX(0)
					const ay = y + getDirOffsetY(0)
					const ai = cells[ax + ay * width + 1].index + getConnection(span, 0)
					if bit32.band(sourceRegion[ai], BORDER_REGION) == 0 and areas[index] == areas[ai] then
						prevId = sourceRegion[ai]
					end
				end
				if prevId == 0 then
					prevId = rid
					rid += 1
					sweeps[prevId * sweepSize + _rid] = prevId
					sweeps[prevId * sweepSize + _ns] = 0
					sweeps[prevId * sweepSize + _nei] = 0
				end
				if getConnection(span, 3) ~= NOT_CONNECTED then
					const ax = x + getDirOffsetX(3)
					const ay = y + getDirOffsetY(3)
					const ai = cells[ax + ay * width + 1].index + getConnection(span, 3)
					if sourceRegion[ai] ~= 0 and bit32.band(sourceRegion[ai], BORDER_REGION) == 0 and areas[index] == areas[ai] then
						const nr = sourceRegion[ai]
						const prevNei = sweeps[prevId * sweepSize + _nei]
						if prevNei == 0 or prevNei == nr then
							sweeps[prevId * sweepSize + _nei] = nr
							sweeps[prevId * sweepSize + _ns] += 1
							prev[nr] += 1
						else
							sweeps[prevId * sweepSize + _nei] = NULL_NEIGHBOR
						end
					end
				end
				sourceRegion[index] = prevId
			end
		end
		
		for i = 1, rid-1 do
			const sweepBase = i * sweepSize
			const nei = sweeps[sweepBase + _nei]
			const ns = sweeps[sweepBase + _ns]
			if nei ~= NULL_NEIGHBOR and nei ~= 0 and prev[nei] == ns then
				sweeps[sweepBase + _id] = nei
			else
				sweeps[sweepBase + _id] = id
				id += 1
			end
		end
		
		for x = borderSize, width - borderSize - 1 do
			const cell = cells[x + y * width + 1]
			for index = cell.index, cell.index+cell.count-1 do
				if sourceRegion[index] > 0 and sourceRegion[index] < rid then
					sourceRegion[index] = sweeps[sourceRegion[index] * sweepSize + _id]
				end
			end
		end
	end
	
	context.startTimer('mergeAndFilterRegions')
	const overlaps: {number} = {}
	compactHeightfield.maxRegions = id
	mergeAndFilterRegions(minRegionArea, mergeRegionArea, compactHeightfield, sourceRegion, overlaps)
	context.stopTimer('mergeAndFilterRegions')

	for index, span in compactHeightfield.spans do
		span.region = sourceRegion[index]
	end

	context.stopTimer('buildRegionsMonotone')
end

function Region.buildDistanceField(context: Types.BuildContext, compactHeightfield: Types.CompactHeightfield)
	context.startTimer('buildDistanceField')
	const tempDistances = table.create(compactHeightfield.spanCount, 0)
	const distances = compactHeightfield.distances

	const maxDistance = calculateDistanceField(compactHeightfield, compactHeightfield.distances)
	compactHeightfield.maxDistance = maxDistance

	boxBlur(compactHeightfield, 1, compactHeightfield.distances, tempDistances)

	for index = 1, compactHeightfield.spanCount do
		distances[index] = tempDistances[index]
	end
	context.stopTimer('buildDistanceField')
end

function Region.buildRegions(context: Types.BuildContext, compactHeightfield: Types.CompactHeightfield, borderSize: number, minRegionArea: number, mergeRegionArea: number)
	context.startTimer('buildRegions')
	const width = compactHeightfield.width
	const height = compactHeightfield.height
	const spans = compactHeightfield.spans

	const sourceRegion = table.create(compactHeightfield.spanCount, NULL_REGION)
	const sourceDistance = table.create(compactHeightfield.spanCount, 0)

	local regionId = 1
	local level = bit32.band((compactHeightfield.maxDistance + 1), bit32.bnot(1))

	const levelStacks: {{LevelStackEntry}} = {}

	for i = 1, NB_STACKS do
		levelStacks[i] = {}
	end

	const stack: {LevelStackEntry} = {}

	if borderSize > 0 then
		const bw = math.min(width, borderSize)
		const bh = math.min(height, borderSize)

		paintRectRegion(0, bw, 0, height, bit32.bor(regionId, BORDER_REGION), compactHeightfield, sourceRegion)
		regionId += 1
		paintRectRegion(width - bw, width, 0, height, bit32.bor(regionId, BORDER_REGION), compactHeightfield, sourceRegion)
		regionId += 1
		paintRectRegion(0, width, 0, bh, bit32.bor(regionId, BORDER_REGION), compactHeightfield, sourceRegion)
		regionId += 1
		paintRectRegion(0, width, height - bh, height, bit32.bor(regionId, BORDER_REGION), compactHeightfield, sourceRegion)
		regionId += 1
	end

	compactHeightfield.borderSize = borderSize

	local sId = 0
	while level > 0 do
		level = if level >= 2 then level - 2 else 0
		sId = sId % NB_STACKS + 1

		if sId == 1 then
			sortCellsByLevel(level, compactHeightfield, sourceRegion, NB_STACKS, levelStacks, 1)
		else
			appendStacks(levelStacks[sId - 1], levelStacks[sId], sourceRegion)
		end

		expandRegions(EXPAND_ITERS, level, compactHeightfield, sourceRegion, sourceDistance, levelStacks[sId], false)

		for index, current in levelStacks[sId] do
			const x = current.x
			const y = current.y
			const i = current.z
			if i >= 1 and sourceRegion[i] == NULL_REGION then
				if floodRegion(x, y, i, level, regionId, compactHeightfield, sourceRegion, sourceDistance, stack) then
					if regionId == 0xffff then
						context.log('error', 'buildRegions: Region ID overflow.')
						context.stopTimer('buildRegions')
						return
					end
					regionId += 1
				end
			end
		end
	end

	expandRegions(EXPAND_ITERS*8, 0, compactHeightfield, sourceRegion, sourceDistance, stack, true)

	context.startTimer('mergeAndFilterRegions')
	const overlaps = {}
	compactHeightfield.maxRegions = regionId
	mergeAndFilterRegions(minRegionArea, mergeRegionArea, compactHeightfield, sourceRegion, overlaps)
	context.stopTimer('mergeAndFilterRegions')

	if #overlaps > 0 then
		context.log('error', 'buildRegions: %d overlapping regions.', #overlaps)
	end

	for index, span in spans do
		span.region = sourceRegion[index]
	end

	context.stopTimer('buildRegions')
end

function Region.buildLayerRegions(
	context: Types.BuildContext,
	compactHeightfield: Types.CompactHeightfield,
	borderSize: number,
	minRegionArea: number
)
	context.startTimer('buildLayerRegions')
	const width = compactHeightfield.width
	const height = compactHeightfield.height
	const cells = compactHeightfield.cells
	const spans = compactHeightfield.spans
	const areas = compactHeightfield.areas
	local id = 1

	const sourceRegion = table.create(compactHeightfield.spanCount, NULL_REGION)

	-- Sweeps are destructured to a flat array with offsets for each field.
	-- e.g. `sweeps[index].nei` becomes `sweeps[(index - 1) * sweepSize + _nei]`
	const sweepSize = 4
	const sweeps = table.create(width * height * sweepSize) :: {number}
	const _rid, _id, _ns, _nei = 1, 2, 3, 4

	if borderSize > 0 then
		const bw = math.min(width, borderSize)
		const bh = math.min(height, borderSize)

		paintRectRegion(0, bw, 0, height, bit32.bor(id, BORDER_REGION), compactHeightfield, sourceRegion)
		id += 1
		paintRectRegion(width - bw, width, 0, height, bit32.bor(id, BORDER_REGION), compactHeightfield, sourceRegion)
		id += 1
		paintRectRegion(0, width, 0, bh, bit32.bor(id, BORDER_REGION), compactHeightfield, sourceRegion)
		id += 1
		paintRectRegion(0, width, height - bh, height, bit32.bor(id, BORDER_REGION), compactHeightfield, sourceRegion)
		id += 1
	end

	compactHeightfield.borderSize = borderSize
	const prev = table.create(256, 0)

	for y = borderSize, height - borderSize - 1 do
		table.clear(prev)
		for i = 1, id+1 do
			prev[i] = 0
		end
		local rid = 1
		for x = borderSize, width - borderSize - 1 do
			const cell = cells[x + y * width + 1]
			for index = cell.index, cell.index + cell.count - 1 do
				if areas[index] == NULL_AREA then
					continue
				end
				const span = spans[index]
				local prevId = 0
				if getConnection(span, 0) ~= NOT_CONNECTED then
					const ax = x + getDirOffsetX(0)
					const ay = y + getDirOffsetY(0)
					const ai = cells[ax + ay * width + 1].index + getConnection(span, 0)
					if bit32.band(sourceRegion[ai], BORDER_REGION) == 0 and areas[index] == areas[ai] then
						prevId = sourceRegion[ai]
					end
				end
				if prevId == 0 then
					prevId = rid
					rid += 1
					sweeps[prevId * sweepSize + _rid] = prevId
					sweeps[prevId * sweepSize + _ns] = 0
					sweeps[prevId * sweepSize + _nei] = 0
				end
				if getConnection(span, 3) ~= NOT_CONNECTED then
					const ax = x + getDirOffsetX(3)
					const ay = y + getDirOffsetY(3)
					const ai = cells[ax + ay * width + 1].index + getConnection(span, 3)
					if sourceRegion[ai] ~= NULL_REGION and bit32.band(sourceRegion[ai], BORDER_REGION) == 0 and areas[index] == areas[ai] then
						const nr = sourceRegion[ai]
						const prevNei = sweeps[prevId * sweepSize + _nei]
						if prevNei == 0 or prevNei == nr then
							sweeps[prevId * sweepSize + _nei] = nr
							sweeps[prevId * sweepSize + _ns] += 1
							prev[nr] += 1
						else
							sweeps[prevId * sweepSize + _nei] = NULL_NEIGHBOR
						end
					end
				end
				sourceRegion[index] = prevId
			end
		end

		for i = 1, rid-1 do
			const sweepBase = i * sweepSize
			const nei = sweeps[sweepBase + _nei]
			const ns = sweeps[sweepBase + _ns]
			if nei ~= NULL_NEIGHBOR and nei ~= 0 and prev[nei] == ns then
				sweeps[sweepBase + _id] = nei
			else
				sweeps[sweepBase + _id] = id
				id += 1
			end
		end

		for x = borderSize, width - borderSize - 1 do
			const cell = cells[x + y * width + 1]
			for index = cell.index, cell.index + cell.count - 1 do
				if sourceRegion[index] > 0 and sourceRegion[index] < rid then
					sourceRegion[index] = sweeps[sourceRegion[index] * sweepSize + _id]
				end
			end
		end
	end

	context.startTimer('mergeAndFilterLayerRegions')
	compactHeightfield.maxRegions = id
	mergeAndFilterLayerRegions(context, minRegionArea, compactHeightfield.maxRegions, compactHeightfield, sourceRegion)
	context.stopTimer('mergeAndFilterLayerRegions')

	for index, span in spans do
		span.region = sourceRegion[index]
	end

	context.stopTimer('buildLayerRegions')
end

return table.freeze(Region)