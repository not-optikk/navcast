--!strict
const Workspace = game:GetService('Workspace')

const Navcast = require('../Navcast')
const DebugUtils = require('../DebugUtils')
const DebugDraw = require('../Extras/DebugDraw')
const Types = require('./Types')
const Iris = require('./External/Iris')
const VolumeRasterization = require('../Extras/VolumeRasterization')
const QueryRasterization = require('../Extras/QueryRasterization')
Iris.Init()

const BUILD_HEIGHTFIELD_LAYERS = false
const DEBUG_DRAW_QUEUE_BATCH_SIZE = 8
const SOLO_DEBUG_DRAW_COMMAND_BATCH_SIZE = 512
const TILE_DEBUG_DRAW_COMMAND_BATCH_SIZE = 128
const GLOBAL_DRAW_MODES = {
	['polyMesh'] = true,
	['polyMeshDetail'] = true,
	['polyMeshAdjacency'] = true,
	['contours'] = true,
	['rawContours'] = true,
	['bothContours'] = true
}

const DemoState: Types.DemoState = {
	DrawMode = 'polyMesh',
	Result = nil :: Types.DemoResult?,
	BuildOptions = nil :: Types.DemoBuildOptions?,
	DrawContexts = {
		Solo = DebugDraw.new('SoloMesh', SOLO_DEBUG_DRAW_COMMAND_BATCH_SIZE),
		Tile = {},
	},
	DrawQueue = {}
}

local RebuildThread: thread?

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
	return workspace:QueryDescendants('> BasePart[CanCollide=true]:not(Terrain), > :not(Model:has(> Humanoid)) >> BasePart[CanCollide=true]')
end

const function queryNavigablePartsInBounds(boundsMin: Vector3, boundsMax: Vector3): {BasePart}
	const overlapParams = OverlapParams.new()
	overlapParams.RespectCanCollide = true
	overlapParams.ExcludeInstances = workspace:QueryDescendants('> Model:has(> Humanoid)') :: {Instance}

	const cframe = CFrame.new((boundsMin + boundsMax) / 2)
	const size = (boundsMax - boundsMin) + Vector3.one
	const parts = workspace:GetPartBoundsInBox(cframe, size, overlapParams)

	return parts :: {BasePart}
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

const function worldToTileCoords(worldPosition: Vector3, polyMeshOrigin: Vector3, tileSize: number, cellSize: number): Vector3
	const tileSizeWorld = Vector3.new(1, 0, 1) * tileSize * cellSize
	const toTileCoords = (worldPosition - polyMeshOrigin) // tileSizeWorld
	return Vector3.new(toTileCoords.X, toTileCoords.Z, 0)
end

const function getViewerPosition(): Vector3
	const camera = Workspace.CurrentCamera
	const cameraSubject = camera.CameraSubject
	if cameraSubject ~= nil then
		if cameraSubject:IsA('Humanoid') then
			const character = cameraSubject.Parent
			if character and character:IsA('BasePart') then
				return character:GetPivot().Position
			end
		elseif cameraSubject:IsA('BasePart') then
			return cameraSubject:GetPivot().Position
		end
	end

	return camera.Focus.Position
end

const function getViewerTileCoords(polyMeshOrigin: Vector3, tileSize: number, cellSize: number): Vector3
	const worldPosition = getViewerPosition()
	return worldToTileCoords(worldPosition, polyMeshOrigin, tileSize, cellSize)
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

const function destroyUnusedDrawContexts()
	const result = DemoState.Result
	const tileDrawContexts = DemoState.DrawContexts.Tile
	if next(tileDrawContexts) == nil then
		return
	end
	const usedTiles = {}
	if result then
		if result.Type == 'tile' then
			for coords, tile in result.Tiles do
				usedTiles[coords] = true
			end
		end
	end
	for tileCoords, tileDrawContext in tileDrawContexts do
		if usedTiles[tileCoords] then
			continue
		end
		if DemoState.DrawQueue[tileDrawContext] then
			DemoState.DrawQueue[tileDrawContext] = nil
		end
		tileDrawContext:Destroy()
		tileDrawContexts[tileCoords] = nil
	end
end

const function clearAllDrawnIntermediates()
	DemoState.DrawContexts.Solo:Clear()
	if DemoState.DrawQueue[DemoState.DrawContexts.Solo] then
		DemoState.DrawQueue[DemoState.DrawContexts.Solo] = nil
	end
	for _, tileDrawContext in DemoState.DrawContexts.Tile do
		tileDrawContext:Clear()
	end
	destroyUnusedDrawContexts()
	table.clear(DemoState.DrawQueue)
end

const function getDebugDrawForTile(tileCoords: Vector3)
	local debugDraw = DemoState.DrawContexts.Tile[tileCoords]
	if debugDraw then
		return debugDraw
	end
	debugDraw = DebugDraw.new(`Tile({tileCoords.X},{tileCoords.Y})`, TILE_DEBUG_DRAW_COMMAND_BATCH_SIZE)
	DemoState.DrawContexts.Tile[tileCoords] = debugDraw
	return debugDraw
end

const function drawIntermediates(debugDraw: DebugDraw.DebugDraw, drawMode: string, intermediates: Types.DemoIntermediates)
	const commands: {DebugUtils.DrawCommand} = {}
	if drawMode == 'heightfield' then
		DebugUtils.drawHeightfieldSolid(commands, intermediates.Heightfield)
	end
	if drawMode == 'heightfieldWalkable' then
		DebugUtils.drawHeightfieldWalkable(commands, intermediates.Heightfield)
	end
	if drawMode == 'compactHeightfield' then
		DebugUtils.drawCompactHeightfieldSolid(commands, intermediates.CompactHeightfield)
	end
	if drawMode == 'compactDistance' then
		DebugUtils.drawCompactHeightfieldDistances(commands, intermediates.CompactHeightfield)
	end
	if drawMode == 'compactRegions' then
		DebugUtils.drawCompactHeightfieldRegions(commands, intermediates.CompactHeightfield)
	end
	if drawMode == 'regionConnections' then
		DebugUtils.drawCompactHeightfieldRegions(commands, intermediates.CompactHeightfield)
		DebugUtils.drawRegionConnections(commands, intermediates.ContourSet)
	end
	if drawMode == 'heightfieldLayers' and intermediates.HeightfieldLayerSet ~= nil then
		DebugUtils.drawHeightfieldLayers(commands, intermediates.HeightfieldLayerSet)
	end
	if drawMode == 'rawContours' then
		DebugUtils.drawRawContours(commands, intermediates.ContourSet, 1)
	end
	if drawMode == 'contours' then
		DebugUtils.drawSimplifiedContours(commands, intermediates.ContourSet)
	end
	if drawMode == 'bothContours' then
		DebugUtils.drawRawContours(commands, intermediates.ContourSet, 0.5)
		DebugUtils.drawSimplifiedContours(commands, intermediates.ContourSet)
	end
	if drawMode == 'polyMesh' then
		DebugUtils.drawPolyMesh(commands, intermediates.PolyMesh)
	end
	if drawMode == 'polyMeshDetail' then
		DebugUtils.drawPolyMeshDetail(commands, intermediates.PolyMeshDetail)
	end
	if drawMode == 'polyMeshAdjacency' then
		DebugUtils.drawPolyMeshNeighbors(commands, intermediates.PolyMesh, intermediates.Heightfield.cellHeight * 3)
	end
	debugDraw:ExecuteDrawCommands(commands)
end

const function updateDrawMode(newMode: string)
	DemoState.DrawMode = newMode
	clearAllDrawnIntermediates()
	const result = DemoState.Result
	if not result then
		return
	end
	if result.Type == 'solo' then
		DemoState.DrawQueue[DemoState.DrawContexts.Solo] = result.Intermediates
	elseif result.Type == 'tile' then
		if GLOBAL_DRAW_MODES[newMode] then
			for tileCoords, tile in result.Tiles do
				const drawContext = getDebugDrawForTile(tileCoords)
				DemoState.DrawQueue[drawContext] = tile.Intermediates
			end
		else
			const tileCoords = getViewerTileCoords(
				result.Input.BoundsMin,
				result.Input.BuildOptions.TileSize,
				result.Input.BuildOptions.CellSize
			)
			if result.Tiles[tileCoords] then
				const drawContext = getDebugDrawForTile(tileCoords)
				DemoState.DrawQueue[drawContext] = result.Tiles[tileCoords].Intermediates
			end
		end
	end
end

const function buildCommon(
	context: Navcast.BuildContext,
	options: Types.DemoBuildOptions,
	heightfield: Navcast.Heightfield,
	parts: {BasePart}
): Types.DemoIntermediates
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

	const intermediates: Types.DemoIntermediates = {
		Heightfield = heightfield,
		CompactHeightfield = compactHeightfield,
		ContourSet = contourSet,
		PolyMesh = polyMesh,
		PolyMeshDetail = polyMeshDetail,
		HeightfieldLayerSet = heightfieldLayerSet
	}
	
	return intermediates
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

const function createBuildInput(options: Types.DemoBuildOptions): Types.DemoBuildInput
	const worldBoundsMin, worldBoundsMax = getWorkspaceBounds()
	return {
		BoundsMin = worldBoundsMin,
		BoundsMax = worldBoundsMax,
		BuildOptions = table.clone(options)
	}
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
	local result = DemoState.Result :: Types.TileDemoResult
	if result == nil or result.Type ~= 'tile' then
		clearAllDrawnIntermediates()
		result = {
			Type = 'tile' :: 'tile',
			Input = buildInput,
			Tiles = {}
		} :: Types.TileDemoResult
		DemoState.Result = result
	end

	result.Tiles[tileCoords] = {
		Intermediates = intermediates
	}

	const debugDraw = getDebugDrawForTile(tileCoords)
	DemoState.DrawQueue[debugDraw] = intermediates
end

const function rebuildAllTiles(context: Navcast.BuildContext, buildInput: Types.DemoBuildInput)
	const options = buildInput.BuildOptions
	const worldBoundsMin, worldBoundsMax = buildInput.BoundsMin, buildInput.BoundsMax
	const worldWidth, worldHeight = Navcast.calculateGridSize(worldBoundsMin :: any, worldBoundsMax :: any, options.CellSize)

	const numTilesX = (worldWidth + options.TileSize - 1) // options.TileSize
	const numTilesZ = (worldHeight + options.TileSize - 1) // options.TileSize

	local tiles = table.create(numTilesX * numTilesZ) :: {Vector3}
	for tileZ = 0, numTilesZ-1 do
		for tileX = 0, numTilesX-1 do
			table.insert(tiles, Vector3.new(tileX, tileZ, 0))
		end
	end

	for i = 1, #tiles do
		local j = math.random(i)
		tiles[i], tiles[j] = tiles[j], tiles[i]
	end

	if DemoState.Result == nil or DemoState.Result.Type ~= 'tile' then
		DemoState.Result = {
			Type = 'tile' :: 'tile',
			Input = buildInput,
			Tiles = {}
		} :: Types.TileDemoResult
	end

	if DemoState.Result and DemoState.Result.Type == 'tile' then
		table.clear(DemoState.Result.Tiles)
	end

	clearAllDrawnIntermediates()
	for _, tileCoords in tiles do
		rebuildTileAt(context, buildInput, tileCoords)
		task.wait()
	end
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

	DemoState.Result = {
		Type = 'solo' :: 'solo',
		Input = buildInput,
		Intermediates = intermediates
	} :: Types.SoloDemoResult
	
	clearAllDrawnIntermediates()
	context.startTimer('DrawSolo')
	DemoState.DrawQueue[DemoState.DrawContexts.Solo] = intermediates
	context.stopTimer('DrawSolo')
end

const function drawDemoWindow()
	const demoType = Iris.State('tile')
	const cellSize = Iris.State(1)
	const cellHeight = Iris.State(1)
	const agentHeight = Iris.State(5)
	const agentMaxClimb = Iris.State(1.2)
	const agentRadius = Iris.State(1)
	const agentMaxSlope = Iris.State(70)
	const minRegionSize = Iris.State(4)
	const mergedRegionSize = Iris.State(20)
	const partitioning = Iris.State('watershed')
	const filterLowHangingObstacles = Iris.State(true)
	const filterLedgeSpans = Iris.State(true)
	const filterWalkableLowHeightSpans = Iris.State(true)
	const maxEdgeLength = Iris.State(12) 
	const maxEdgeError = Iris.State(1.3)
	const vertsPerPoly = Iris.State(6) 
	const sampleDistance = Iris.State(6)
	const maxSampleError = Iris.State(1)
	const drawMode = Iris.State(DemoState.DrawMode)
	const buildAllTiles = Iris.State(true)
	const reuseLastInputBounds = Iris.State(true)
	const liveBuildTiles = Iris.State(false)
	const tileSize = Iris.State(48)

	const function collectOptions(): Types.DemoBuildOptions
		const demoType = demoType:get()
		const walkableRadius = agentRadius:get() // cellSize:get()
		const tileSize = if demoType == 'tile' then tileSize:get() else 0
		const borderSize = if demoType == 'tile' then walkableRadius + 4 else 0
		return {
			CellSize = cellSize:get(),
			CellHeight = cellHeight:get(),
			TileSize = tileSize,
			WalkableHeight = agentHeight:get() // cellHeight:get(),
			WalkableClimb = agentMaxClimb:get() // cellHeight:get(),
			WalkableRadius = walkableRadius,
			WalkableSlopeAngle = agentMaxSlope:get(),
			BorderSize = borderSize,
			MinRegionArea = (minRegionSize:get()^2) // 1,
			MergeRegionArea = (mergedRegionSize:get()^2) // 1,
			Partitioning = partitioning:get(),
			FilterLowHangingWalkableObstacles = filterLowHangingObstacles:get(),
			FilterLedgeSpans = filterLedgeSpans:get(),
			FilterWalkableLowHeightSpans = filterWalkableLowHeightSpans:get(),
			MaxSimplificationError = maxEdgeError:get(),
			MaxEdgeLength = maxEdgeLength:get() // cellHeight:get(),
			MaxVertsPerPoly = vertsPerPoly:get(),
			DetailSampleDistance = if sampleDistance:get() < 0.9 then 0 else cellSize:get() * sampleDistance:get(),
			DetailSampleMaxError = cellSize:get() * maxSampleError:get()
		}
	end
	
	Iris.Window({'Properties'}, { size = Iris.State(Vector2.new(400, 500)), position = Iris.State(Vector2.new(0, 0)) })
	do
		Iris.Combo({ 'Demo Type' }, { index = demoType })
		do
			Iris.Selectable({ 'Tiled Mesh', 'tile' }, { index = demoType })
			Iris.Selectable({ 'Solo Mesh', 'solo' }, { index = demoType })
		end
		Iris.End()
		Iris.Tree({'Rasterization'}, { isUncollapsed = Iris.State(true) })
		do
			Iris.SliderNum({ 'Cell Size', 0.1, 0.1, 2.0 }, { number = cellSize })
			Iris.SliderNum({ 'Cell Height', 0.1, 0.1, 2.0 }, { number = cellHeight })
		end
		Iris.End()
		Iris.Tree({'Agent'}, { isUncollapsed = Iris.State(true) })
		do
			Iris.SliderNum({ 'Height', 0.1, 0.1, 5.0 }, { number = agentHeight })
			Iris.SliderNum({ 'Radius', 0.1, 0.0, 5.0 }, { number = agentRadius })
			Iris.SliderNum({ 'Max Climb', 0.1, 0.1, 5.0 }, { number = agentMaxClimb })
			if Iris.SliderNum({ 'Max Slope*', 1, 0, 90 }, { number = agentMaxSlope }).hovered() then
				Iris.Tooltip({ '*"Max Slope" is not functional in this demo.' })
			end
		end
		Iris.End()
		Iris.Tree({'Region'}, { isUncollapsed = Iris.State(true) })
		do
			Iris.SliderNum({ 'Min Region Size', 1, 0, 150 }, { number = minRegionSize })
			Iris.SliderNum({ 'Merged Region Size', 1, 0, 150 }, { number = mergedRegionSize })
		end
		Iris.End()
		Iris.Tree({'Partitioning'}, { isUncollapsed = Iris.State(true) })
		do
			Iris.RadioButton({ 'Watershed', 'watershed' }, { index = partitioning })
			Iris.RadioButton({ 'Monotone', 'monotone' }, { index = partitioning })
			Iris.RadioButton({ 'Layers', 'layers' }, { index = partitioning })
		end
		Iris.End()
		Iris.Tree({'Filtering'}, { isUncollapsed = Iris.State(true) })
		do
			Iris.Checkbox({ 'Low Hanging Obstacles' }, { isChecked = filterLowHangingObstacles })
			Iris.Checkbox({ 'Ledge Spans' }, { isChecked = filterLedgeSpans })
			Iris.Checkbox({ 'Walkable Low Height Spans' }, { isChecked = filterWalkableLowHeightSpans })
		end
		Iris.End()
		Iris.Tree({'Polygonization'}, { isUncollapsed = Iris.State(true) })
		do
			Iris.SliderNum({ 'Max Edge Length', 1, 0, 50 }, { number = maxEdgeLength })
			Iris.SliderNum({ 'Max Edge Error', 0.1, 0.1, 3.0 }, { number = maxEdgeError })
			Iris.SliderNum({ 'Verts Per Poly', 1, 3, 12 }, { number = vertsPerPoly })
		end
		Iris.End()
		Iris.Tree({'Detail Mesh'}, { isUncollapsed = Iris.State(true) })
		do
			Iris.SliderNum({ 'Sample Distance', 1, 0, 16 }, { number = sampleDistance })
			Iris.SliderNum({ 'Max Sample Error', 1, 0, 16 }, { number = maxSampleError })
		end
		Iris.End()
		if demoType:get() == 'tile' then
			if Iris.Checkbox({ 'Build All Tiles' }, { isChecked = buildAllTiles }).hovered() then
				Iris.Tooltip({ 'If true, build all tiles in the computed bounds right away. Otherwise, a single tile will generate at your player character.' })
			end
			if Iris.Checkbox({ 'Live Build Tiles' }, { isChecked = liveBuildTiles }).hovered() then
				Iris.Tooltip({ 'If true, new tiles will generate around your character as you walk around.' })
			end
			if Iris.Checkbox({ 'Reuse Input Bounds' }, { isChecked = reuseLastInputBounds }).hovered() then
				Iris.Tooltip({ 'If true, reuse the last computed input bounds when rebuilding single navmesh tiles.' })
			end
			Iris.Tree({ 'Tiling' }, { isUncollapsed = Iris.State(true) })
			do
				Iris.SliderNum({ 'Tile Size', 1, 8, 128 }, { number = tileSize })
			end
			Iris.End()
		end
		Iris.Separator()
		Iris.SameLine()
		do
			const context = Navcast.DefaultBuildContext
			if liveBuildTiles:get() and demoType:get() == 'tile' then
				const liveRebuildDebounce = Iris.State(0)
				if time() - liveRebuildDebounce:get() > (tileSize:get() / 64) then
					liveRebuildDebounce:set(time())
					if RebuildThread and coroutine.status(RebuildThread) ~= 'dead' then
						task.cancel(RebuildThread)
					end
					RebuildThread = task.spawn(function()
						const options = collectOptions()
						const lastResult = DemoState.Result
						local buildInput: Types.DemoBuildInput
						local didReuseLastBounds = false
						if lastResult and lastResult.Type == 'tile' and reuseLastInputBounds:get() then
							buildInput = table.clone(lastResult.Input)
							buildInput.BuildOptions = options
							didReuseLastBounds = true
						end
						if not buildInput then
							context.log('info', 'Creating new build input')
							buildInput = createBuildInput(options)
						end
						const viewerPosition = getViewerPosition()
						const tileSizeWorld = Vector3.new(options.TileSize, 0, options.TileSize) * options.CellSize
						const viewerMinBounds, viewerMaxBounds =
							Vector3.max(buildInput.BoundsMin, viewerPosition - tileSizeWorld),
							Vector3.min(buildInput.BoundsMax, viewerPosition + tileSizeWorld)
						const minTileCoords, maxTileCoords =
							worldToTileCoords(viewerMinBounds, buildInput.BoundsMin, options.TileSize, options.CellSize),
							worldToTileCoords(viewerMaxBounds, buildInput.BoundsMin, options.TileSize, options.CellSize)
						
						local numRebuiltTiles = 0
						for tileX = minTileCoords.X, maxTileCoords.X do
							for tileZ = minTileCoords.Y, maxTileCoords.Y do
								const tileCoords = Vector3.new(tileX, tileZ, 0)
								if lastResult == nil or lastResult.Type ~= 'tile' or lastResult.Tiles[tileCoords] == nil then
									rebuildTileAt(context, buildInput, Vector3.new(tileX, tileZ, 0))
									numRebuiltTiles += 1
									task.wait()
								end
							end
						end

						if numRebuiltTiles > 0 then
							if didReuseLastBounds then
								context.log('info', 'Rebuilt %d tiles using last computed world bounds', numRebuiltTiles)
							else
								context.log('info', 'Rebuilt %d tiles', numRebuiltTiles)
							end
						end
					end)
				end
			end
			const buildButton = Iris.Button('Build')
			if buildButton.clicked() then
				if liveBuildTiles:get() and demoType:get() == 'tile' then
					context.log('warning', 'Disable "Live Build Tiles" before using "Build" option.')
				else
					if RebuildThread and coroutine.status(RebuildThread) ~= 'dead' then
						task.cancel(RebuildThread)
					end
					RebuildThread = task.spawn(function()
						const options = collectOptions()
						if demoType:get() == 'tile' then
							if buildAllTiles:get() then
								const buildInput = createBuildInput(options)
								context.log('info', 'Rebuilding all tiles...')
								rebuildAllTiles(context, buildInput)
								context.log('info', 'Done!')
							else
								const lastResult = DemoState.Result
								local buildInput: Types.DemoBuildInput
								local didReuseLastBounds = false
								if lastResult and lastResult.Type == 'tile' and reuseLastInputBounds:get() then
									buildInput = table.clone(lastResult.Input)
									buildInput.BuildOptions = options
									didReuseLastBounds = true
								end
								if not buildInput then
									context.log('info', 'Creating new build input')
									buildInput = createBuildInput(options)
								end
								const tileCoords = getViewerTileCoords(
									buildInput.BoundsMin,
									buildInput.BuildOptions.TileSize,
									buildInput.BuildOptions.CellSize
								)
								if didReuseLastBounds then
									context.log('info', 'Rebuilding tile (%d,%d) using last computed world bounds', tileCoords.X, tileCoords.Y)
								else
									context.log('info', 'Rebuilding tile (%d,%d)', tileCoords.X, tileCoords.Y)
								end
								rebuildTileAt(
									context,
									buildInput,
									tileCoords
								)
								context.log('info', 'Done!')
							end
						elseif demoType:get() == 'solo' then
							const buildInput = createBuildInput(options)
							context.log('info', 'Rebuilding solo mesh...')
							rebuildSolo(context, buildInput)
							context.log('info', 'Done!')
						end
					end)
				end
			end
			const clearButton = Iris.Button('Clear')
			if clearButton.clicked() then
				if DemoState.Result == nil then
					context.log('info', 'Nothing to clear!')
				else
					if RebuildThread and coroutine.status(RebuildThread) ~= 'dead' then
						task.cancel(RebuildThread)
					end
					clearAllDrawnIntermediates()
					DemoState.Result = nil
					context.log('info', 'Cleared!')
				end
			end
		end
		Iris.End()

		do
			-- Certain intermediates should only draw for the current tile being inspected. This clears any other
			-- tiles outside of the viewer's tile coords.
			const result = DemoState.Result :: Types.DemoResult
			if result and result.Type == 'tile' then
				const currentDrawMode = drawMode:get()
				const lastTileCoords = Iris.State(nil)
				if not GLOBAL_DRAW_MODES[currentDrawMode] then
					const tileCoords = getViewerTileCoords(
						result.Input.BoundsMin,
						result.Input.BuildOptions.TileSize,
						result.Input.BuildOptions.CellSize
					)
					for otherTileCoords, debugDraw in DemoState.DrawContexts.Tile do
						if tileCoords ~= otherTileCoords then
							debugDraw:Clear()
							DemoState.DrawQueue[debugDraw] = nil
						end
					end
					if lastTileCoords:get() == nil or lastTileCoords:get() ~= tileCoords then
						lastTileCoords:set(tileCoords)
						updateDrawMode(drawMode:get())
					end
				end
			end
		end

		Iris.Tree({'Draw'}, { isUncollapsed = Iris.State(true) })
		do
			Iris.RadioButton({'Voxels', 'heightfield'}, { index = drawMode })
			Iris.RadioButton({'Walkable Voxels', 'heightfieldWalkable'}, { index = drawMode })
			if BUILD_HEIGHTFIELD_LAYERS then
				Iris.RadioButton({'Heightfield Layers', 'heightfieldLayers'}, { index = drawMode })
			end
			Iris.RadioButton({'Compact', 'compactHeightfield'}, { index = drawMode })
			Iris.RadioButton({'Compact Distance', 'compactDistance'}, { index = drawMode })
			Iris.RadioButton({'Compact Regions', 'compactRegions'}, { index = drawMode })
			Iris.RadioButton({'Region Connections', 'regionConnections'}, { index = drawMode })
			Iris.RadioButton({'Raw Contours', 'rawContours'}, { index = drawMode })
			Iris.RadioButton({'Both Contours', 'bothContours'}, { index = drawMode })
			Iris.RadioButton({'Contours', 'contours'}, { index = drawMode })
			Iris.RadioButton({'Poly Mesh', 'polyMesh'}, { index = drawMode })
			Iris.RadioButton({'Poly Mesh Detail', 'polyMeshDetail'}, { index = drawMode })
			Iris.RadioButton({'Poly Mesh Adjacency', 'polyMeshAdjacency'}, { index = drawMode })
			if drawMode:changed() then
				updateDrawMode(drawMode:get())
			end
		end
		Iris.End()
	end
	Iris.End()
end

const function updateDrawQueue()
	const queue = DemoState.DrawQueue
	const drawMode = DemoState.DrawMode
	local count = 0
	while next(queue) ~= nil and count < DEBUG_DRAW_QUEUE_BATCH_SIZE do
		const debugDraw, intermediates = next(queue)
		if debugDraw ~= nil and intermediates ~= nil then
			debugDraw:Clear()
			drawIntermediates(debugDraw, drawMode, intermediates)
			queue[debugDraw] = nil
		end
		count += 1
	end
end

const function navcastDemo()
	drawDemoWindow()
	updateDrawQueue()
end

Iris:Connect(navcastDemo)