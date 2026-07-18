--!strict
const Navcast = {}

const Types = require('@self/Types')
export type BuildContext = Types.BuildContext
export type Heightfield = Types.Heightfield
export type Span = Types.Span
export type CompactSpan = Types.CompactSpan
export type CompactCell = Types.CompactCell
export type CompactHeightfield = Types.CompactHeightfield
export type HeightfieldLayer = Types.HeightfieldLayer
export type HeightfieldLayerSet = Types.HeightfieldLayerSet
export type Contour = Types.Contour
export type ContourSet = Types.ContourSet
export type ContourHole = Types.ContourHole
export type ContourRegion = Types.ContourRegion
export type PolyMesh = Types.PolyMesh
export type PolyMeshDetail = Types.PolyMeshDetail

const DefaultBuildContext: BuildContext = {
	log = function(messageType, message, ...)
		const formattedMessage = string.format(message, ...)
		if messageType == 'info' then
			print(`Info: {formattedMessage}`)
		elseif messageType == 'warning' then
			warn(`Warning: {formattedMessage}`)
		elseif messageType == 'error' then
			warn(`Error: {formattedMessage}`)
		end
	end,
	startTimer = function(label)
		debug.profilebegin(label)
	end,
	stopTimer = function(label)
		debug.profileend()
	end
}

const DummyBuildContext: BuildContext = {
	log = function() end,
	startTimer = function() end,
	stopTimer = function() end
}

Navcast.DefaultBuildContext = DefaultBuildContext
Navcast.DummyBuildContext = DummyBuildContext

const MeshInput = require('@self/MeshInput')
Navcast.calculateMeshBounds = MeshInput.calculateMeshBounds
Navcast.markWalkableTriangles = MeshInput.markWalkableTriangles
Navcast.clearUnwalkableTriangles = MeshInput.clearUnwalkableTriangles

const Rasterization = require('@self/Rasterization')
Navcast.addSpan = Rasterization.addSpan
Navcast.rasterizeTri = Rasterization.rasterizeTri
Navcast.rasterizeTris = Rasterization.rasterizeTris

const Heightfield = require('@self/Heightfield')
Navcast.createHeightfield = Heightfield.createHeightfield
Navcast.calculateGridSize = Heightfield.calculateGridSize
Navcast.getHeightfieldSpanCount = Heightfield.getHeightfieldSpanCount

const Filter = require('@self/Filter')
Navcast.filterLedgeSpans = Filter.filterLedgeSpans
Navcast.filterLowHangingWalkableObstacles = Filter.filterLowHangingWalkableObstacles
Navcast.filterWalkableLowHeightSpans = Filter.filterWalkableLowHeightSpans

const CompactHeightfield = require('@self/CompactHeightfield')
Navcast.buildCompactHeightfield = CompactHeightfield.buildCompactHeightfield

const Area = require('@self/Area')
Navcast.erodeWalkableArea = Area.erodeWalkableArea
Navcast.markBoxArea = Area.markBoxArea
Navcast.markConvexPolyArea = Area.markConvexPolyArea
Navcast.markCylinderArea = Area.markCylinderArea

const Layers = require('@self/Layers')
Navcast.buildHeightfieldLayers = Layers.buildHeightfieldLayers

const Region = require('@self/Region')
Navcast.buildRegionsMonotone = Region.buildRegionsMonotone
Navcast.buildDistanceField = Region.buildDistanceField
Navcast.buildRegions = Region.buildRegions
Navcast.buildLayerRegions = Region.buildLayerRegions

const Contour = require('@self/Contour')
Navcast.buildContours = Contour.buildContours

const Mesh = require('@self/Mesh')
Navcast.buildPolyMesh = Mesh.buildPolyMesh
Navcast.mergePolyMeshes = Mesh.mergePolyMeshes
Navcast.copyPolyMesh = Mesh.copyPolyMesh

const MeshDetail = require('@self/MeshDetail')
Navcast.buildPolyMeshDetail = MeshDetail.buildPolyMeshDetail

const Common = require('@self/Common')
Navcast.MULTIPLE_REGIONS = Common.MULTIPLE_REGIONS
Navcast.EXTERNAL_LINK_FLAG = Common.EXTERNAL_LINK_FLAG
Navcast.MESH_NULL_INDEX = Common.MESH_NULL_INDEX
Navcast.BORDER_VERTEX = Common.BORDER_VERTEX
Navcast.CONTOUR_REGION_MASK = Common.CONTOUR_REGION_MASK
Navcast.AREA_BORDER = Common.AREA_BORDER
Navcast.NULL_AREA = Common.NULL_AREA
Navcast.WALKABLE_AREA = Common.WALKABLE_AREA
Navcast.BORDER_REGION = Common.BORDER_REGION
Navcast.SPAN_HEIGHT_BITS = Common.SPAN_HEIGHT_BITS
Navcast.SPAN_MAX_HEIGHT = Common.SPAN_MAX_HEIGHT
Navcast.SPANS_PER_POOL = Common.SPANS_PER_POOL
Navcast.NOT_CONNECTED = Common.NOT_CONNECTED
Navcast.DETAIL_EDGE_BOUNDARY = Common.DETAIL_EDGE_BOUNDARY
Navcast.MAX_HEIGHTFIELD_HEIGHT = Common.MAX_HEIGHTFIELD_HEIGHT

return table.freeze(Navcast)