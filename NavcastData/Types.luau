--!strict
export type BufferArray = {
	read data: buffer,
	read offset: number,
	read count: number,
	read stride: number
}

export type PolyMeshStruct = {
	read data: buffer,
	read maxVerticesPerPoly: number,
	read offset: number,
	read borderSize: number,
	read cellSize: number,
	read cellHeight: number,
	read boundsMin: vector,
	read boundsMax: vector,
	read vertices: BufferArray,
	read polys: BufferArray,
	read neighbors: BufferArray,
	read regions: BufferArray,
	read flags: BufferArray,
	read areas: BufferArray
}

export type PolyMeshDetailStruct = {
	read data: buffer,
	read offset: number,
	read meshes: BufferArray,
	read vertices: BufferArray,
	read triangles: BufferArray
}

export type HeightfieldLayerStruct = {
	read data: buffer,
	read offset: number,
	read cellSize: number,
	read cellHeight: number,
	read width: number,
	read height: number,
	read boundsMin: vector,
	read boundsMax: vector,
	read min: vector,
	read max: vector,
	read heights: BufferArray,
	read areas: BufferArray,
	read connections: BufferArray
}

export type CompactHeightfieldStruct = {
	read data: buffer,
	read offset: number,
	read width: number,
	read height: number,
	read walkableHeight: number,
	read walkableClimb: number,
	read borderSize: number,
	read maxDistance: number,
	read maxRegions: number,
	read distances: BufferArray,
	read boundsMin: vector,
	read boundsMax: vector,
	read cellSize: number,
	read cellHeight: number,
	read areas: BufferArray,
	read cells: BufferArray,
	read spans: BufferArray,
}

return nil