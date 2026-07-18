--!strict
--!native
--!optimize 2
const Types = require('./Types')
const Common = require('./Common')
const SPAN_MAX_HEIGHT, SPANS_PER_POOL =
	Common.SPAN_MAX_HEIGHT, Common.SPANS_PER_POOL

const Rasterizer = {}

const function overlapBounds(
	aMin: vector, aMax: vector, bMin: vector, bMax: vector
): boolean
	return
		aMin.x <= bMax.x and aMax.x >= bMin.x and
		aMin.y <= bMax.y and aMax.y >= bMin.y and
		aMin.z <= bMax.z and aMax.z >= bMin.z
end

const function addSpan(
	heightfield: Types.Heightfield,
	x: number, z: number, min: number, max: number,
	areaId: number, flagMergeThreshold: number
)
	const index = (x + z * heightfield.width) + 1
	local prevSpan: Types.Span
	local curSpan = heightfield.spans[index]
	while curSpan do
		if curSpan.min > max then
			break
		end
		if curSpan.max < min then
			prevSpan = curSpan
			curSpan = curSpan.next
		else
			if curSpan.min < min then
				min = curSpan.min
			end
			if curSpan.max > max then
				max = curSpan.max
			end
			if math.abs(max - curSpan.max) <= flagMergeThreshold then
				areaId = math.max(areaId, curSpan.area)
			end
			const nextSpan = curSpan.next
			const numSpanPool = #heightfield.spanPool
			if numSpanPool < SPANS_PER_POOL then
				heightfield.spanPool[numSpanPool+1] = curSpan
			end
			if prevSpan then
				prevSpan.next = nextSpan
			else
				heightfield.spans[index] = nextSpan
			end
			curSpan = nextSpan
		end
	end

	local newSpan: Types.Span
	if #heightfield.spanPool > 0 then
		newSpan = table.remove(heightfield.spanPool) :: Types.Span
		newSpan.min = min
		newSpan.max = max
		newSpan.area = areaId
	else
		newSpan = {
			min = min,
			max = max,
			area = areaId
		} :: Types.Span
	end
	
	if prevSpan ~= nil then
		newSpan.next = prevSpan.next
		prevSpan.next = newSpan
	else
		newSpan.next = heightfield.spans[index]
		heightfield.spans[index] = newSpan
	end
end

const function dividePolyX(
	inVerts: {vector},
	inVertsCount: number,
	outVerts0: {vector},
	outVerts1: {vector},
	axisOffset: number
): (number, number)
	local outVerts0Count = 0
	local outVerts1Count = 0
	local inVertB = inVertsCount
	local vertB = inVerts[inVertB]
	local deltaB = axisOffset - vertB.x

	for inVertA = 1, inVertsCount do
		const vertA = inVerts[inVertA]
		const deltaA = axisOffset - vertA.x
		if (deltaA >= 0) ~= (deltaB >= 0) then
			const s = deltaB / (deltaB - deltaA)
			const vert = vertB + (vertA - vertB) * s
			outVerts0Count += 1
			outVerts0[outVerts0Count] = vert
			outVerts1Count += 1
			outVerts1[outVerts1Count] = vert
			if deltaA > 0 then
				outVerts0Count += 1
				outVerts0[outVerts0Count] = vertA
			elseif deltaA < 0 then
				outVerts1Count += 1
				outVerts1[outVerts1Count] = vertA
			end
		else
			if deltaA >= 0 then
				outVerts0Count += 1
				outVerts0[outVerts0Count] = vertA
				if deltaA ~= 0 then
					vertB = vertA
					deltaB = deltaA
					continue
				end
			end
			outVerts1Count += 1
			outVerts1[outVerts1Count] = vertA
		end
		vertB = vertA
		deltaB = deltaA
	end
	
	return outVerts0Count, outVerts1Count
end

const function dividePolyZ(
	inVerts: {vector},
	inVertsCount: number,
	outVerts0: {vector},
	outVerts1: {vector},
	axisOffset: number
): (number, number)
	local outVerts0Count = 0
	local outVerts1Count = 0
	local inVertB = inVertsCount
	local vertB = inVerts[inVertB]
	local deltaB = axisOffset - vertB.z

	for inVertA = 1, inVertsCount do
		const vertA = inVerts[inVertA]
		const deltaA = axisOffset - vertA.z
		if (deltaA >= 0) ~= (deltaB >= 0) then
			const s = deltaB / (deltaB - deltaA)
			const vert = vertB + (vertA - vertB) * s
			outVerts0Count += 1
			outVerts0[outVerts0Count] = vert
			outVerts1Count += 1
			outVerts1[outVerts1Count] = vert
			if deltaA > 0 then
				outVerts0Count += 1
				outVerts0[outVerts0Count] = vertA
			elseif deltaA < 0 then
				outVerts1Count += 1
				outVerts1[outVerts1Count] = vertA
			end
		else
			if deltaA >= 0 then
				outVerts0Count += 1
				outVerts0[outVerts0Count] = vertA
				if deltaA ~= 0 then
					vertB = vertA
					deltaB = deltaA
					continue
				end
			end
			outVerts1Count += 1
			outVerts1[outVerts1Count] = vertA
		end
		vertB = vertA
		deltaB = deltaA
	end
	
	return outVerts0Count, outVerts1Count
end

const _rasterizeTri_InVerts: {vector} = table.create(7, vector.zero)
const _rasterizeTri_InRow: {vector} = table.create(7, vector.zero)
const _rasterizeTri_OutVerts0: {vector} = table.create(7, vector.zero)
const _rasterizeTri_OutVerts1: {vector} = table.create(7, vector.zero)
const function rasterizeTri(
	heightfield: Types.Heightfield,
	v0: vector, v1: vector, v2: vector,
	areaId: number,
	heightfieldMinBounds: vector, heightfieldMaxBounds: vector,
	cellSize: number,
	inverseCellSize: number,
	inverseCellHeight: number,
	flagMergeThreshold: number
)
	local triMinBounds = vector.min(v0, v1, v2)
	local triMaxBounds = vector.max(v0, v1, v2)

	if not overlapBounds(triMinBounds, triMaxBounds, heightfieldMinBounds, heightfieldMaxBounds)
	then
		return
	end

	local w = heightfield.width
	local h = heightfield.height
	local by = heightfieldMaxBounds.y - heightfieldMinBounds.y

	local z0 = math.floor((triMinBounds.z - heightfieldMinBounds.z) * inverseCellSize)
	local z1 = math.floor((triMaxBounds.z - heightfieldMinBounds.z) * inverseCellSize)
	z0 = math.clamp(z0, -1, h - 1)
	z1 = math.clamp(z1, 0, h - 1)

	local inVerts = _rasterizeTri_InVerts
	inVerts[1], inVerts[2], inVerts[3] = v0, v1, v2
	local inVertsCount = 3
	local inRow = _rasterizeTri_InRow
	local inRowCount = 0
	local outVerts0 = _rasterizeTri_OutVerts0
	local outVerts0Count = 0
	local outVerts1 = _rasterizeTri_OutVerts1
	local outVerts1Count = 0

	for z = z0, z1 do
		local cellZ = heightfieldMinBounds.z + z * cellSize
		inRowCount, outVerts0Count = dividePolyZ(inVerts, inVertsCount, inRow, outVerts0, cellZ + cellSize)
		inVertsCount, outVerts0Count = outVerts0Count, inVertsCount
		inVerts, outVerts0 = outVerts0, inVerts

		if inRowCount < 3 or z < 0 then
			continue
		end

		local minX = inRow[1].x
		local maxX = inRow[1].x
		for i = 1, inRowCount do
			local vert = inRow[i]
			minX = math.min(minX, vert.x)
			maxX = math.max(maxX, vert.x)
		end

		local x0 = math.floor((minX - heightfieldMinBounds.x) * inverseCellSize)
		local x1 = math.floor((maxX - heightfieldMinBounds.x) * inverseCellSize)

		if x1 < 0 or x0 >= w then
			continue
		end

		x0 = math.clamp(x0, -1, w - 1)
		x1 = math.clamp(x1, 0, w - 1)

		for x = x0, x1 do
			local cx = heightfieldMinBounds.x + x * cellSize
			outVerts0Count, outVerts1Count = dividePolyX(inRow, inRowCount, outVerts0, outVerts1, cx + cellSize)
			inRowCount, outVerts1Count = outVerts1Count, inRowCount
			inRow, outVerts1 = outVerts1, inRow

			if outVerts0Count < 3 or x < 0 then
				continue
			end

			local spanMin = outVerts0[1].y
			local spanMax = outVerts0[1].y
			for i = 1, outVerts0Count do
				local vert = outVerts0[i]
				spanMin = math.min(spanMin, vert.y)
				spanMax = math.max(spanMax, vert.y)
			end

			spanMin -= heightfieldMinBounds.y
			spanMax -= heightfieldMinBounds.y

			if spanMax < 0 or spanMin > by then
				continue
			end

			if spanMin < 0 then
				spanMin = 0
			end
			if spanMax > by then
				spanMax = by
			end

			local spanMinCellIndex = math.clamp(math.floor(spanMin * inverseCellHeight), 0, SPAN_MAX_HEIGHT)
			local spanMaxCellIndex = math.clamp(math.ceil(spanMax * inverseCellHeight), spanMinCellIndex + 1, SPAN_MAX_HEIGHT)

			addSpan(heightfield, x, z, spanMinCellIndex, spanMaxCellIndex, areaId, flagMergeThreshold)
		end
	end
end

function Rasterizer.addSpan(
	context: Types.BuildContext,
	heightfield: Types.Heightfield,
	x: number, z: number, min: number, max: number,
	areaId: number, flagMergeThreshold: number
)
	if min >= max then
		context.log('warning', 'addSpan: Attempted to add a span with zero or negative size.')
		return
	end
	addSpan(heightfield, x, z, min, max, areaId, flagMergeThreshold)
end

function Rasterizer.rasterizeTri(
	context: Types.BuildContext,
	heightfield: Types.Heightfield,
	v0: vector, v1: vector, v2: vector,
	areaId: number, flagMergeThreshold: number
)
	context.startTimer('rasterizeTri')
	const inverseCellSize = 1 / heightfield.cellSize
	const inverseCellHeight = 1 / heightfield.cellHeight

	rasterizeTri(
		heightfield,
		v0, v1, v2,
		areaId,
		heightfield.boundsMin,
		heightfield.boundsMax,
		heightfield.cellSize,
		inverseCellSize,
		inverseCellHeight,
		flagMergeThreshold
	)
	context.stopTimer('rasterizeTri')
end

function Rasterizer.rasterizeTris(
	context: Types.BuildContext,
	heightfield: Types.Heightfield,
	vertices: {vector},
	tris: {number},
	triAreaIds: {number},
	flagMergeThreshold: number
)
	const cellSize = heightfield.cellSize
	const inverseCellSize = 1 / cellSize
	const inverseCellHeight = 1 / heightfield.cellHeight
	const numTris = #tris // 3
	const heightfieldMinBounds = heightfield.boundsMin
	const heightfieldMaxBounds = heightfield.boundsMax

	context.startTimer('rasterizeTris')
	for index = 0, numTris-1 do
		rasterizeTri(
			heightfield,
			vertices[tris[index * 3 + 1]],
			vertices[tris[index * 3 + 2]],
			vertices[tris[index * 3 + 3]],
			triAreaIds[index + 1],
			heightfieldMinBounds,
			heightfieldMaxBounds,
			cellSize,
			inverseCellSize,
			inverseCellHeight,
			flagMergeThreshold
		)
	end
	context.stopTimer('rasterizeTris')
end

return table.freeze(Rasterizer)