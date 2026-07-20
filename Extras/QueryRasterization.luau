--!strict
const Navcast = require('../Navcast')
const SpanHelpers = require('./SpanHelpers')

const AddSpan = SpanHelpers.AddSpanMergeHigher

const QueryRasterization = {}

const function ComputeAabb(cframe: CFrame, halfSize: Vector3): (Vector3, Vector3)
	const pos = cframe.Position
	const sx, sy, sz = halfSize.X, halfSize.Y, halfSize.Z
	const ws = cframe.XVector:Abs() * sx + cframe.YVector:Abs() * sy + cframe.ZVector:Abs() * sz
	return pos - ws, pos + ws
end

const function IsVecFinite(vec: Vector3): boolean
	return math.isfinite(vec.X) and math.isfinite(vec.Y) and math.isfinite(vec.Z)
end

function QueryRasterization.BlockcastRasterize(
	context: Navcast.BuildContext,
	worldRoot: WorldRoot,
	heightfield: Navcast.Heightfield,
	baseParts: {BasePart},
	basePartAreaIds: {number},
	flagMergeThreshold: number
)
	const heightfieldMinBounds = heightfield.boundsMin :: any
	const heightfieldMaxBounds = heightfield.boundsMax :: any
	const cellSize, cellHeight = heightfield.cellSize, heightfield.cellHeight
	const inverseCellSize = 1 / cellSize
	const inverseCellHeight = 1 / cellHeight
	const h = heightfield.height
	const w = heightfield.width

	const raycastParams = RaycastParams.new()
	raycastParams.RespectCanCollide = true

	if worldRoot:IsA('Workspace') then
		raycastParams.ExcludeInstances = {worldRoot.Terrain}
	end

	const blockcastSize = Vector3.new(cellSize, cellHeight, cellSize)

	for index, basePart in baseParts do
		raycastParams.IncludeInstances = {basePart}
		const boundsMin, boundsMax = ComputeAabb(basePart.CFrame, basePart.Size * 0.5)
		const areaId = basePartAreaIds[index]

		const by = heightfieldMaxBounds.Y - heightfieldMinBounds.Y
		const z0 = math.clamp(math.floor((boundsMin.Z - heightfieldMinBounds.Z) * inverseCellSize), -1, h - 1)
		const z1 = math.clamp(math.floor((boundsMax.Z - heightfieldMinBounds.Z) * inverseCellSize), 0, h - 1)

		const x0 = math.clamp(math.floor((boundsMin.X - heightfieldMinBounds.X) * inverseCellSize), -1, w - 1)
		const x1 = math.clamp(math.floor((boundsMax.X - heightfieldMinBounds.X) * inverseCellSize), 0, w - 1)
		
		const SPAN_MAX_HEIGHT = Navcast.SPAN_MAX_HEIGHT

		for z = z0, z1 do
			if z < 0 then
				continue
			end
			const queryZ = heightfieldMinBounds.Z + (z + 0.5) * cellSize
			for x = x0, x1 do
				if x < 0 then
					continue
				end
				const queryX = heightfieldMinBounds.X + (x + 0.5) * cellSize
				const queryTop = Vector3.new(queryX, boundsMax.Y + cellHeight, queryZ)
				const queryBottom = Vector3.new(queryX, boundsMin.Y - cellHeight, queryZ)
				const topCast = worldRoot:Blockcast(
					CFrame.new(queryTop),
					blockcastSize,
					(queryBottom - queryTop),
					raycastParams
				)
				if topCast ~= nil then
					local spanMax
					-- Blockcasts (and perhaps other casts) have a bug where the result position can be (NAN,NAN,NAN).
					-- This seems to occur with MeshParts that have messy collision.
					if IsVecFinite(topCast.Position) then
						spanMax = topCast.Position.Y
					elseif math.isfinite(topCast.Distance) then
						-- Use distance if available in case of non-finite vector.
						-- Should cell height be subtracted from distance?
						spanMax = (queryTop + (queryBottom - queryTop).Unit * topCast.Distance).Y
					else
						continue
					end

					const bottomCast = worldRoot:Blockcast(
						CFrame.new(queryBottom),
						blockcastSize,
						(queryTop - queryBottom),
						raycastParams
					)

					if bottomCast ~= nil then
						local spanMin
						if IsVecFinite(bottomCast.Position) then
							spanMin = bottomCast.Position.Y
						elseif math.isfinite(bottomCast.Distance) then
							spanMin = (queryBottom + (queryTop - queryBottom).Unit * bottomCast.Distance).Y
						else
							continue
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
		end
	end
end

return table.freeze(QueryRasterization)