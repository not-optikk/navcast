--!strict
const Navcast = require('../Navcast')
const SpanHelpers = require('./SpanHelpers')
const WALKABLE_AREA, SPAN_MAX_HEIGHT = Navcast.WALKABLE_AREA, Navcast.SPAN_MAX_HEIGHT
const AddSpan = SpanHelpers.AddSpanMergeHigher

const TerrainRasterization = {}

const TERRAIN_VOXEL_SIZE = 4
const VOXEL_PROBE_RAYCAST_LENGTH = 2 * TERRAIN_VOXEL_SIZE

function TerrainRasterization.RasterizeTerrain(
	context: Navcast.BuildContext,
	worldRoot: WorldRoot,
	heightfield: Navcast.Heightfield,
	terrain: Terrain,
	regionMin: Vector3,
	regionMax: Vector3,
	materialAreaIds: {[Enum.Material]: number},
	flagMergeThreshold: number
)
	const heightfieldMinBounds = heightfield.boundsMin :: any
	const heightfieldMaxBounds = heightfield.boundsMax :: any
	const cellSize, cellHeight = heightfield.cellSize, heightfield.cellHeight
	const inverseCellSize = 1 / cellSize
	const inverseCellHeight = 1 / cellHeight
	const height = heightfield.height
	const width = heightfield.width
	const boundsHeight = heightfieldMaxBounds.Y - heightfieldMinBounds.Y
	const originX, originY, originZ =
		heightfieldMinBounds.X, heightfieldMinBounds.Y, heightfieldMinBounds.Z

	regionMin = Vector3.min(heightfieldMaxBounds, Vector3.max(heightfieldMinBounds, regionMin))
	regionMax = Vector3.min(heightfieldMaxBounds, Vector3.max(heightfieldMinBounds, regionMax))
	if regionMin == regionMax then
		return
	end

	const region = Region3.new(regionMin, regionMax):ExpandToGrid(TERRAIN_VOXEL_SIZE)
	regionMin = region.CFrame * (-region.Size * 0.5)
	regionMax = region.CFrame * (region.Size * 0.5)

	const raycastParams = RaycastParams.new()
	raycastParams.IncludeInstances = {terrain}

	const materials: {Size: Vector3, [number]: {{Enum.Material}}},
		occupancies: {Size: Vector3, [number]: {{number}}} = terrain:ReadVoxels(region, TERRAIN_VOXEL_SIZE)
	const size = occupancies.Size

	for x = 1, size.X do
		for z = 1, size.Z do
			local y = size.Y
			while y > 0 do
				const occupancy = occupancies[x][y][z]
				const material = materials[x][y][z]
				if occupancy == 0 or material == Enum.Material.Air then
					y -= 1
					continue
				end

				const yMax = y + 1
				while y > 1 do
					const nextOccupancy = occupancies[x][y-1][z]
					const nextMaterial = materials[x][y-1][z]
					-- It would be ideal to split here if the material changes,
					-- but that complicates the surface probing for little in
					-- return.
					if nextOccupancy == 0 or nextMaterial == Enum.Material.Air then
						break
					end
					y -= 1
				end
				y -= 1
				const yMin = y
				const columnMinBounds = regionMin + (Vector3.new(x, yMin, z) - Vector3.one) * TERRAIN_VOXEL_SIZE
				const columnMaxBounds = regionMin + (Vector3.new(x, yMax, z)) * TERRAIN_VOXEL_SIZE

				-- This could probably be simplified later
				const z0 = math.clamp(math.floor((columnMinBounds.Z - heightfieldMinBounds.Z) * inverseCellSize), 0, height - 1)
				const z1 = math.clamp(math.floor((columnMaxBounds.Z - heightfieldMinBounds.Z) * inverseCellSize), 0, height - 1)

				const x0 = math.clamp(math.floor((columnMinBounds.X - heightfieldMinBounds.X) * inverseCellSize), 0, width - 1)
				const x1 = math.clamp(math.floor((columnMaxBounds.X - heightfieldMinBounds.X) * inverseCellSize), 0, width - 1)

				for pz = z0, z1 do
					for px = x0, x1 do
						const rayX = originX + (px + 0.5) * cellSize
						const rayZ = originZ + (pz + 0.5) * cellSize

						local spanMax = -math.huge
						local spanMin = math.huge

						const topRay = worldRoot:Raycast(Vector3.new(rayX, columnMaxBounds.Y, rayZ), -Vector3.yAxis * VOXEL_PROBE_RAYCAST_LENGTH, raycastParams)
						if not topRay then
							continue
						end
						-- You can probe the bottom of the voxel for more
						-- accurate voxelization, but this is double the
						-- raycasts for not very much in return.
						--[[
						const bottomRay = worldRoot:Raycast(Vector3.new(rayX, columnMinBounds.Y, rayZ), Vector3.yAxis * VOXEL_PROBE_RAYCAST_LENGTH, raycastParams)
						if not bottomRay then
							continue
						end
						spanMin = bottomRay.Position.Y
						--]]
						spanMin = math.max(0, columnMinBounds.Y - originY)
						spanMax = math.min(boundsHeight, topRay.Position.Y - originY)
						if spanMax > spanMin then
							const areaId = materialAreaIds[topRay.Material] or WALKABLE_AREA
							const spanMinCellIndex = math.clamp(math.floor(spanMin * inverseCellHeight), 0, SPAN_MAX_HEIGHT)
							const spanMaxCellIndex = math.clamp(math.ceil(spanMax * inverseCellHeight), spanMinCellIndex + 1, SPAN_MAX_HEIGHT)
							AddSpan(heightfield, px, pz, spanMinCellIndex, spanMaxCellIndex, areaId, flagMergeThreshold)
						end
					end
				end
			end
		end
	end
end

return table.freeze(TerrainRasterization)