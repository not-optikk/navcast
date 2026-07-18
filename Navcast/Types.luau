--!strict
export type BuildContextMessageType = 'info' | 'warning' | 'error'

export type BuildContext = {
	log: (messageType: BuildContextMessageType, messageFormat: string, ...any) -> (),
	startTimer: (label: string) -> (),
	stopTimer: (label: string) -> ()
}

export type Heightfield = {
	width: number,
	height: number,
	boundsMin: vector,
	boundsMax: vector,
	spans: {Span?},
	spanPool: {Span?},
	cellSize: number,
	cellHeight: number,
}

export type Span = {
	min: number,
	max: number,
	area: number,
	next: Span?
}

export type CompactSpan = {
	y: number,
	height: number,
	region: number,
	connections: number,
}

export type CompactCell = {
	index: number,
	count: number,
}

export type CompactHeightfield = {
	width: number,
	height: number,
	walkableHeight: number,
	walkableClimb: number,
	borderSize: number,
	maxDistance: number,
	maxRegions: number,
	distances: {number},
	boundsMin: vector,
	boundsMax: vector,
	cellSize: number,
	cellHeight: number,
	areas: {number},
	cells: {CompactCell},
	spans: {CompactSpan},
	spanCount: number,
}

export type Contour = {
	vertices: {vector},
	connections: {number},
	rawVertices: {vector},
	rawConnections: {number},
	region: number,
	area: number,
}

export type ContourSet = {
	contours: {Contour},
	boundsMin: vector,
	boundsMax: vector,
	cellSize: number,
	cellHeight: number,
	width: number,
	height: number,
	borderSize: number,
	maxError: number
}

export type ContourHole = {
	contour: Contour,
	minX: number,
	minZ: number,
	leftmost: number,
}

export type ContourRegion = {
	outline: Contour,
	holes: {ContourHole},
}

export type PolyMesh = {
	vertices: {vector},
	polys: {number},
	regions: {number},
	flags: {number},
	areas: {number},
	numVertices: number,
	numPolys: number,
	maxPolys: number,
	maxVerticesPerPoly: number,
	boundsMin: vector,
	boundsMax: vector,
	cellSize: number,
	cellHeight: number,
	borderSize: number,
	maxEdgeError: number,
}

export type PolyMeshDetail = {
	meshes: {number},
	vertices: {vector},
	triangles: {number},
	numMeshes: number,
	numVertices: number,
	numTriangles: number
}

export type HeightfieldLayer = {
	boundsMin: vector,
	boundsMax: vector,
	cellSize: number,
	cellHeight: number,
	width: number,
	height: number,
	min: vector,
	max: vector,
	heights: {number},
	areas: {number},
	connections: {number}
}

export type HeightfieldLayerSet = {
	layers: {HeightfieldLayer}
}

return nil