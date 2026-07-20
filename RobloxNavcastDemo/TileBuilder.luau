--!strict
const Navcast = require('../Navcast')
const Types = require('./Types')
const VolumeRasterization = require('../Extras/VolumeRasterization')
const QueryRasterization = require('../Extras/QueryRasterization')
const TerrainRasterization = require('../Extras/TerrainRasterization')

const BUILD_HEIGHTFIELD_LAYERS = false

-- Use of QueryDescendants has been disabled for now to permit parallel execution
const USE_QUERY_DESCENDANTS = false

const MaterialAreas: {[Enum.Material]: number} = {}
for index, material in Enum.Material:GetEnumItems() do
	MaterialAreas[material] = 10 + index + index % 10
end
MaterialAreas[Enum.Material.CrackedLava] = Navcast.NULL_AREA
MaterialAreas[Enum.Material.Air] = Navcast.NULL_AREA
MaterialAreas[Enum.Material.Water] = Navcast.NULL_AREA

const function getPartArea(part: BasePart): number
	return MaterialAreas[part.Material]
end

const function queryAllNavigableParts(): {BasePart}
	if USE_QUERY_DESCENDANTS then
		return workspace:QueryDescendants('> BasePart[CanCollide=true]:not(Terrain), > :not(Model:has(> Humanoid)) >> BasePart[CanCollide=true]')
	end
	const baseParts = {}
	for _, child in workspace:GetChildren() do
		if child:IsA('Model') and child:FindFirstChildOfClass('Humanoid') then
			continue
		end
		if child:IsA('BasePart') and child ~= workspace.Terrain then
			table.insert(baseParts, child)
		end
		for _, descendant in child:GetDescendants() do
			if descendant:IsA('BasePart') then
				table.insert(baseParts, descendant)
			end
		end
	end
	return baseParts
end

const function getWorkspaceBounds(): (Vector3, Vector3)
	const parts = queryAllNavigableParts()
	if #parts == 0 then
		return Vector3.zero, Vector3.zero
	end
	local boundsMin = Vector3.new(math.huge, math.huge, math.huge)
	local boundsMax = Vector3.new(-math.huge, -math.huge, -math.huge)
	for _, part in parts do
		const cframe = part.CFrame
		const pos = cframe.Position
		const halfSize = part.Size * 0.5
		const ws = cframe.XVector:Abs() * halfSize.X + cframe.YVector:Abs() * halfSize.Y + cframe.ZVector:Abs() * halfSize.Z
		boundsMin = Vector3.min(boundsMin, pos - ws)
		boundsMax = Vector3.max(boundsMax, pos + ws)
	end
	return boundsMin, boundsMax
end

const function queryNavigablePartsInBounds(boundsMin: Vector3, boundsMax: Vector3): {BasePart}
	local excludeInstances: {Instance}
	if USE_QUERY_DESCENDANTS then
		excludeInstances = workspace:QueryDescendants('> Model:has(> Humanoid)') :: {Instance}
	else
		excludeInstances = {}
		for _, child in workspace:GetChildren() do
			if child:IsA('Model') and child:FindFirstChildOfClass('Humanoid') then
				table.insert(excludeInstances, child)
			end
		end
	end
	const overlapParams = OverlapParams.new()
	overlapParams.RespectCanCollide = true
	overlapParams.ExcludeInstances = excludeInstances

	const cframe = CFrame.new((boundsMin + boundsMax) / 2)
	const size = (boundsMax - boundsMin) + Vector3.one
	const parts = workspace:GetPartBoundsInBox(cframe, size, overlapParams)

	return parts :: {BasePart}
end

const function rasterizeParts(
	context: Navcast.BuildContext,
	heightfield: Navcast.Heightfield,
	baseParts: {BasePart},
	walkableClimb: number
)
	context.startTimer('RasterizeParts')

	const partInputParams: { [Enum.PartType]: { Centers: {CFrame}, Sizes: {Vector3}, Areas: {number} } } = {
		[Enum.PartType.Block] = { Centers = {}, Sizes = {}, Areas = {} },
		[Enum.PartType.Wedge] = { Centers = {}, Sizes = {}, Areas = {} },
		[Enum.PartType.CornerWedge] = { Centers = {}, Sizes = {}, Areas = {} },
		[Enum.PartType.Cylinder] = { Centers = {}, Sizes = {}, Areas = {} }
	}

	const sphereInputParams = { Centers = {}, Radii = {}, Areas = {} }
	const otherPartParams = { Parts = {}, Areas = {} }

	-- Sorting by height is necessary to help rasterization produce more
	-- accurate area ids.
	const function getTop(part: BasePart)
		const cframe = part.CFrame
		const halfSize = part.Size * 0.5
		return cframe.Position.Y + math.abs((cframe.XVector:Abs() * halfSize + cframe.YVector:Abs() * halfSize + cframe.ZVector:Abs() * halfSize).Y)
	end
	table.sort(baseParts, function(part0: BasePart, part1: BasePart)
		return getTop(part0) < getTop(part1)
	end)

	for _, part in baseParts do
		const areaId = getPartArea(part)
		if part:IsA('Part') then
			const halfSize = part.Size / 2
			const center = part.CFrame
			const shape = part.Shape
			const params = partInputParams[shape]
			if params then
				table.insert(params.Centers, center)
				table.insert(params.Sizes, halfSize)
				table.insert(params.Areas, areaId)
			elseif shape == Enum.PartType.Ball then
				table.insert(sphereInputParams.Centers, center.Position)
				table.insert(sphereInputParams.Radii, math.min(halfSize.X, halfSize.Y, halfSize.Z))
				table.insert(sphereInputParams.Areas, areaId)
			end
		else
			table.insert(otherPartParams.Parts, part)
			table.insert(otherPartParams.Areas, areaId)
		end
	end

	for partType, inputParams in partInputParams do
		const centers = inputParams.Centers
		const sizes = inputParams.Sizes
		const areas = inputParams.Areas
		if partType == Enum.PartType.Block then
			VolumeRasterization.RasterizeBoxes(context, heightfield, centers, sizes, areas, walkableClimb)
		elseif partType == Enum.PartType.Wedge then
			VolumeRasterization.RasterizeWedges(context, heightfield, centers, sizes, areas, walkableClimb)
		elseif partType == Enum.PartType.CornerWedge then
			VolumeRasterization.RasterizeCornerWedges(context, heightfield, centers, sizes, areas, walkableClimb)
		elseif partType == Enum.PartType.Cylinder then
			VolumeRasterization.RasterizeCylinders(context, heightfield, centers, sizes, areas, walkableClimb)
		end
	end
	
	VolumeRasterization.RasterizeSpheres(
		context,
		heightfield,
		sphereInputParams.Centers,
		sphereInputParams.Radii,
		sphereInputParams.Areas,
		walkableClimb
	)

	QueryRasterization.BlockcastRasterize(
		context,
		workspace,
		heightfield,
		otherPartParams.Parts,
		otherPartParams.Areas,
		walkableClimb
	)

	context.stopTimer('RasterizeParts')

	return heightfield
end

const function rasterizeTerrain(
	context: Navcast.BuildContext,
	heightfield: Navcast.Heightfield,
	walkableClimb: number
)
	context.startTimer('RasterizeTerrain')
	-- TODO: Should support rasterizing large regions; This portion will fail
	-- for very large bounding boxes that hit the voxel read limit.
	TerrainRasterization.RasterizeTerrain(
		context,
		workspace,
		heightfield,
		workspace.Terrain,
		heightfield.boundsMin :: any,
		heightfield.boundsMax :: any,
		MaterialAreas,
		walkableClimb
	)
	context.stopTimer('RasterizeTerrain')
end

const function expandHeightfieldBoundsForTerrain(
	context: Navcast.BuildContext,
	heightfield: Navcast.Heightfield,
	maxSearchRange: number
)
	context.startTimer('ExpandHeightfieldForTerrain')
	-- There does not seem to be a great way to find the actual terrain bounds,
	-- so we attempt to find it by polling above and below y=0 with large
	-- blockcasts until no more results are found.
	const terrain = workspace.Terrain
	const raycastParams = RaycastParams.new()
	raycastParams.IncludeInstances = {terrain}

	local maxTerrainHeight = heightfield.boundsMax.y + maxSearchRange
	local minTerrainHeight = heightfield.boundsMin.y - maxSearchRange

	const center = (heightfield.boundsMin + heightfield.boundsMax) * 0.5
	const heightfieldSize = (heightfield.boundsMax - heightfield.boundsMin)

	const blockcastVolume = Vector3.new(
		heightfieldSize.x,
		1,
		heightfieldSize.z
	)

	local scanPosition = maxTerrainHeight
	local attempts = 8
	while maxTerrainHeight < terrain.MaxExtents.Max.Y and attempts > 0 do
		const result = workspace:Blockcast(
			CFrame.new(center.x, scanPosition, center.z),
			blockcastVolume,
			-Vector3.yAxis * maxSearchRange,
			raycastParams
		)
		if not result then
			break
		end
		if result.Position.Y > maxTerrainHeight then
			maxTerrainHeight = result.Position.Y + 8
			scanPosition += maxSearchRange
		end
		if math.abs(result.Distance - maxSearchRange) < 1.1 then
			break
		end
		attempts -= 1
	end

	scanPosition = minTerrainHeight
	attempts = 8
	while minTerrainHeight > terrain.MaxExtents.Min.Y and attempts > 0 do
		const result = workspace:Blockcast(
			CFrame.new(center.x, scanPosition, center.z),
			blockcastVolume,
			Vector3.yAxis * maxSearchRange,
			raycastParams
		)
		if not result then
			break
		end
		if result.Position.Y < minTerrainHeight then
			minTerrainHeight = result.Position.Y - 8
			scanPosition -= maxSearchRange
		end
		if math.abs(result.Distance - maxSearchRange) < 1.1 then
			break
		end
		attempts -= 1
	end

	if maxTerrainHeight > heightfield.boundsMax.y then
		maxTerrainHeight = math.ceil(maxTerrainHeight / 4) * 4
		heightfield.boundsMax = vector.create(
			heightfield.boundsMax.x,
			maxTerrainHeight,
			heightfield.boundsMax.z
		)
	end

	if minTerrainHeight < heightfield.boundsMin.y then
		minTerrainHeight = math.floor(minTerrainHeight / 4) * 4
		heightfield.boundsMin = vector.create(
			heightfield.boundsMin.x,
			minTerrainHeight,
			heightfield.boundsMin.z
		)
	end
	context.stopTimer('ExpandHeightfieldForTerrain')
end

const function buildCommon(
	context: Navcast.BuildContext,
	options: Types.DemoBuildOptions,
	heightfield: Navcast.Heightfield,
	parts: {BasePart}
): Types.DemoIntermediates
	if options.RasterizeTerrain == true then
		expandHeightfieldBoundsForTerrain(context, heightfield, options.TerrainMaxSearchRange)
		rasterizeTerrain(context, heightfield, options.WalkableClimb)
	end

	rasterizeParts(context, heightfield, parts, options.WalkableClimb)

	context.startTimer('Filter')
	if options.FilterLowHangingWalkableObstacles then
		Navcast.filterLowHangingWalkableObstacles(context, heightfield, options.WalkableClimb)
	end
	if options.FilterLedgeSpans then
		Navcast.filterLedgeSpans(context, heightfield, options.WalkableHeight, options.WalkableClimb)
	end
	if options.FilterWalkableLowHeightSpans then
		Navcast.filterWalkableLowHeightSpans(context, heightfield, options.WalkableHeight)
	end
	context.stopTimer('Filter')

	const compactHeightfield = Navcast.buildCompactHeightfield(
		context,
		heightfield,
		options.WalkableHeight,
		options.WalkableClimb
	)

	Navcast.erodeWalkableArea(context, compactHeightfield, options.WalkableRadius)

	local heightfieldLayerSet: Navcast.HeightfieldLayerSet?
	if BUILD_HEIGHTFIELD_LAYERS then
		heightfieldLayerSet = Navcast.buildHeightfieldLayers(
			context,
			compactHeightfield,
			options.BorderSize,
			options.WalkableHeight
		)
	end

	context.startTimer('BuildRegions')
	if options.Partitioning == 'monotone' then
		Navcast.buildRegionsMonotone(
			context,
			compactHeightfield,
			options.BorderSize,
			options.MinRegionArea,
			options.MergeRegionArea
		)
	elseif options.Partitioning == 'watershed' then
		Navcast.buildDistanceField(context, compactHeightfield)
		Navcast.buildRegions(
			context,
			compactHeightfield,
			options.BorderSize,
			options.MinRegionArea,
			options.MergeRegionArea
		)
	elseif options.Partitioning == 'layers' then
		Navcast.buildLayerRegions(
			context,
			compactHeightfield,
			options.BorderSize,
			options.MinRegionArea
		)
	end
	context.stopTimer('BuildRegions')

	const contourSet = Navcast.buildContours(
		context,
		compactHeightfield,
		options.MaxSimplificationError,
		options.MaxEdgeLength
	)

	const polyMesh = Navcast.buildPolyMesh(context, contourSet, options.MaxVertsPerPoly)

	const polyMeshDetail = Navcast.buildPolyMeshDetail(
		context,
		polyMesh,
		compactHeightfield,
		options.DetailSampleDistance,
		options.DetailSampleMaxError
	)

	if options.PreserveAllIntermediates == false then
		return {
			PolyMesh = polyMesh,
			PolyMeshDetail = polyMeshDetail
		}
	else
		return {
			Heightfield = heightfield,
			CompactHeightfield = compactHeightfield,
			ContourSet = contourSet,
			PolyMesh = polyMesh,
			PolyMeshDetail = polyMeshDetail,
			HeightfieldLayerSet = heightfieldLayerSet
		}
	end
end

const function rebuildTile(
	context: Navcast.BuildContext,
	options: Types.DemoBuildOptions,
	tileBoundsMin: Vector3,
	tileBoundsMax: Vector3
): Types.DemoIntermediates
	context.startTimer('BuildTile')
	const borderPadding = Vector3.new(options.BorderSize, 0, options.BorderSize)
	const expandedBoundsMin = tileBoundsMin - borderPadding
	const expandedBoundsMax = tileBoundsMax + borderPadding

	context.startTimer('QueryTileParts')
	const parts = queryNavigablePartsInBounds(expandedBoundsMin, expandedBoundsMax)
	context.stopTimer('QueryTileParts')

	const heightfieldWidth = math.floor(options.TileSize + options.BorderSize * 2)
	const heightfieldHeight = math.floor(options.TileSize + options.BorderSize * 2)
	const heightfield = Navcast.createHeightfield(
		context,
		heightfieldWidth,
		heightfieldHeight,
		expandedBoundsMin :: any,
		expandedBoundsMax :: any,
		options.CellSize,
		options.CellHeight
	)

	const intermediates = buildCommon(context, options, heightfield, parts)
	context.stopTimer('BuildTile')

	return intermediates
end

const function rebuildTileAt(
	context: Navcast.BuildContext,
	buildInput: Types.DemoBuildInput,
	tileCoords: Vector3
)
	const options = buildInput.BuildOptions
	const worldBoundsMin, worldBoundsMax = buildInput.BoundsMin, buildInput.BoundsMax
	const tileX, tileZ = tileCoords.X, tileCoords.Y
	const tileSizeWorld = options.TileSize * options.CellSize
	const tileBoundsMin = Vector3.new(
		worldBoundsMin.X + tileX * tileSizeWorld,
		worldBoundsMin.Y,
		worldBoundsMin.Z + tileZ * tileSizeWorld
	)
	const tileBoundsMax = Vector3.new(
		worldBoundsMin.X + (tileX + 1) * tileSizeWorld,
		worldBoundsMax.Y,
		worldBoundsMin.Z + (tileZ + 1) * tileSizeWorld
	)
	const intermediates = rebuildTile(context, options, tileBoundsMin, tileBoundsMax)
	
	return {
		Type = 'tile',
		Intermediates = intermediates,
		TileCoords = tileCoords,
	}
end

const function rebuildSolo(context: Navcast.BuildContext, buildInput: Types.DemoBuildInput)
	context.startTimer('BuildSolo')
	const options = buildInput.BuildOptions
	const boundsMin, boundsMax = buildInput.BoundsMin, buildInput.BoundsMax

	context.startTimer('QueryAllNavigableParts')
	const parts = queryAllNavigableParts()
	context.stopTimer('QueryAllNavigableParts')

	const width, height = Navcast.calculateGridSize(boundsMin :: any, boundsMax :: any, options.CellSize)
	const heightfield = Navcast.createHeightfield(
		context,
		width,
		height,
		boundsMin :: any,
		boundsMax :: any,
		options.CellSize,
		options.CellHeight
	)

	const intermediates = buildCommon(context, options, heightfield, parts)
	context.stopTimer('BuildSolo')

	return {
		Type = 'solo',
		Intermediates = intermediates
	}
end

const function createBuildInput(options: Types.DemoBuildOptions): Types.DemoBuildInput
	const worldBoundsMin, worldBoundsMax = getWorkspaceBounds()
	return {
		BoundsMin = worldBoundsMin,
		BoundsMax = worldBoundsMax,
		BuildOptions = table.clone(options)
	}
end

return table.freeze({
	BUILD_HEIGHTFIELD_LAYERS = BUILD_HEIGHTFIELD_LAYERS,

	rebuildTileAt = rebuildTileAt,
	rebuildSolo = rebuildSolo,
	createBuildInput = createBuildInput,
})