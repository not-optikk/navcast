# Navcast

Navcast is an ongoing project that ports Recast Navigation's [Recast](https://recastnav.com/), a navmesh generation library, to Luau. Navcast aims to provide an open interface for developers in closed Luau ecosystems (e.g. Roblox) to create their own tailored navmesh and pathfinding.

## Capabilities

Navcast implements most of the standard Recast build pipeline. It takes input geometry (triangle soup) and outputs useful, parameterized navmesh geometry and metadata. It is currently up to the user to do anything with that geometry. Typically, a pathfinding runtime takes the raw navmesh geometry and metadata and converts it into a suitable runtime navmesh.

Building a new navmesh from scratch does not stray far from the reference material:
```luau
const Navcast = require('./Navcast')

-- 1. Rasterize your input geometry into voxels.
Navcast.rasterizeTris(...)

-- 2. Clean up the raw voxel data.
Navcast.filterLowHangingWalkableObstacles(...)
Navcast.filterLedgeSpans(...)
Navcast.filterWalkableLowHeightSpans(...)

-- 3. Finalize raw voxel data into discrete, walkable cells with additional metadata.
Navcast.buildCompactHeightfield(...)

-- 4. Filter remaining walkable cells.
Navcast.erodeWalkableArea(...)

-- 5. Build regions, which define contour boundaries for polygonization.
Navcast.buildDistanceField(...)
Navcast.buildRegions(...)

-- 6. Extract contours from region and physical boundaries.
Navcast.buildContours(...)

-- 7. Triangulate the contours to create navmesh polygons.
Navcast.buildPolyMesh(...)

-- 8. Create mesh detail with higher resolution height data.
Navcast.buildPolyMeshDetail(...)
```

Note that there is not just a single `buildNavMesh` function with a big list of options. This is intended; it is up to you to create that `buildNavMesh` function, incorporating Navcast and splicing in your own logic as needed.

## Modules

- `Navcast` - All of the main navmesh generation logic. This is the only essential module in this repository.
- `DebugUtils` - Contains functions to help create debug visualizations for navmesh data.
- `NavcastData` - Contains functions to serialize pertinent navmesh data and to read back the serialized data for processing.
- `Extras` - Contains some example logic to work with navmesh data that does not belong in the main `Navcast` module.
- `RobloxNavcastDemo` - Contains a Recast-inspired demo that runs on the Roblox client showcasing Navcast's main capabilities, using code from the `Extras` module.

## Getting Started

Until there is proper documentation, the best starting point I have to offer is the source code of the Roblox demo. It provides some examples of custom rasterization that handle Roblox geometry better, and showcases two main styles of navmesh generation: tiled and solo generation. Tiled generation is recommended for most cases, especially for runtime usage and parallel capabilities.

`NavcastData` is provided to cover serializing and reading data structures you might need in your runtime, but you can by all means implement this yourself. However, some form of serialization and/or compression is recommended for whatever data you intend to keep, since the plain Navcast build data can be very large.

## Known Issues

- There is currently no documentation.
- Rasterization is very costly. Depending on the input geometry and parameters, this step may cause noticeably degraded performance.
- In an effort to get things going, many of the ported algorithms across different build stages are not yet well-tuned for Luau. A lot of avoidable heap stress should be expected until things can be refined.
- Certain functions from Recast are not yet implemented. This is mostly because they did not seem particularly useful to include for typical Luau workflows.
- Until this project has had some more time in the oven, it should be considered unstable software with yet-to-be-discovered bugs.

## Credits

This project is ultimately possible thanks to the hard work of many other people contributing to Recast.

[Iris](https://sirmallard.github.io/Iris/) powers the demo ui.