--!strict
--!native
--!optimize 2
const Types = require('./Types')
const Common = {}

function Common.getDirOffsetX(direction: number)
	-- maps direction ids [0, 1, 2, 3] to x offsets: [0, 1, 0, -1]
	return bit32.extract(0b01100100, bit32.lshift(direction, 1), 2)-1
end

function Common.getDirOffsetY(direction: number)
	-- maps direction ids [0, 1, 2, 3] to y offsets: [0, 1, 0, -1]
	return bit32.extract(0b00011001, bit32.lshift(direction, 1), 2)-1
end

function Common.setConnection(span: Types.CompactSpan, direction: number, value: number)
	span.connections = bit32.replace(span.connections, value, direction * 6, 6)
end

function Common.getConnection(span: Types.CompactSpan, direction: number): number
	return bit32.extract(span.connections, direction * 6, 6)
end

Common.MULTIPLE_REGIONS = 0
Common.MESH_NULL_INDEX = -1
Common.EXTERNAL_LINK_FLAG = 0x8000
Common.BORDER_VERTEX = 0x10000
Common.CONTOUR_REGION_MASK = 0xffff
Common.AREA_BORDER = 0x20000

Common.NULL_AREA = 0
Common.WALKABLE_AREA = 63
Common.BORDER_REGION = 0x8000

Common.SPAN_HEIGHT_BITS = 13
Common.SPAN_MAX_HEIGHT = bit32.lshift(1, Common.SPAN_HEIGHT_BITS) - 1
Common.SPANS_PER_POOL = 2048

Common.NOT_CONNECTED = 0x3f
Common.MAX_HEIGHTFIELD_HEIGHT = 0xffff

Common.DETAIL_EDGE_BOUNDARY = 0x1

Common.CONTOUR_TESS_WALL_EDGES = 0x1
Common.CONTOUR_TESS_AREA_EDGES = 0x2

return table.freeze(Common)