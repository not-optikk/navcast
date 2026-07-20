--!strict
--!native
--!optimize 2
const Actor = script:GetActor()
const Navcast = require('../../Navcast')
const Types = require('../Types')
const TileBuilder = require('../TileBuilder')

if Actor == nil then
	return
end

Actor:BindToMessageParallel('BuildTile', function(output: SharedTable, jobId: number, buildInput: Types.DemoBuildInput, tileX: number, tileZ: number)
	const context = Navcast.DefaultBuildContext
	const result = TileBuilder.rebuildTileAt(context, buildInput, Vector3.new(tileX, tileZ, 0))
	context.startTimer('WriteOutResult')
	output[jobId] = result
	context.stopTimer('WriteOutResult')
end)

Actor:BindToMessage('BuildSolo', function(output: SharedTable, jobId: number, buildInput: Types.DemoBuildInput)
	const context = Navcast.DefaultBuildContext
	const result = TileBuilder.rebuildSolo(context, buildInput)
	context.startTimer('WriteOutResult')
	output[jobId] = result
	context.stopTimer('WriteOutResult')
end)