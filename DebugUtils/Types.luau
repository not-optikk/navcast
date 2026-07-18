type u32 = number

export type Color = u32

export type Triangles = {
	type: 'triangles',
	positions: {vector},
	colors: {u32},
}

export type Quads = {
	type: 'quads',
	positions: {vector},
	colors: {u32}
}

export type Lines = {
	type: 'lines',
	positions: {vector},
	colors: {u32},
	thickness: number
}

export type Points = {
	type: 'points',
	positions: {vector},
	colors: {u32},
	size: number
}

export type Boxes = {
	type: 'boxes',
	positions: {vector},
	sizes: {vector},
	colors: {u32}
}

export type Labels = {
	type: 'labels',
	positions: {vector},
	text: {string},
	colors: {u32}
}

export type DrawCommand = Triangles | Quads | Points | Lines | Boxes | Labels

return nil