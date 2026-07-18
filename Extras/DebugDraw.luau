--!strict
--[[
	This file is an example drawing utility which implements the debug drawing primitives defined in
	DebugUtils/Types.luau using Roblox Instances.
--]]
const RunService = game:GetService('RunService')
const DebugUtils = require('../DebugUtils')

const DebugDraw = {}
DebugDraw.__index = DebugDraw

export type DebugDraw = setmetatable<{
	Wireframe: WireframeHandleAdornment,
	Commands: {() -> ()},
	CommandBatchSize: number,
	UpdateConnection: RBXScriptConnection?
}, typeof(DebugDraw)>

const Workspace = game:GetService('Workspace')
if not Workspace.WorldPivot:FuzzyEq(CFrame.identity) then
	warn('Workspace pivot is not equal to CFrame.identity; DebugDraw may draw primitives in unexpected locations')
end

const DebugDrawFolder = Instance.new('Folder')
DebugDrawFolder.Name = 'DebugDraw'
DebugDrawFolder.Parent = Workspace

const PartTemplate = Instance.new('Part')
PartTemplate.Material = Enum.Material.SmoothPlastic
PartTemplate.TopSurface = Enum.SurfaceType.Smooth
PartTemplate.BottomSurface = Enum.SurfaceType.Smooth
PartTemplate.Anchored = true
PartTemplate.CastShadow = false
PartTemplate.CanCollide = false
PartTemplate.CanQuery = false
PartTemplate.CanTouch = false
PartTemplate.Locked = true

const WedgePartTemplate = PartTemplate:Clone()
WedgePartTemplate.Shape = Enum.PartType.Wedge

const function GetColorAndTransparency(color: number): (Color3, number)
	const r = bit32.band(color, 0xff)
	const g = bit32.band(bit32.rshift(color, 8), 0xff)
	const b = bit32.band(bit32.rshift(color, 16), 0xff)
	const a = bit32.band(bit32.rshift(color, 24), 0xff)
	return Color3.fromRGB(r, g, b), 1 - (a / 255)
end

const function ProcessCommands(debugDraw: DebugDraw)
	const commands = debugDraw.Commands
	if #commands == 0 then
		return
	end
	for index = 1, math.min(debugDraw.CommandBatchSize, #commands) do
		const top = table.remove(commands) :: () -> ()
		top()
	end
end

const function DrawTri(a: Vector3, b: Vector3, c: Vector3, color: Color3, transparency: number, parent: Instance)
	local ab, ac, bc = b - a, c - a, c - b
	const abd, acd, bcd = ab:Dot(ab), ac:Dot(ac), bc:Dot(bc)

	if abd > acd and abd > bcd then
		c, a = a, c
	elseif acd > bcd and acd > abd then
		a, b = b, a
	end

	ab, ac, bc = b - a, c - a, c - b
	const right = ac:Cross(ab).Unit
	const up = bc:Cross(right).Unit
	const back = bc.Unit
	const height = math.abs(ab:Dot(up))
	const wedge0 = WedgePartTemplate:Clone()
	wedge0.Size = Vector3.new(0, height, math.abs(ab:Dot(back)))
	wedge0.CFrame = CFrame.fromMatrix((a + b) / 2, right, up, back)
	wedge0.Color = color
	wedge0.Transparency = transparency
	wedge0.Parent = parent
	const wedge1 = WedgePartTemplate:Clone()
	wedge1.Size = Vector3.new(0, height, math.abs(ac:Dot(back)))
	wedge1.CFrame = CFrame.fromMatrix((a + c) / 2, -right, up, -back)
	wedge1.Color = color
	wedge1.Transparency = transparency
	wedge1.Parent = parent
end

const function DrawBox(cframe: CFrame, size: Vector3, color: Color3, transparency: number, parent: Instance)
	const box = PartTemplate:Clone()
	box.CFrame = cframe
	box.Size = size
	box.Color = color
	box.Transparency = transparency
	box.Parent = parent
end

const function DrawLine(wire: WireframeHandleAdornment, p0: Vector3, p1: Vector3, color: Color3, transparency: number, thickness: number)
	wire.Thickness = thickness
	wire.Color3 = color
	-- Transparency for wireframe lines disabled for visibility
	wire.Transparency = 0
	-- wire.Transparency = transparency
	wire:AddLine(p0, p1)
end

const function DrawPoint(wire: WireframeHandleAdornment, point: Vector3, color: Color3, transparency: number, size: number)
	wire.Color3 = color
	wire.Thickness = 12
	-- Transparency for wireframe lines disabled for visibility
	wire.Transparency = 0
	-- wire.Transparency = transparency
	wire:AddLines({
		point - Vector3.xAxis * size, point + Vector3.xAxis * size,
		point - Vector3.yAxis * size, point + Vector3.yAxis * size,
		point - Vector3.zAxis * size, point + Vector3.zAxis * size,
	})
end

const function DrawLabel(wire: WireframeHandleAdornment, position: Vector3, text: string, color: Color3)
	wire.Color3 = color
	wire.Transparency = 0
	wire:AddText(position, text)
end

function DebugDraw.new(name: string?, commandBatchSize: number?): DebugDraw
	const Wireframe = Instance.new('WireframeHandleAdornment')
	Wireframe.Name = if name ~= nil then name else 'DebugDraw'
	Wireframe.AlwaysOnTop = false
	Wireframe.ZIndex = 0
	Wireframe.Adornee = Workspace
	Wireframe.Parent = DebugDrawFolder
	const self = setmetatable({
		Wireframe = Wireframe,
		Commands = {},
		CommandBatchSize = if commandBatchSize ~= nil then commandBatchSize else 512
	}, DebugDraw) :: any
	self.UpdateConnection = RunService.Heartbeat:Connect(function()
		if not self.UpdateConnection or not self.UpdateConnection.Connected then
			return
		end
		ProcessCommands(self)
	end)
	return self
end

function DebugDraw.Clear(self: DebugDraw)
	self.Wireframe:Clear()
	self.Wireframe:ClearAllChildren()
	table.clear(self.Commands)
end

function DebugDraw.Destroy(self: DebugDraw)
	self:Clear()
	self.Wireframe:Destroy()
	if self.UpdateConnection and self.UpdateConnection.Connected then
		self.UpdateConnection:Disconnect()
	end
end

function DebugDraw.DrawTriangles(self: DebugDraw, triangles: DebugUtils.Triangles)
	const positions = triangles.positions
	const numTris = #positions // 3
	const colors = triangles.colors
	const parent = self.Wireframe

	for index = 1, numTris do
		const triBase = (index - 1) * 3
		const color, transparency = GetColorAndTransparency(colors[index])
		const a, b, c = positions[triBase+1], positions[triBase+2], positions[triBase+3]
		table.insert(self.Commands, function()
			DrawTri(a :: any, b :: any, c :: any, color, transparency, parent)
		end)
	end
end

function DebugDraw.DrawQuads(self: DebugDraw, quads: DebugUtils.Quads)
	const positions = quads.positions
	const numQuads = #positions // 4
	const colors = quads.colors
	const parent = self.Wireframe

	for index = 1, numQuads do
		const quadBase = (index - 1) * 4
		const color, transparency = GetColorAndTransparency(colors[index])
		const a, b, c, d = positions[quadBase+1], positions[quadBase+2], positions[quadBase+3], positions[quadBase+4]
		const center = (a + b + c + d) / 4
		const size = vector.max(a, b, c, d) - vector.min(a, b, c, d)
		table.insert(self.Commands, function()
			DrawBox(CFrame.new(center :: any), size :: any, color, transparency, parent)
		end)
	end
end

function DebugDraw.DrawBoxes(self: DebugDraw, boxes: DebugUtils.Boxes)
	const positions = boxes.positions
	const sizes = boxes.sizes
	const colors = boxes.colors
	const parent = self.Wireframe
	
	for index, position in positions do
		const cframe, size = CFrame.new(position :: any), sizes[index]
		const color, transparency = GetColorAndTransparency(colors[index])
		table.insert(self.Commands, function()
			DrawBox(cframe, size :: any, color, transparency, parent)
		end)
	end
end

function DebugDraw.DrawLines(self: DebugDraw, lines: DebugUtils.Lines)
	const positions = lines.positions
	const numLines = #positions // 2
	const colors = lines.colors
	const thickness = lines.thickness
	const wire = self.Wireframe

	for index = 1, numLines do
		const lineBase = (index - 1) * 2
		const p0, p1 = positions[lineBase+1], positions[lineBase+2]
		const color, transparency = GetColorAndTransparency(colors[index])
		table.insert(self.Commands, function()
			DrawLine(wire, p0 :: any, p1 :: any, color, transparency, thickness)
		end)
	end
end

function DebugDraw.DrawPoints(self: DebugDraw, points: DebugUtils.Points)
	const positions = points.positions
	const colors = points.colors
	const size = points.size * 0.01
	const wire = self.Wireframe

	for index, position in positions do
		const color, transparency = GetColorAndTransparency(colors[index])
		table.insert(self.Commands, function()
			DrawPoint(wire, position :: any, color, transparency, size)
		end)
	end
end

function DebugDraw.DrawLabels(self: DebugDraw, labels: DebugUtils.Labels)
	const positions = labels.positions
	const textList = labels.text
	const colors = labels.colors
	const wire = self.Wireframe
	self.Wireframe.Transparency = 0

	for index, position in positions do
		const text = textList[index]
		const color = GetColorAndTransparency(colors[index])
		table.insert(self.Commands, function()
			DrawLabel(wire, position :: any, text, color)
		end)
	end
end

function DebugDraw.ExecuteDrawCommand(self: DebugDraw, command: DebugUtils.DrawCommand)
	if command.type == 'triangles' then
		self:DrawTriangles(command)
	elseif command.type == 'quads' then
		self:DrawQuads(command)
	elseif command.type == 'boxes' then
		self:DrawBoxes(command)
	elseif command.type == 'lines' then
		self:DrawLines(command)
	elseif command.type == 'points' then
		self:DrawPoints(command)
	elseif command.type == 'labels' then
		self:DrawLabels(command)
	end
end

function DebugDraw.ExecuteDrawCommands(self: DebugDraw, commands: {DebugUtils.DrawCommand})
	for _, command in commands do
		self:ExecuteDrawCommand(command)
	end
end

return table.freeze(DebugDraw)