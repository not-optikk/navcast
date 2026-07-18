# Navcast

Navcast is a Luau port of Recast Navigation's [Recast](https://recastnav.com/), a navmesh generation library, with certain caveats and opinionated modifications.

## Details

As of now, this is not a "batteries included" navigation library; it was created for advanced users to bring into embedded environments (e.g. Roblox) for full control over navigable geometry and pathfinding capabilities for agents.

This implementation does not even come close to matching the speed and efficiency of Recast. You may not find any use in Navcast if you are unable to generate most of the navmesh in your development environment. Dynamic obstacles will certainly need to be offloaded to your pathfinding runtime.

This has become a very lengthy project, picked up and put back down over many months. There are some inconsistencies across certain stages of the ported Recast algorithms as my preference for how to approach certain things changed. However, I've done my best to keep the external api as consistent as possible.

Certain functions from Recast are not yet implemented, mostly because they did not seem likely to be used for typical workflows in Luau.

Certain assertions/errors from Recast that are not relevant in Luau are preserved because they impose certain limits that are assumed to be in place for serialization purposes. However, it's very easy to ignore/remove/modify these errors if it makes sense to do so for your own use.

This port was created by hand and has not gone through rigorous testing. If something looks right, but isn't, then it has likely gone unnoticed. "Here be dragons"?

## Modules

- `Navcast` - All of the main navmesh generation logic. This is the only essential module in this repository.
- `DebugUtils` - Contains functions to help create debug visualizations for navmesh data.
- `NavcastData` - Contains functions to serialize pertinent navmesh data and to read back the serialized data for processing.
- `Extras` - Contains some example logic to work with navmesh data that does not belong in the main `Navcast` module.
- `RobloxNavcastDemo` - Contains a Recast-inspired demo that runs on the Roblox client showcasing Navcast's main capabilities, using code from the `Extras` module.

## Using Navcast

The intended workflow is something like this:
1. Build navmesh data with `Navcast`.
2. Serialize whatever results you need for your pathfinding runtime.
3. Have your pathfinding runtime load the serialized data via streaming in or loading all at once.

`NavcastData` is provided to cover serializing and reading data structures you might need in your runtime, but you can by all means implement this yourself. However, some form of serialization and/or compression is recommended for whatever data you intend to keep, since the plain Navcast build data can be very large.

The demo and source code in `RobloxNavcastDemo` is your best starting point for learning what's available. Proper documentation is not available at this time. Being familiar with the reference material, Recast, may also help you to get started.

## Credits

This project is ultimately possible thanks to the hard work of many other people contributing to Recast.

[Iris](https://sirmallard.github.io/Iris/) powers the demo ui.