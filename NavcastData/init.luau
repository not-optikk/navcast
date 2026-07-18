--!strict
const NavcastData = {}

const Types = require('@self/Types')
export type BufferArray = Types.BufferArray
export type PolyMeshStruct = Types.PolyMeshStruct
export type PolyMeshDetailStruct = Types.PolyMeshDetailStruct
export type CompactHeightfieldStruct = Types.CompactHeightfieldStruct
export type HeightfieldLayerStruct = Types.HeightfieldLayerStruct

const Mesh = require('@self/Mesh')
NavcastData.PolyMesh = Mesh

const MeshDetail = require('@self/MeshDetail')
NavcastData.PolyMeshDetail = MeshDetail

const CompactHeightfield = require('@self/CompactHeightfield')
NavcastData.CompactHeightfield = CompactHeightfield

const HeightfieldLayers = require('@self/HeightfieldLayers')
NavcastData.HeightfieldLayers = HeightfieldLayers

return table.freeze(NavcastData)