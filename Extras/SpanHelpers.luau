--!strict
const Navcast = require('../Navcast')
const SPANS_PER_POOL = Navcast.SPANS_PER_POOL

const SpanHelpers = {}

-- Adds a span to a heightfield. When merging spans, the area id of the higher span is used.
-- This attempts to produce a heightfield with expected area ids when rasterizing volumes.
function SpanHelpers.AddSpanMergeHigher(
	heightfield: Navcast.Heightfield,
	x: number, z: number, min: number, max: number,
	areaId: number
)
	const index = (x + z * heightfield.width) + 1
	local prevSpan: Navcast.Span
	local curSpan = heightfield.spans[index]
	local highestAreaId = areaId
	while curSpan do
		if curSpan.min > max then
			break
		end
		if curSpan.max < min then
			prevSpan = curSpan
			curSpan = curSpan.next
		else
			if curSpan.min < min then
				min = curSpan.min
			end
			if curSpan.max > max then
				max = curSpan.max
				highestAreaId = curSpan.area
			end
			const nextSpan = curSpan.next
			const numSpanPool = #heightfield.spanPool
			if numSpanPool < SPANS_PER_POOL then
				heightfield.spanPool[numSpanPool+1] = curSpan
			end
			if prevSpan then
				prevSpan.next = nextSpan
			else
				heightfield.spans[index] = nextSpan
			end
			curSpan = nextSpan
		end
	end

	local newSpan: Navcast.Span
	if #heightfield.spanPool > 0 then
		newSpan = table.remove(heightfield.spanPool) :: Navcast.Span
		newSpan.min = min
		newSpan.max = max
		newSpan.area = highestAreaId
	else
		newSpan = {
			min = min,
			max = max,
			area = highestAreaId
		} :: Navcast.Span
	end
	
	if prevSpan ~= nil then
		newSpan.next = prevSpan.next
		prevSpan.next = newSpan
	else
		newSpan.next = heightfield.spans[index]
		heightfield.spans[index] = newSpan
	end
end

return table.freeze(SpanHelpers)