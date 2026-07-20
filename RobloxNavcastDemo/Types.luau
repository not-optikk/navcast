--!strict
const Navcast = require('../Navcast')
const DebugDraw = require('../Extras/DebugDraw')

export type DemoBuildOptions = {
	CellSize: number,
	CellHeight: number,
	TileSize: number,
	WalkableHeight: number,
	WalkableClimb: number,
	WalkableRadius: number,
	WalkableSlopeAngle: number,
	BorderSize: number,
	MinRegionArea: number,
	MergeRegionArea: number,
	MaxSimplificationError: number,
	MaxEdgeLength: number,
	MaxVertsPerPoly: number,
	DetailSampleDistance: number,
	DetailSampleMaxError: number,
	Partitioning: 'watershed' | 'monotone' | 'layers',
	FilterLowHangingWalkableObstacles: boolean,
	FilterLedgeSpans: boolean,
	FilterWalkableLowHeightSpans: boolean,
	PreserveAllIntermediates: boolean,
	RasterizeTerrain: boolean,
	TerrainMaxSearchRange: number,
}

export type DemoBuildInput = {
	BoundsMin: Vector3,
	BoundsMax: Vector3,
	BuildOptions: DemoBuildOptions
}

export type DemoIntermediates = {
	Heightfield: Navcast.Heightfield?,
	CompactHeightfield: Navcast.CompactHeightfield?,
	HeightfieldLayerSet: Navcast.HeightfieldLayerSet?,
	ContourSet: Navcast.ContourSet?,
	PolyMesh: Navcast.PolyMesh,
	PolyMeshDetail: Navcast.PolyMeshDetail,
}

export type SoloDemoResult = {
	Type: 'solo',
	Input: DemoBuildInput,
	Intermediates: DemoIntermediates?
}

export type TileDemoResult = {
	Type: 'tile',
	Input: DemoBuildInput,
	Tiles: {
		[Vector3]: {
			Intermediates: DemoIntermediates
		}
	}
}

export type DemoResult = SoloDemoResult | TileDemoResult

export type DemoState = {
	Result: DemoResult?,
	BuildOptions: DemoBuildOptions?,
	DrawMode: string,
	DrawContexts: {
		Solo: DebugDraw.DebugDraw,
		Tile: {
			[Vector3]: DebugDraw.DebugDraw
		}
	},
	DrawQueue: {
		[DebugDraw.DebugDraw]: DemoIntermediates?
	}
}

return nil