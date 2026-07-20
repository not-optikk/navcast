--!strict
const Workspace = game:GetService('Workspace')

const Navcast = require('../Navcast')
const DebugUtils = require('../DebugUtils')
const DebugDraw = require('../Extras/DebugDraw')
const Types = require('./Types')
const TileBuilder = require('./TileBuilder')
const Iris = require('./External/Iris')
Iris.Init()

const WORKER_COUNT = 8

const WorkerOutput = SharedTable.new()
const Workers: {Actor} = {}

for i = 1, WORKER_COUNT do
	const actor = Instance.new('Actor')
	const tileWorker = (script :: any).Parent.Parallel.TileWorker:Clone() :: Instance
	tileWorker.Parent = actor
	actor.Parent = script.Parent
	Workers[i] = actor
end

local JobQueue: {(worker: Actor) -> ()} = {}
local JobShiftId = 0
local JobId = 0
local ActiveJobCount = 0

const function advanceJobShift()
	JobShiftId = bit32.band(JobShiftId + 1, 0xff)
	JobId = 0
	table.clear(JobQueue)
end

const function getJobId()
	local packedJobId = bit32.bor(bit32.lshift(JobShiftId, 24), JobId)
	JobId = bit32.band(JobId + 1, 0xffffff)
	return packedJobId
end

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

const function exportSharedTable(sharedTable: SharedTable): {[any]: any}
	const result: {[any]: any} = {}
	for key, value in sharedTable :: any do
		if typeof(value) == 'SharedTable' then
			result[key] = exportSharedTable(value)
		else
			result[key] = value
		end
	end
	return result
end

const function worldToTileCoords(worldPosition: Vector3, worldOrigin: Vector3, tileSize: number, cellSize: number): Vector3
	const tileSizeWorld = tileSize * cellSize
	const tileX = (worldPosition.X - worldOrigin.X) // tileSizeWorld
	const tileZ = (worldPosition.Z - worldOrigin.Z) // tileSizeWorld
	return Vector3.new(tileX, tileZ, 0)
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

const function getViewerTileCoords(worldOrigin: Vector3, tileSize: number, cellSize: number): Vector3
	const worldPosition = getViewerPosition()
	return worldToTileCoords(worldPosition, worldOrigin, tileSize, cellSize)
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
	if drawMode == 'heightfield' and intermediates.Heightfield ~= nil then
		DebugUtils.drawHeightfieldSolid(commands, intermediates.Heightfield)
	end
	if drawMode == 'heightfieldWalkable' and intermediates.Heightfield ~= nil then
		DebugUtils.drawHeightfieldWalkable(commands, intermediates.Heightfield)
	end
	if drawMode == 'compactHeightfield' and intermediates.CompactHeightfield ~= nil then
		DebugUtils.drawCompactHeightfieldSolid(commands, intermediates.CompactHeightfield)
	end
	if drawMode == 'compactDistance' and intermediates.CompactHeightfield ~= nil then
		DebugUtils.drawCompactHeightfieldDistances(commands, intermediates.CompactHeightfield)
	end
	if drawMode == 'compactRegions' and intermediates.CompactHeightfield ~= nil then
		DebugUtils.drawCompactHeightfieldRegions(commands, intermediates.CompactHeightfield)
	end
	if drawMode == 'regionConnections' and intermediates.CompactHeightfield ~= nil and intermediates.ContourSet ~= nil then
		DebugUtils.drawCompactHeightfieldRegions(commands, intermediates.CompactHeightfield)
		DebugUtils.drawRegionConnections(commands, intermediates.ContourSet)
	end
	if drawMode == 'heightfieldLayers' and intermediates.HeightfieldLayerSet ~= nil then
		DebugUtils.drawHeightfieldLayers(commands, intermediates.HeightfieldLayerSet)
	end
	if drawMode == 'rawContours' and intermediates.ContourSet ~= nil then
		DebugUtils.drawRawContours(commands, intermediates.ContourSet, 1)
	end
	if drawMode == 'contours' and intermediates.ContourSet ~= nil then
		DebugUtils.drawSimplifiedContours(commands, intermediates.ContourSet)
	end
	if drawMode == 'bothContours' and intermediates.ContourSet ~= nil then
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
		DebugUtils.drawPolyMeshNeighbors(commands, intermediates.PolyMesh, intermediates.PolyMesh.cellHeight * 3)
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

const function rebuildTileAt(context: Navcast.BuildContext, buildInput: Types.DemoBuildInput, tileCoords: Vector3)
	table.insert(JobQueue, function(worker: Actor)
		worker:SendMessage('BuildTile', WorkerOutput, getJobId(), buildInput, tileCoords.X, tileCoords.Y)
	end)
end

const function rebuildSolo(context: Navcast.BuildContext, buildInput: Types.DemoBuildInput)
	table.insert(JobQueue, function(worker: Actor)
		worker:SendMessage('BuildSolo', WorkerOutput, getJobId(), buildInput)
	end)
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

	for _, tileCoords in tiles do
		rebuildTileAt(context, buildInput, tileCoords)
	end
end

const function startNewBuild(options: Types.DemoBuildOptions): Types.DemoBuildInput
	clearAllDrawnIntermediates()
	advanceJobShift()
	return TileBuilder.createBuildInput(options)
end

const function drawDemoWindow()
	const demoType = Iris.State('tile')
	const cellSize = Iris.State(1)
	const cellHeight = Iris.State(1)
	const rasterizeTerrain = Iris.State(true)
	const terrainMaxSearchRange = Iris.State(512)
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
	const preserveAllIntermediates = Iris.State(true)
	const drawMode = Iris.State(DemoState.DrawMode)
	const buildAllTiles = Iris.State(true)
	const reuseLastInputBounds = Iris.State(true)
	const liveBuildTiles = Iris.State(false)
	const tileSize = Iris.State(48)

	const function collectOptions(): Types.DemoBuildOptions
		const demoType = demoType:get()
		const walkableRadius = agentRadius:get() // cellSize:get()
		const tileSize = if demoType == 'tile' then tileSize:get() else 0
		const borderSize = if demoType == 'tile' then walkableRadius + (4 // cellSize:get()) else 0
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
			DetailSampleMaxError = cellSize:get() * maxSampleError:get(),
			PreserveAllIntermediates = preserveAllIntermediates:get(),
			RasterizeTerrain = rasterizeTerrain:get(),
			TerrainMaxSearchRange = terrainMaxSearchRange:get(),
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
			Iris.Separator()
			Iris.Checkbox({ 'Rasterize Terrain' }, { isChecked = rasterizeTerrain })
			if rasterizeTerrain:get() then
				if Iris.InputNum({ 'Terrain Max Search Range', 1, 1, 1024 }, { number = terrainMaxSearchRange }).hovered() then
					Iris.Tooltip('The max empty distance (in full studs) to search above and below the last detected terrain for more terrain.')
				end
			end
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
		if Iris.Checkbox({ 'Preserve All Intermediates*' }, { isChecked = preserveAllIntermediates }).hovered() then
			Iris.Tooltip({ 'If false, all intermediates but the poly mesh and poly mesh detail\nwill be discarded after building.\n\n*Intermediate data consumes a lot of memory. It is recommended to\n turn this off if building all tiles or large solo meshes.' })
		end
		Iris.SameLine()
		do
			const context = Navcast.DefaultBuildContext
			if liveBuildTiles:get() and demoType:get() == 'tile' then
				const liveRebuildDebounce = Iris.State(0)
				if time() - liveRebuildDebounce:get() > (tileSize:get() / 64) then
					liveRebuildDebounce:set(time())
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
						buildInput = startNewBuild(options)
						DemoState.Result = {
							Type = 'tile',
							Input = buildInput,
							Tiles = {}
						}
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
							end
						end
					end

					if numRebuiltTiles > 0 then
						if didReuseLastBounds then
							context.log('info', 'Rebuilding %d tiles using last computed world bounds', numRebuiltTiles)
						else
							context.log('info', 'Rebuilding %d tiles', numRebuiltTiles)
						end
					end
				end
			end
			const buildButton = Iris.Button('Build')
			if buildButton.clicked() then
				if liveBuildTiles:get() and demoType:get() == 'tile' then
					context.log('warning', 'Disable "Live Build Tiles" before using "Build" option.')
				else
					const options = collectOptions()
					if demoType:get() == 'tile' then
						if buildAllTiles:get() then
							const buildInput = startNewBuild(options)
							context.log('info', 'Rebuilding all tiles...')
							DemoState.Result = DemoState.Result or {
								Type = 'tile',
								Input = buildInput,
								Tiles = {}
							}
							rebuildAllTiles(context, buildInput)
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
								context.log('info', 'Starting new build')
								buildInput = startNewBuild(options)
							end
							DemoState.Result = lastResult or {
								Type = 'tile',
								Input = buildInput,
								Tiles = {}
							}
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
						end
					elseif demoType:get() == 'solo' then
						const buildInput = startNewBuild(options)
						DemoState.Result = {
							Type = 'solo' :: 'solo',
							Input = buildInput
						}
						context.log('info', 'Rebuilding solo mesh...')
						rebuildSolo(context, buildInput)
					end
				end
			end
			const clearButton = Iris.Button('Clear')
			if clearButton.clicked() then
				if DemoState.Result == nil then
					context.log('info', 'Nothing to clear!')
				else
					advanceJobShift()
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
			if preserveAllIntermediates:get() then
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
			end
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

const function updateBuildQueue()
	if #JobQueue > 0 and ActiveJobCount == 0 then
		for i = 1, WORKER_COUNT do
			const startJob = table.remove(JobQueue, 1)
			if startJob ~= nil then
				startJob(Workers[i])
				ActiveJobCount += 1
			else
				break
			end
		end
	end
end

type SoloBuild = {
	Type: 'solo',
	Intermediates: Types.DemoIntermediates
}

type TileBuild = {
	Type: 'tile',
	TileCoords: Vector3,
	Intermediates: Types.DemoIntermediates
}

type Build = SoloBuild | TileBuild

const function updateResult()
	const result = DemoState.Result
	const drawQueue = DemoState.DrawQueue
	const context = Navcast.DefaultBuildContext
	local completedJobs = 0
	local builtTiles = 0
	for jobId: number, build: Build in WorkerOutput :: any do
		completedJobs += 1
		if result == nil then
			continue
		end
		if bit32.rshift(jobId, 24) ~= JobShiftId then
			continue
		end
		if build.Type == 'solo' then
			if result.Type == 'solo' then
				builtTiles += 1
				build = exportSharedTable(build :: any)
				result.Intermediates = build.Intermediates
				const debugDraw = DemoState.DrawContexts.Solo
				drawQueue[debugDraw] = build.Intermediates
			end
		elseif build.Type == 'tile' then
			if result.Type == 'tile' then
				builtTiles += 1
				build = exportSharedTable(build :: any)
				const tileCoords = build.TileCoords
				result.Tiles[tileCoords] = build
				const debugDraw = getDebugDrawForTile(tileCoords)
				if debugDraw then
					drawQueue[debugDraw] = build.Intermediates
				end
			end
		end
	end
	if builtTiles > 0 then
		context.log('info', 'Built %d new tiles.', builtTiles)
	end
	if completedJobs > 0 then
		ActiveJobCount -= completedJobs
	end
	SharedTable.clear(WorkerOutput)
end

const function navcastDemo()
	drawDemoWindow()
	updateBuildQueue()
	updateResult()
	updateDrawQueue()
end

Iris:Connect(navcastDemo)