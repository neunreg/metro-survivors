--!strict

-- Fast 2D (x, z) spatial hash grid with pooled cell buckets for zero-GC per-frame rebuilds.
-- Designed for 250-500+ data-only enemies, projectile segment checks, and neighbor separation.

local CELL_KEY_OFFSET = 32768
local CELL_KEY_STRIDE = 65536

type Bucket<T> = {
	items: { T },
	xs: { number },
	zs: { number },
	count: number,
}

export type SpatialGrid<T> = {
	cellSize: number,
	invCellSize: number,
	_cells: { [number]: Bucket<T> },
	_activeKeys: { number },
	_bucketPool: { Bucket<T> },

	clear: (self: SpatialGrid<T>) -> (),
	insert: (self: SpatialGrid<T>, item: T, x: number, z: number) -> (),
	remove: (self: SpatialGrid<T>, item: T, x: number, z: number) -> boolean,
	queryRadius: (self: SpatialGrid<T>, x: number, z: number, radius: number, out: { T }?) -> { T },
	forEachInRadius: (self: SpatialGrid<T>, x: number, z: number, radius: number, callback: (item: T, distSq: number) -> ()) -> (),
	querySegment: (
		self: SpatialGrid<T>,
		x1: number,
		z1: number,
		x2: number,
		z2: number,
		hitRadius: number,
		out: { T }?
	) -> { T },
	findNearest: (
		self: SpatialGrid<T>,
		x: number,
		z: number,
		maxRadius: number,
		predicate: ((item: T) -> boolean)?
	) -> (T?, number),
}

local SpatialGrid = {}
SpatialGrid.__index = SpatialGrid

local function hashCell(cx: number, cz: number): number
	return (cx + CELL_KEY_OFFSET) * CELL_KEY_STRIDE + (cz + CELL_KEY_OFFSET)
end

local function pointToSegmentDistSq(
	px: number,
	pz: number,
	x1: number,
	z1: number,
	x2: number,
	z2: number
): number
	local dx = x2 - x1
	local dz = z2 - z1
	local lenSq = dx * dx + dz * dz
	if lenSq <= 1e-8 then
		local ex = px - x1
		local ez = pz - z1
		return ex * ex + ez * ez
	end

	local t = ((px - x1) * dx + (pz - z1) * dz) / lenSq
	if t < 0 then
		t = 0
	elseif t > 1 then
		t = 1
	end

	local projX = x1 + t * dx
	local projZ = z1 + t * dz
	local ex = px - projX
	local ez = pz - projZ
	return ex * ex + ez * ez
end

function SpatialGrid.new<T>(cellSize: number?): SpatialGrid<T>
	local resolvedSize = if cellSize and cellSize > 0 then cellSize else 14
	local self = setmetatable({
		cellSize = resolvedSize,
		invCellSize = 1 / resolvedSize,
		_cells = {} :: { [number]: Bucket<T> },
		_activeKeys = {} :: { number },
		_bucketPool = {} :: { Bucket<T> },
	}, SpatialGrid)

	return (self :: any) :: SpatialGrid<T>
end

function SpatialGrid.clear<T>(self: SpatialGrid<T>)
	local cells = self._cells
	local activeKeys = self._activeKeys
	local pool = self._bucketPool
	local poolLen = #pool

	for i = 1, #activeKeys do
		local key = activeKeys[i]
		local bucket = cells[key]
		if bucket then
			table.clear(bucket.items)
			table.clear(bucket.xs)
			table.clear(bucket.zs)
			bucket.count = 0
			poolLen += 1
			pool[poolLen] = bucket
			cells[key] = nil
		end
	end

	table.clear(activeKeys)
end

function SpatialGrid.insert<T>(self: SpatialGrid<T>, item: T, x: number, z: number)
	local inv = self.invCellSize
	local cx = math.floor(x * inv)
	local cz = math.floor(z * inv)
	local key = hashCell(cx, cz)

	local cells = self._cells
	local bucket = cells[key]
	if not bucket then
		local pool = self._bucketPool
		local poolLen = #pool
		if poolLen > 0 then
			bucket = pool[poolLen]
			pool[poolLen] = nil
		else
			bucket = {
				items = {},
				xs = {},
				zs = {},
				count = 0,
			}
		end
		cells[key] = bucket
		table.insert(self._activeKeys, key)
	end

	local nextIndex = bucket.count + 1
	bucket.count = nextIndex
	bucket.items[nextIndex] = item
	bucket.xs[nextIndex] = x
	bucket.zs[nextIndex] = z
end

function SpatialGrid.remove<T>(self: SpatialGrid<T>, item: T, x: number, z: number): boolean
	local inv = self.invCellSize
	local cx = math.floor(x * inv)
	local cz = math.floor(z * inv)
	local key = hashCell(cx, cz)

	local bucket = self._cells[key]
	if not bucket then
		return false
	end

	local count = bucket.count
	local items = bucket.items
	for i = 1, count do
		if items[i] == item then
			if i ~= count then
				items[i] = items[count]
				bucket.xs[i] = bucket.xs[count]
				bucket.zs[i] = bucket.zs[count]
			end
			items[count] = nil :: any
			bucket.xs[count] = nil :: any
			bucket.zs[count] = nil :: any
			bucket.count = count - 1
			return true
		end
	end

	return false
end

function SpatialGrid.queryRadius<T>(self: SpatialGrid<T>, x: number, z: number, radius: number, out: { T }?): { T }
	local results: { T } = if out then out else {}
	if out then
		table.clear(results)
	end

	local inv = self.invCellSize
	local minCx = math.floor((x - radius) * inv)
	local maxCx = math.floor((x + radius) * inv)
	local minCz = math.floor((z - radius) * inv)
	local maxCz = math.floor((z + radius) * inv)
	local radiusSq = radius * radius

	local cells = self._cells
	local outCount = 0

	for cx = minCx, maxCx do
		local rowBase = (cx + CELL_KEY_OFFSET) * CELL_KEY_STRIDE
		for cz = minCz, maxCz do
			local bucket = cells[rowBase + (cz + CELL_KEY_OFFSET)]
			if bucket then
				local items = bucket.items
				local xs = bucket.xs
				local zs = bucket.zs
				for i = 1, bucket.count do
					local dx = xs[i] - x
					local dz = zs[i] - z
					if dx * dx + dz * dz <= radiusSq then
						outCount += 1
						results[outCount] = items[i]
					end
				end
			end
		end
	end

	return results
end

function SpatialGrid.forEachInRadius<T>(
	self: SpatialGrid<T>,
	x: number,
	z: number,
	radius: number,
	callback: (item: T, distSq: number) -> ()
)
	local inv = self.invCellSize
	local minCx = math.floor((x - radius) * inv)
	local maxCx = math.floor((x + radius) * inv)
	local minCz = math.floor((z - radius) * inv)
	local maxCz = math.floor((z + radius) * inv)
	local radiusSq = radius * radius

	local cells = self._cells

	for cx = minCx, maxCx do
		local rowBase = (cx + CELL_KEY_OFFSET) * CELL_KEY_STRIDE
		for cz = minCz, maxCz do
			local bucket = cells[rowBase + (cz + CELL_KEY_OFFSET)]
			if bucket then
				local items = bucket.items
				local xs = bucket.xs
				local zs = bucket.zs
				for i = 1, bucket.count do
					local dx = xs[i] - x
					local dz = zs[i] - z
					local distSq = dx * dx + dz * dz
					if distSq <= radiusSq then
						callback(items[i], distSq)
					end
				end
			end
		end
	end
end

function SpatialGrid.querySegment<T>(
	self: SpatialGrid<T>,
	x1: number,
	z1: number,
	x2: number,
	z2: number,
	hitRadius: number,
	out: { T }?
): { T }
	local results: { T } = if out then out else {}
	if out then
		table.clear(results)
	end

	local inv = self.invCellSize
	local minX = math.min(x1, x2) - hitRadius
	local maxX = math.max(x1, x2) + hitRadius
	local minZ = math.min(z1, z2) - hitRadius
	local maxZ = math.max(z1, z2) + hitRadius

	local minCx = math.floor(minX * inv)
	local maxCx = math.floor(maxX * inv)
	local minCz = math.floor(minZ * inv)
	local maxCz = math.floor(maxZ * inv)
	local hitRadiusSq = hitRadius * hitRadius

	local cells = self._cells
	local outCount = 0

	for cx = minCx, maxCx do
		local rowBase = (cx + CELL_KEY_OFFSET) * CELL_KEY_STRIDE
		for cz = minCz, maxCz do
			local bucket = cells[rowBase + (cz + CELL_KEY_OFFSET)]
			if bucket then
				local items = bucket.items
				local xs = bucket.xs
				local zs = bucket.zs
				for i = 1, bucket.count do
					if pointToSegmentDistSq(xs[i], zs[i], x1, z1, x2, z2) <= hitRadiusSq then
						outCount += 1
						results[outCount] = items[i]
					end
				end
			end
		end
	end

	return results
end

function SpatialGrid.findNearest<T>(
	self: SpatialGrid<T>,
	x: number,
	z: number,
	maxRadius: number,
	predicate: ((item: T) -> boolean)?
): (T?, number)
	local inv = self.invCellSize
	local minCx = math.floor((x - maxRadius) * inv)
	local maxCx = math.floor((x + maxRadius) * inv)
	local minCz = math.floor((z - maxRadius) * inv)
	local maxCz = math.floor((z + maxRadius) * inv)

	local bestItem: T? = nil
	local bestDistSq = maxRadius * maxRadius
	local cells = self._cells

	for cx = minCx, maxCx do
		local rowBase = (cx + CELL_KEY_OFFSET) * CELL_KEY_STRIDE
		for cz = minCz, maxCz do
			local bucket = cells[rowBase + (cz + CELL_KEY_OFFSET)]
			if bucket then
				local items = bucket.items
				local xs = bucket.xs
				local zs = bucket.zs
				for i = 1, bucket.count do
					local dx = xs[i] - x
					local dz = zs[i] - z
					local distSq = dx * dx + dz * dz
					if distSq <= bestDistSq then
						local candidate = items[i]
						if not predicate or predicate(candidate) then
							bestDistSq = distSq
							bestItem = candidate
						end
					end
				end
			end
		end
	end

	return bestItem, bestDistSq
end

return SpatialGrid
