--!strict
const DebugUtils = {}

const Types = require('@self/Types')
export type Triangles = Types.Triangles
export type Quads = Types.Quads
export type Lines = Types.Lines
export type Points = Types.Points
export type Boxes = Types.Boxes
export type Labels = Types.Labels
export type DrawCommand = Types.DrawCommand

const NavcastDebug = require('@self/NavcastDebug')
DebugUtils.drawHeightfieldSolid = NavcastDebug.drawHeightfieldSolid
DebugUtils.drawHeightfieldWalkable = NavcastDebug.drawHeightfieldWalkable
DebugUtils.drawCompactHeightfieldSolid = NavcastDebug.drawCompactHeightfieldSolid
DebugUtils.drawCompactHeightfieldRegions = NavcastDebug.drawCompactHeightfieldRegions
DebugUtils.drawCompactHeightfieldDistances = NavcastDebug.drawCompactHeightfieldDistances
DebugUtils.drawCompactHeightfieldRegions = NavcastDebug.drawCompactHeightfieldRegions
DebugUtils.drawHeightfieldLayers = NavcastDebug.drawHeightfieldLayers
DebugUtils.drawRegionConnections = NavcastDebug.drawRegionConnections
DebugUtils.drawRawContours = NavcastDebug.drawRawContours
DebugUtils.drawSimplifiedContours = NavcastDebug.drawSimplifiedContours
DebugUtils.drawPolyMesh = NavcastDebug.drawPolyMesh
DebugUtils.drawPolyMeshNeighbors = NavcastDebug.drawPolyMeshNeighbors
DebugUtils.drawPolyMeshDetail = NavcastDebug.drawPolyMeshDetail

return table.freeze(DebugUtils)