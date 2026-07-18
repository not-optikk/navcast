--!strict
const Navcast = require('../Navcast')
const SpanHelpers = require('./SpanHelpers')

const SPAN_MAX_HEIGHT = Navcast.SPAN_MAX_HEIGHT
const AddSpan = SpanHelpers.AddSpanMergeHigher

const VolumeRasterization = {}

const function OverlapBounds(
	aMin: Vector3, aMax: Vector3, bMin: Vector3, bMax: Vector3
): boolean
	return
		aMin.X <= bMax.X and aMax.X >= bMin.X and
		aMin.Y <= bMax.Y and aMax.Y >= bMin.Y and
		aMin.Z <= bMax.Z and aMax.Z >= bMin.Z
end

const function ComputeAabb(cframe: CFrame, halfSize: Vector3): (Vector3, Vector3)
	const pos = cframe.Position
	const sx, sy, sz = halfSize.X, halfSize.Y, halfSize.Z
	const ws = cframe.XVector:Abs() * sx + cframe.YVector:Abs() * sy + cframe.ZVector:Abs() * sz
	return pos - ws, pos + ws
end

const function ClipPolyX(
	inVerts: {Vector3},
	inVertsCount: number,
	outVerts: {Vector3},
	axisOffset: number,
	keepGreater: boolean
)
	if inVertsCount == 0 then
		return 0
	end

	local outCount = 0
	local vertB = inVerts[inVertsCount]
	local deltaB = vertB.X - axisOffset
	local insideB = if keepGreater then deltaB >= 0 else deltaB <= 0

	for i = 1, inVertsCount do
		const vertA = inVerts[i]
		const deltaA = vertA.X - axisOffset
		const insideA = if keepGreater then deltaA >= 0 else deltaA <= 0

		if insideA ~= insideB then
			const s = deltaB / (deltaB - deltaA)
			outCount += 1
			outVerts[outCount] = vertB + (vertA - vertB) * s
		end

		if insideA then
			outCount += 1
			outVerts[outCount] = vertA
		end

		vertB = vertA
		deltaB = deltaA
		insideB = insideA
	end

	return outCount
end

const function ClipPolyZ(
	inVerts: {Vector3},
	inVertsCount: number,
	outVerts: {Vector3},
	axisOffset: number,
	keepGreater: boolean
)
	if inVertsCount == 0 then
		return 0
	end

	local outCount = 0
	local vertB = inVerts[inVertsCount]
	local deltaB = vertB.Z - axisOffset
	local insideB = if keepGreater then deltaB >= 0 else deltaB <= 0

	for i = 1, inVertsCount do
		const vertA = inVerts[i]
		const deltaA = vertA.Z - axisOffset
		const insideA = if keepGreater then deltaA >= 0 else deltaA <= 0

		if insideA ~= insideB then
			const s = deltaB / (deltaB - deltaA)
			outCount += 1
			outVerts[outCount] = vertB + (vertA - vertB) * s
		end

		if insideA then
			outCount += 1
			outVerts[outCount] = vertA
		end

		vertB = vertA
		deltaB = deltaA
		insideB = insideA
	end

	return outCount
end

const _RasterizeBox_Faces = table.create(24, Vector3.zero)
const _RasterizeBox_InVerts = table.create(7, Vector3.zero)
const _RasterizeBox_OutVerts0 = table.create(7, Vector3.zero)
const _RasterizeBox_OutVerts1 = table.create(7, Vector3.zero)
const _RasterizeBox_OutVerts2 = table.create(42, Vector3.zero)
const _RasterizeBox_OutVerts2Counts = table.create(6, 0)

const function RasterizeBox(
	heightfield: Navcast.Heightfield,
	center: CFrame, halfExtents: Vector3,
	areaId: number,
	heightfieldMinBounds: Vector3, heightfieldMaxBounds: Vector3,
	cellSize: number,
	inverseCellSize: number,
	inverseCellHeight: number,
	flagMergeThreshold: number
)
	local min, max = ComputeAabb(center, halfExtents)
	const pos = center.Position
	const right = center.XVector * halfExtents.X
	const up = center.YVector * halfExtents.Y
	const back = center.ZVector * halfExtents.Z

	if not OverlapBounds(min, max, heightfieldMinBounds, heightfieldMaxBounds)
	then
		return
	end

	const w = heightfield.width
	const h = heightfield.height
	const by = heightfieldMaxBounds.Y - heightfieldMinBounds.Y
	const z0 = math.clamp(math.floor((min.Z - heightfieldMinBounds.Z) * inverseCellSize), -1, h - 1)
	const z1 = math.clamp(math.floor((max.Z - heightfieldMinBounds.Z) * inverseCellSize), 0, h - 1)

	const c1 = pos - right - up - back
	const c2 = pos + right - up - back
	const c3 = pos + right + up - back
	const c4 = pos - right + up - back
	const c5 = pos - right - up + back
	const c6 = pos + right - up + back
	const c7 = pos + right + up + back
	const c8 = pos - right + up + back

	const faces = _RasterizeBox_Faces
	faces[1] = c1; faces[2] = c2; faces[3] = c3; faces[4] = c4;
	faces[5] = c5; faces[6] = c8; faces[7] = c7; faces[8] = c6;
	faces[9] = c1; faces[10] = c5; faces[11] = c6; faces[12] = c2;
	faces[13] = c4; faces[14] = c3; faces[15] = c7; faces[16] = c8;
	faces[17] = c1; faces[18] = c4; faces[19] = c8; faces[20] = c5;
	faces[21] = c2; faces[22] = c6; faces[23] = c7; faces[24] = c3

	local inVerts = _RasterizeBox_InVerts
	local outVerts0 = _RasterizeBox_OutVerts0
	local outVerts1 = _RasterizeBox_OutVerts1
	const outVerts2 = _RasterizeBox_OutVerts2
	const outVerts2Counts = _RasterizeBox_OutVerts2Counts

	for z = z0, z1 do
		if z < 0 then
			continue
		end
		const cellMinZ = heightfieldMinBounds.Z + z * cellSize
		const cellMaxZ = cellMinZ + cellSize

		local minX, maxX = math.huge, -math.huge

		for face = 0, 5 do
			const base = face * 4
			const outBase = face * 7
			inVerts[1], inVerts[2], inVerts[3], inVerts[4] = faces[base+1], faces[base+2], faces[base+3], faces[base+4]
			local count = ClipPolyZ(inVerts, 4, outVerts0, cellMinZ, true)
			if count > 0 then
				count = ClipPolyZ(outVerts0, count, outVerts1, cellMaxZ, false)
			end
			for outOffset = 1, count do
				local vert = outVerts1[outOffset]
				minX = math.min(minX, vert.X)
				maxX = math.max(maxX, vert.X)
				outVerts2[outBase + outOffset] = vert
			end
			outVerts2Counts[face+1] = count
		end

		local x0 = math.floor((minX - heightfieldMinBounds.X) * inverseCellSize)
		local x1 = math.floor((maxX - heightfieldMinBounds.X) * inverseCellSize)

		x0 = math.clamp(x0, -1, w - 1)
		x1 = math.clamp(x1, 0, w - 1)

		for x = x0, x1 do
			if x < 0 then
				continue
			end
			const cellMinX = heightfieldMinBounds.X + x * cellSize
			const cellMaxX = cellMinX + cellSize
			local spanMin = math.huge
			local spanMax = -math.huge

			for face = 0, 5 do
				const base = face * 7
				const rowCount = outVerts2Counts[face+1]
				if rowCount == 0 then
					continue
				end
				table.move(outVerts2, base+1, base+rowCount, 1, inVerts)
				local count = ClipPolyX(inVerts, rowCount, outVerts0, cellMinX, true)
				if count > 0 then
					count = ClipPolyX(outVerts0, count, outVerts1, cellMaxX, false)
				end
				for i = 1, count do
					const y = outVerts1[i].Y
					spanMin = math.min(spanMin, y)
					spanMax = math.max(spanMax, y)
				end
			end

			if spanMax > spanMin then
				spanMin -= heightfieldMinBounds.Y
				spanMax -= heightfieldMinBounds.Y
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
				AddSpan(heightfield, x, z, spanMinCellIndex, spanMaxCellIndex, areaId, flagMergeThreshold)
			end
		end
	end
end

const function RasterizeSphere(
	heightfield: Navcast.Heightfield,
	center: Vector3, radius: number,
	areaId: number,
	heightfieldMinBounds: Vector3, heightfieldMaxBounds: Vector3,
	cellSize: number,
	inverseCellSize: number,
	inverseCellHeight: number,
	flagMergeThreshold: number
)
	const radiusExtents = Vector3.new(radius, radius, radius)
	local min = center - radiusExtents
	local max = center + radiusExtents

	if not OverlapBounds(min, max, heightfieldMinBounds, heightfieldMaxBounds) then
		return
	end

	const w = heightfield.width
	const h = heightfield.height
	const by = heightfieldMaxBounds.Y - heightfieldMinBounds.Y
	const centerX = center.X
	const centerY = center.Y
	const centerZ = center.Z
	const radiusSquared = radius * radius

	const x0 = math.clamp(math.floor((min.X - heightfieldMinBounds.X) * inverseCellSize), 0, w - 1)
	const x1 = math.clamp(math.floor((max.X - heightfieldMinBounds.X) * inverseCellSize), 0, w - 1)
	const z0 = math.clamp(math.floor((min.Z - heightfieldMinBounds.Z) * inverseCellSize), 0, h - 1)
	const z1 = math.clamp(math.floor((max.Z - heightfieldMinBounds.Z) * inverseCellSize), 0, h - 1)

	for z = z0, z1 do
		const cellMinZ = heightfieldMinBounds.Z + z * cellSize
		const cellMaxZ = cellMinZ + cellSize
		const nearestZ = math.clamp(centerZ, cellMinZ, cellMaxZ)
		const deltaZ = nearestZ - centerZ
		const deltaZSquared = deltaZ * deltaZ
		for x = x0, x1 do
			const cellMinX = heightfieldMinBounds.X + x * cellSize
			const cellMaxX = cellMinX + cellSize
			const nearestX = math.clamp(centerX, cellMinX, cellMaxX)
			const deltaX = nearestX - centerX
			const horizontalSquared = deltaX * deltaX + deltaZSquared
			if horizontalSquared >= radiusSquared then
				continue
			end

			const halfHeight = math.sqrt(radiusSquared - horizontalSquared)
			local spanMin = (centerY - halfHeight) - heightfieldMinBounds.Y
			local spanMax = (centerY + halfHeight) - heightfieldMinBounds.Y
			if spanMax < 0 or spanMin > by then
				continue
			end
			if spanMin < 0 then
				spanMin = 0
			end
			if spanMax > by then
				spanMax = by
			end

			const spanMinCellIndex = math.clamp(math.floor(spanMin * inverseCellHeight), 0, SPAN_MAX_HEIGHT)
			const spanMaxCellIndex = math.clamp(math.ceil(spanMax * inverseCellHeight), spanMinCellIndex + 1, SPAN_MAX_HEIGHT)
			AddSpan(heightfield, x, z, spanMinCellIndex, spanMaxCellIndex, areaId, flagMergeThreshold)
		end
	end
end

const CYLINDER_SEGMENTS = 16
const HULL_SCRATCH_SIZE = CYLINDER_SEGMENTS + 8
const HULL_MAX_FACES = CYLINDER_SEGMENTS + 2

const _Hull_Scratch0 = table.create(HULL_SCRATCH_SIZE, Vector3.zero)
const _Hull_Scratch1 = table.create(HULL_SCRATCH_SIZE, Vector3.zero)
const _Hull_InVerts = table.create(HULL_SCRATCH_SIZE, Vector3.zero)
const _Hull_ZClippedCounts = table.create(HULL_MAX_FACES, 0)
const _Hull_ZClipped = table.create(HULL_MAX_FACES) :: {{Vector3}}
for i = 1, HULL_MAX_FACES do
	_Hull_ZClipped[i] = table.create(HULL_SCRATCH_SIZE, Vector3.zero)
end

const function RasterizeConvexHull(
	heightfield: Navcast.Heightfield,
	faces: {{Vector3}},
	faceCount: number,
	min: Vector3, max: Vector3,
	areaId: number,
	heightfieldMinBounds: Vector3, heightfieldMaxBounds: Vector3,
	cellSize: number,
	inverseCellSize: number,
	inverseCellHeight: number,
	flagMergeThreshold: number
)
	if not OverlapBounds(min, max, heightfieldMinBounds, heightfieldMaxBounds) then
		return
	end

	const w = heightfield.width
	const h = heightfield.height
	const by = heightfieldMaxBounds.Y - heightfieldMinBounds.Y
	const z0 = math.clamp(math.floor((min.Z - heightfieldMinBounds.Z) * inverseCellSize), -1, h - 1)
	const z1 = math.clamp(math.floor((max.Z - heightfieldMinBounds.Z) * inverseCellSize), 0, h - 1)

	const scratch0 = _Hull_Scratch0
	const scratch1 = _Hull_Scratch1
	const inVerts = _Hull_InVerts
	const zClipped = _Hull_ZClipped
	const zClippedCounts = _Hull_ZClippedCounts

	for z = z0, z1 do
		if z < 0 then
			continue
		end
		const cellMinZ = heightfieldMinBounds.Z + z * cellSize
		const cellMaxZ = cellMinZ + cellSize

		local minX, maxX = math.huge, -math.huge

		for face = 1, faceCount do
			const polygon = faces[face]
			const vertexCount = #polygon
			table.move(polygon, 1, vertexCount, 1, inVerts)
			local count = ClipPolyZ(inVerts, vertexCount, scratch0, cellMinZ, true)
			if count > 0 then
				count = ClipPolyZ(scratch0, count, scratch1, cellMaxZ, false)
			end
			const buffer = zClipped[face]
			for i = 1, count do
				const vert = scratch1[i]
				buffer[i] = vert
				minX = math.min(minX, vert.X)
				maxX = math.max(maxX, vert.X)
			end
			zClippedCounts[face] = count
		end

		if minX > maxX then
			continue
		end

		local x0 = math.clamp(math.floor((minX - heightfieldMinBounds.X) * inverseCellSize), -1, w - 1)
		local x1 = math.clamp(math.floor((maxX - heightfieldMinBounds.X) * inverseCellSize), 0, w - 1)

		for x = x0, x1 do
			if x < 0 then
				continue
			end
			const cellMinX = heightfieldMinBounds.X + x * cellSize
			const cellMaxX = cellMinX + cellSize
			local spanMin = math.huge
			local spanMax = -math.huge

			for face = 1, faceCount do
				const rowCount = zClippedCounts[face]
				if rowCount == 0 then
					continue
				end
				table.move(zClipped[face], 1, rowCount, 1, inVerts)
				local count = ClipPolyX(inVerts, rowCount, scratch0, cellMinX, true)
				if count > 0 then
					count = ClipPolyX(scratch0, count, scratch1, cellMaxX, false)
				end
				for i = 1, count do
					const y = scratch1[i].Y
					spanMin = math.min(spanMin, y)
					spanMax = math.max(spanMax, y)
				end
			end

			if spanMax > spanMin then
				spanMin -= heightfieldMinBounds.Y
				spanMax -= heightfieldMinBounds.Y
				if spanMax < 0 or spanMin > by then
					continue
				end
				if spanMin < 0 then
					spanMin = 0
				end
				if spanMax > by then
					spanMax = by
				end

				const spanMinCellIndex = math.clamp(math.floor(spanMin * inverseCellHeight), 0, SPAN_MAX_HEIGHT)
				const spanMaxCellIndex = math.clamp(math.ceil(spanMax * inverseCellHeight), spanMinCellIndex + 1, SPAN_MAX_HEIGHT)
				AddSpan(heightfield, x, z, spanMinCellIndex, spanMaxCellIndex, areaId, flagMergeThreshold)
			end
		end
	end
end

const _CylinderCos = table.create(CYLINDER_SEGMENTS, 0)
const _CylinderSin = table.create(CYLINDER_SEGMENTS, 0)
for k = 1, CYLINDER_SEGMENTS do
	const angle = (k - 1) / CYLINDER_SEGMENTS * math.pi * 2
	_CylinderCos[k] = math.cos(angle)
	_CylinderSin[k] = math.sin(angle)
end

const _CylinderFront = table.create(CYLINDER_SEGMENTS, Vector3.zero)
const _CylinderBack = table.create(CYLINDER_SEGMENTS, Vector3.zero)
const _CylinderFaces = table.create(CYLINDER_SEGMENTS + 2) :: {{Vector3}}
for i = 1, CYLINDER_SEGMENTS do
	_CylinderFaces[i] = table.create(4, Vector3.zero)
end
_CylinderFaces[CYLINDER_SEGMENTS + 1] = table.create(CYLINDER_SEGMENTS, Vector3.zero)
_CylinderFaces[CYLINDER_SEGMENTS + 2] = table.create(CYLINDER_SEGMENTS, Vector3.zero)

const function RasterizeCylinder(
	heightfield: Navcast.Heightfield,
	center: CFrame, halfExtents: Vector3,
	areaId: number,
	heightfieldMinBounds: Vector3, heightfieldMaxBounds: Vector3,
	cellSize: number,
	inverseCellSize: number,
	inverseCellHeight: number,
	flagMergeThreshold: number
)
	const min, max = ComputeAabb(center, halfExtents)
	const pos = center.Position
	const axisOffset = center.XVector * halfExtents.X
	const yAxis = center.YVector
	const zAxis = center.ZVector
	const radiusY = halfExtents.Y
	const radiusZ = halfExtents.Z

	const front = _CylinderFront
	const back = _CylinderBack
	for k = 1, CYLINDER_SEGMENTS do
		const offset = yAxis * (_CylinderCos[k] * radiusY) + zAxis * (_CylinderSin[k] * radiusZ)
		front[k] = pos + axisOffset + offset
		back[k] = pos - axisOffset + offset
	end

	const faces = _CylinderFaces
	for k = 1, CYLINDER_SEGMENTS do
		const nextK = if k == CYLINDER_SEGMENTS then 1 else k + 1
		const quad = faces[k]
		quad[1] = front[k]
		quad[2] = front[nextK]
		quad[3] = back[nextK]
		quad[4] = back[k]
	end

	const frontCap = faces[CYLINDER_SEGMENTS + 1]
	const backCap = faces[CYLINDER_SEGMENTS + 2]
	for k = 1, CYLINDER_SEGMENTS do
		frontCap[k] = front[k]
		backCap[k] = back[k]
	end

	RasterizeConvexHull(
		heightfield, faces, CYLINDER_SEGMENTS + 2, min, max, areaId,
		heightfieldMinBounds, heightfieldMaxBounds,
		cellSize, inverseCellSize, inverseCellHeight, flagMergeThreshold
	)
end

const _WedgeCapRight = table.create(3, Vector3.zero)
const _WedgeCapLeft = table.create(3, Vector3.zero)
const _WedgeBottom = table.create(4, Vector3.zero)
const _WedgeBack = table.create(4, Vector3.zero)
const _WedgeSlope = table.create(4, Vector3.zero)
const _WedgeFaces = {_WedgeCapRight, _WedgeCapLeft, _WedgeBottom, _WedgeBack, _WedgeSlope}

const function RasterizeWedge(
	heightfield: Navcast.Heightfield,
	center: CFrame, halfExtents: Vector3,
	areaId: number,
	heightfieldMinBounds: Vector3, heightfieldMaxBounds: Vector3,
	cellSize: number,
	inverseCellSize: number,
	inverseCellHeight: number,
	flagMergeThreshold: number
)
	const min, max = ComputeAabb(center, halfExtents)
	const pos = center.Position
	const right = center.XVector * halfExtents.X
	const up = center.YVector * halfExtents.Y
	const back = center.ZVector * halfExtents.Z

	const bottomFrontRight = pos + right - up - back
	const bottomBackRight = pos + right - up + back
	const topBackRight = pos + right + up + back
	const bottomFrontLeft = pos - right - up - back
	const bottomBackLeft = pos - right - up + back
	const topBackLeft = pos - right + up + back

	const capRight = _WedgeCapRight
	capRight[1] = bottomFrontRight; capRight[2] = bottomBackRight; capRight[3] = topBackRight
	const capLeft = _WedgeCapLeft
	capLeft[1] = bottomFrontLeft; capLeft[2] = bottomBackLeft; capLeft[3] = topBackLeft
	const bottom = _WedgeBottom
	bottom[1] = bottomFrontRight; bottom[2] = bottomBackRight; bottom[3] = bottomBackLeft; bottom[4] = bottomFrontLeft
	const backFace = _WedgeBack
	backFace[1] = bottomBackRight; backFace[2] = topBackRight; backFace[3] = topBackLeft; backFace[4] = bottomBackLeft
	const slope = _WedgeSlope
	slope[1] = bottomFrontRight; slope[2] = topBackRight; slope[3] = topBackLeft; slope[4] = bottomFrontLeft

	RasterizeConvexHull(
		heightfield, _WedgeFaces, 5, min, max, areaId,
		heightfieldMinBounds, heightfieldMaxBounds,
		cellSize, inverseCellSize, inverseCellHeight, flagMergeThreshold
	)
end

const _CornerWedgeBottom = table.create(4, Vector3.zero)
const _CornerWedgeSideX = table.create(3, Vector3.zero)
const _CornerWedgeSideZ = table.create(3, Vector3.zero)
const _CornerWedgeSlopeX = table.create(3, Vector3.zero)
const _CornerWedgeSlopeZ = table.create(3, Vector3.zero)
const _CornerWedgeFaces = {
	_CornerWedgeBottom, _CornerWedgeSideX, _CornerWedgeSideZ, _CornerWedgeSlopeX, _CornerWedgeSlopeZ
}

const function RasterizeCornerWedge(
	heightfield: Navcast.Heightfield,
	center: CFrame, halfExtents: Vector3,
	areaId: number,
	heightfieldMinBounds: Vector3, heightfieldMaxBounds: Vector3,
	cellSize: number,
	inverseCellSize: number,
	inverseCellHeight: number,
	flagMergeThreshold: number
)
	const min, max = ComputeAabb(center, halfExtents)
	const pos = center.Position
	const right = center.XVector * halfExtents.X
	const up = center.YVector * halfExtents.Y
	const back = center.ZVector * halfExtents.Z

	const cornerFrontLeft = pos - right - up - back
	const cornerFrontRight = pos + right - up - back
	const cornerBackRight = pos + right - up + back
	const cornerBackLeft = pos - right - up + back
	const apex = pos + right + up - back

	const bottom = _CornerWedgeBottom
	bottom[1] = cornerFrontLeft; bottom[2] = cornerFrontRight; bottom[3] = cornerBackRight; bottom[4] = cornerBackLeft
	const sideX = _CornerWedgeSideX
	sideX[1] = cornerFrontRight; sideX[2] = cornerBackRight; sideX[3] = apex
	const sideZ = _CornerWedgeSideZ
	sideZ[1] = cornerBackLeft; sideZ[2] = cornerBackRight; sideZ[3] = apex
	const slopeX = _CornerWedgeSlopeX
	slopeX[1] = cornerFrontLeft; slopeX[2] = cornerFrontRight; slopeX[3] = apex
	const slopeZ = _CornerWedgeSlopeZ
	slopeZ[1] = cornerFrontLeft; slopeZ[2] = cornerBackLeft; slopeZ[3] = apex

	RasterizeConvexHull(
		heightfield, _CornerWedgeFaces, 5, min, max, areaId,
		heightfieldMinBounds, heightfieldMaxBounds,
		cellSize, inverseCellSize, inverseCellHeight, flagMergeThreshold
	)
end

function VolumeRasterization.RasterizeBoxes(
	context: Navcast.BuildContext,
	heightfield: Navcast.Heightfield,
	cframes: {CFrame},
	halfExtents: {Vector3},
	boxAreaIds: {number},
	flagMergeThreshold: number
)
	const cellSize = heightfield.cellSize
	const inverseCellSize = 1 / cellSize
	const inverseCellHeight = 1 / heightfield.cellHeight
	const numBoxes = #cframes
	const heightfieldMinBounds = heightfield.boundsMin
	const heightfieldMaxBounds = heightfield.boundsMax

	assert(numBoxes == #halfExtents)
	assert(numBoxes == #boxAreaIds)

	context.startTimer('RasterizeBoxes')
	for index = 1, numBoxes do
		RasterizeBox(
			heightfield,
			cframes[index],
			halfExtents[index],
			boxAreaIds[index],
			heightfieldMinBounds :: any,
			heightfieldMaxBounds :: any,
			cellSize,
			inverseCellSize,
			inverseCellHeight,
			flagMergeThreshold
		)
	end
	context.stopTimer('RasterizeBoxes')
end

function VolumeRasterization.RasterizeSpheres(
	context: Navcast.BuildContext,
	heightfield: Navcast.Heightfield,
	centers: {Vector3},
	radii: {number},
	sphereAreaIds: {number},
	flagMergeThreshold: number
)
	const cellSize = heightfield.cellSize
	const inverseCellSize = 1 / cellSize
	const inverseCellHeight = 1 / heightfield.cellHeight
	const numSpheres = #centers
	const heightfieldMinBounds = heightfield.boundsMin
	const heightfieldMaxBounds = heightfield.boundsMax

	assert(numSpheres == #radii)
	assert(numSpheres == #sphereAreaIds)

	context.startTimer('RasterizeSpheres')
	for index = 1, numSpheres do
		RasterizeSphere(
			heightfield,
			centers[index],
			radii[index],
			sphereAreaIds[index],
			heightfieldMinBounds :: any,
			heightfieldMaxBounds :: any,
			cellSize,
			inverseCellSize,
			inverseCellHeight,
			flagMergeThreshold
		)
	end
	context.stopTimer('RasterizeSpheres')
end

function VolumeRasterization.RasterizeCylinders(
	context: Navcast.BuildContext,
	heightfield: Navcast.Heightfield,
	cframes: {CFrame},
	halfExtents: {Vector3},
	cylinderAreaIds: {number},
	flagMergeThreshold: number
)
	const cellSize = heightfield.cellSize
	const inverseCellSize = 1 / cellSize
	const inverseCellHeight = 1 / heightfield.cellHeight
	const numCylinders = #cframes
	const heightfieldMinBounds = heightfield.boundsMin
	const heightfieldMaxBounds = heightfield.boundsMax

	assert(numCylinders == #halfExtents)
	assert(numCylinders == #cylinderAreaIds)

	context.startTimer('RasterizeCylinders')
	for index = 1, numCylinders do
		RasterizeCylinder(
			heightfield,
			cframes[index],
			halfExtents[index],
			cylinderAreaIds[index],
			heightfieldMinBounds :: any,
			heightfieldMaxBounds :: any,
			cellSize,
			inverseCellSize,
			inverseCellHeight,
			flagMergeThreshold
		)
	end
	context.stopTimer('RasterizeCylinders')
end

function VolumeRasterization.RasterizeWedges(
	context: Navcast.BuildContext,
	heightfield: Navcast.Heightfield,
	cframes: {CFrame},
	halfExtents: {Vector3},
	wedgeAreaIds: {number},
	flagMergeThreshold: number
)
	const cellSize = heightfield.cellSize
	const inverseCellSize = 1 / cellSize
	const inverseCellHeight = 1 / heightfield.cellHeight
	const numWedges = #cframes
	const heightfieldMinBounds = heightfield.boundsMin
	const heightfieldMaxBounds = heightfield.boundsMax

	assert(numWedges == #halfExtents)
	assert(numWedges == #wedgeAreaIds)

	context.startTimer('RasterizeWedges')
	for index = 1, numWedges do
		RasterizeWedge(
			heightfield,
			cframes[index],
			halfExtents[index],
			wedgeAreaIds[index],
			heightfieldMinBounds :: any,
			heightfieldMaxBounds :: any,
			cellSize,
			inverseCellSize,
			inverseCellHeight,
			flagMergeThreshold
		)
	end
	context.stopTimer('RasterizeWedges')
end

function VolumeRasterization.RasterizeCornerWedges(
	context: Navcast.BuildContext,
	heightfield: Navcast.Heightfield,
	cframes: {CFrame},
	halfExtents: {Vector3},
	cornerWedgeAreaIds: {number},
	flagMergeThreshold: number
)
	const cellSize = heightfield.cellSize
	const inverseCellSize = 1 / cellSize
	const inverseCellHeight = 1 / heightfield.cellHeight
	const numCornerWedges = #cframes
	const heightfieldMinBounds = heightfield.boundsMin
	const heightfieldMaxBounds = heightfield.boundsMax

	assert(numCornerWedges == #halfExtents)
	assert(numCornerWedges == #cornerWedgeAreaIds)

	context.startTimer('RasterizeCornerWedges')
	for index = 1, numCornerWedges do
		RasterizeCornerWedge(
			heightfield,
			cframes[index],
			halfExtents[index],
			cornerWedgeAreaIds[index],
			heightfieldMinBounds :: any,
			heightfieldMaxBounds :: any,
			cellSize,
			inverseCellSize,
			inverseCellHeight,
			flagMergeThreshold
		)
	end
	context.stopTimer('RasterizeCornerWedges')
end

return table.freeze(VolumeRasterization)