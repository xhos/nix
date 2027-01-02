local RANGE = { bank = 350, sheet = 700 } -- metres around the camera
local CLOSE = 170 -- metres with the detailed sheet
local THICK = 0.035 -- metres of snow on the road
local BUDGET = 0.0015 -- seconds of work per frame
local ROWS = 4 -- rows of points per 4 m sample
local LANE = 1.3 -- metres from a lane's centre that stay clear
local BRIGHTNESS = 0.35
local HEIGHT, WIDTH = 1, 2 -- metres, the biggest a bank gets
local BELOW = 0.65 -- how far up a wall the snow goes
local SHEET = {
  -- up to 1 is where the traffic drives, 1 to 2 is the rest of the way to the edge
  close = { rows = 4, across = { -2, -1.67, -1.33, -1, -0.85, -0.7, -0.58, -0.44, -0.3, -0.17, 0, 0.17, 0.3, 0.44, 0.58, 0.7, 0.85, 1, 1.33, 1.67, 2 }, lift = 0, hidden = 0.08 },
  -- the depth buffer is coarse far away, so keep well clear of the road
  far = { rows = 1, across = { -2, -1.5, -1, 0, 1, 1.5, 2 }, lift = 0.1, hidden = 0.6 },
}
-- a tyre track: across, height over the snow, which way it faces
local TRACK = { { -0.62, -0.015, -0.6 }, { -0.5, 0.005, 0 }, { -0.34, 0, 0.5 }, { 0.34, 0, -0.5 }, { 0.5, 0.005, 0 }, { 0.62, -0.015, 0.6 } }
local INSIDE = 0.03 -- how far an edge has to be inside another track to vanish
local FADE = 10 -- metres a track takes to thin out where its lane ends
local OLD = 3 -- cars that went down each lane before you
local TRAIL = 48 -- points in one piece of fresh track
local TRAILS = 160 -- pieces of fresh track kept
local KERB = 0.3 -- metres of snow where there is no wall
local DOWN, UP = vec3(0, -1, 0), vec3(0, 1, 0)

-- across a bank, from the road to the wall: how far along, how high
local PROFILE = { { 0, -0.04 }, { 0.12, 0.16 }, { 0.35, 0.55 }, { 0.62, 0.9 }, { 0.85, 1 }, { 1.06, 0.96 } }
-- along a kerb there is no wall to lean on, so it comes down again
local RIDGE = { { 0, -0.04 }, { 0.15, 0.3 }, { 0.38, 0.85 }, { 0.6, 1 }, { 0.84, 0.55 }, { 1, -0.04 } }
local COLS = #PROFILE

local sim = ac.getSim()
local track = ac.findNodes('trackRoot:yes')
local files = string.format('http://%s:%d/static/FastTravelPlugin/', ac.getServerIP(), ac.getServerPortHTTP())
local address = string.format('http://%s:%d/snow', ac.getServerIP(), ac.getServerPortHTTP())
local enabled = ac.storage('snowRoads', true)
local folder -- textures
local depth = 0 -- snow on the ground, 0 to 1
local version = 0 -- of the depth the snow was shaped for
local root = ac.findNodes('staticRoot:yes'):createNode('SNOW_BANKS', false)

local pieces = {}
local failed

local function load(archive, file, kind)
  for line in io.loadFromZip(archive, file):gmatch('[^\n]+') do
    local x, z = line:match('^%d+ %d+ (%-?%d+) %-?%d+ (%-?%d+)')
    pieces[#pieces + 1] = { kind = kind, line = line, x = x / 100, z = z / 100 }
  end
end
local function hash(x, z)
  local n = math.sin(x * 127.1 + z * 311.7) * 43758.5453
  return n - math.floor(n)
end

-- smooth 0..1 lumps, the same for every piece that meets at a point
local function noise(x, z)
  local ix, iz = math.floor(x), math.floor(z)
  local fx, fz = x - ix, z - iz
  fx, fz = fx * fx * (3 - 2 * fx), fz * fz * (3 - 2 * fz)
  local a = hash(ix, iz) + (hash(ix + 1, iz) - hash(ix, iz)) * fx
  local b = hash(ix, iz + 1) + (hash(ix + 1, iz + 1) - hash(ix, iz + 1)) * fx
  return a + (b - a) * fz
end

local function ground(x, y, z)
  local d = physics.raycastTrack(vec3(x, y, z), DOWN, 3)
  return d >= 0 and y - d or nil
end

local function sees(x, y, z, dir, length)
  local d = track:raycast(render.createRay(vec3(x, y, z), dir, length), nil, nil, nil, nil, -1)
  return d >= 0 and d <= length and d or nil
end

local function openSky(x, y, z)
  if physics.raycastTrack(vec3(x, y + 1, z), UP, 40) >= 0 then return false end
  return not sees(x, y + 1, z, UP, 40)
end

-- the lanes float up to half a metre over the road
local function land(s)
  local y = ground(s.x, s.y + 0.7, s.z)
  if not y or math.abs(y - s.y) > 1 then return end
  s.y = y
  return true
end

-- how tall the wall looks, up to 1.75 m. The one cars hit is often taller, or invisible
local function wallHeight(s, d, y)
  local out = vec3(s.nx, 0, s.nz)
  local from = d - 0.5
  local low, high = 0, 8
  while high - low > 1 do
    local middle = (low + high) / 2
    if sees(s.x + s.nx * from, y + middle * 0.25 - 0.1, s.z + s.nz * from, out, 1.3) then low = middle else high = middle end
  end
  return low * 0.25
end

local EYES = { 0.7, 0.4, 1 }

-- a wall cars can hit, else one that is only there to look at
local function findWall(s)
  local out = vec3(s.nx, 0, s.nz)
  for _, up in ipairs(EYES) do
    local d = physics.raycastTrack(vec3(s.x, s.y + up, s.z), out, s.limit)
    if d >= 0 then return d, 'wall' end
  end
  for _, up in ipairs(EYES) do
    local d = sees(s.x, s.y + up, s.z, out, s.limit)
    if d then return d, 'seen' end
  end
end

-- the first step up or down beside the road
local function findKerb(s)
  local before, slope = nil, 0
  for d = LANE, s.limit, 0.3 do
    local y = ground(s.x + s.nx * d, s.y + 0.7, s.z + s.nz * d)
    if not y then return end
    if before then
      local step = y - before
      if math.abs(step - slope) > 0.07 then return d + 0.3 end
      slope = step
    end
    before = y
  end
end

-- how far the road goes on without a step, a drop or a hole
local function findEdge(s)
  local before, slope = nil, 0
  for d = 1, s.limit, 0.4 do
    local y = ground(s.x + s.nx * d, s.y + 0.7, s.z + s.nz * d)
    if not y or math.abs(y - s.y) > 0.45 then return d - 0.4 end
    if before then
      if math.abs(y - before - slope) > 0.07 then return d - 0.4 end
      slope = y - before
    end
    before = y
  end
  return s.limit
end

-- where the snow leans and the road is, beside one point of a lane
local function measure(s)
  if not land(s) then
    return
  end
  local eye = s.y + 0.7
  local d, kind = findWall(s)
  if not d then
    d, kind = findKerb(s), 'kerb'
  end
  if not d then
    return
  end
  if d < LANE + 0.25 then
    return
  end
  s.ridge = kind == 'kerb'
  local atWall = ground(s.x + s.nx * (d - 0.06), eye, s.z + s.nz * (d - 0.06))
  -- more room, more snow
  local inner = math.max(LANE, d - WIDTH * (1 + math.saturateN((d - 3) / 4) * 0.8))
  local atRoad = ground(s.x + s.nx * inner, eye, s.z + s.nz * inner)
  if not atWall or not atRoad or math.abs(atWall - s.y) > 0.9 or math.abs(atRoad - s.y) > 0.6 then
    return
  end
  if not openSky(s.x + s.nx * inner, atRoad, s.z + s.nz * inner) then
    return
  end
  s.wall, s.inner, s.atWall, s.atRoad = d, inner, atWall, atRoad
  local tall = s.ridge and 0 or wallHeight(s, d, atWall)
  if tall == 0 then s.ridge = true end
  s.top = s.ridge and KERB or tall * BELOW
  return true
end

local function parse(piece)
  local n = {}
  for number in piece.line:gmatch('%-?%d+') do n[#n + 1] = tonumber(number) end
  local samples = {}
  local sheet = piece.kind == 'sheet'
  for i = 3, #n, sheet and 7 or 6 do
    local s = { x = n[i] / 100, y = n[i + 1] / 100, z = n[i + 2] / 100, nx = n[i + 3] / 1000, nz = n[i + 4] / 1000 }
    if sheet then
      s.left, s.right = n[i + 5] / 100, n[i + 6] / 100
    else
      s.limit = n[i + 5] / 100
    end
    samples[#samples + 1] = s
  end
  local middle = samples[math.ceil(#samples / 2)]
  piece.x, piece.z = middle.x, middle.z
  return samples, n[1], n[2]
end

-- splits a piece where the wall stops, jumps or goes under a roof
local function spans(samples, joinsBefore, joinsAfter)
  local found, span = {}, {}
  local function close(joined)
    if #span > 1 then
      span.to = joined
      -- the snow is already low where a wall gets lower
      for i, s in ipairs(span) do s.low = math.min(s.top, (span[i - 1] or s).top, (span[i + 1] or s).top) end
      for i, s in ipairs(span) do s.cap = (s.low * 2 + (span[i - 1] or s).low + (span[i + 1] or s).low) / 4 end
      found[#found + 1] = span
    end
    span = {}
  end
  for i, s in ipairs(samples) do
    local last = span[#span]
    if not s.wall then
      close(false)
    else
      if last and (last.ridge ~= s.ridge or math.abs(last.wall - s.wall) > 0.8 or math.abs(last.atWall - s.atWall) > 0.6) then close(false) end
      if #span == 0 then span.from = i == 1 and joinsBefore end
      span[#span + 1] = s
    end
  end
  close(joinsAfter)
  return found
end

local function lerp(a, b, t) return a + (b - a) * t end

local deadline = 0
-- only the worker may pause
local function breathe() if coroutine.running() and os.preciseClock() > deadline then coroutine.yield() end end

local function smooth(raw, rows, cols)
  for row = 0, rows - 1 do
    breathe()
    for col = 0, cols - 1 do
      local back, front = raw[math.max(row - 1, 0) * cols + col].pos, raw[math.min(row + 1, rows - 1) * cols + col].pos
      local near, far = raw[row * cols + math.max(col - 1, 0)].pos, raw[row * cols + math.min(col + 1, cols - 1)].pos
      local ax, ay, az = front.x - back.x, front.y - back.y, front.z - back.z
      local bx, by, bz = far.x - near.x, far.y - near.y, far.z - near.z
      local cx, cy, cz = ay * bz - az * by, az * bx - ax * bz, ax * by - ay * bx
      local length = math.sqrt(cx * cx + cy * cy + cz * cz) * (cy < 0 and -1 or 1)
      if length == 0 then cx, cy, cz, length = 0, 1, 0, 1 end
      raw[row * cols + col].normal:set(cx / length, cy / length, cz / length)
    end
  end
end

-- fills the points of a span for the current depth of snow
local function shapeBank(span, vertices)
  local rows = (#span - 1) * ROWS + 1
  local raw = vertices.raw
  local profile = span[1].ridge and RIDGE or PROFILE
  for row = 0, rows - 1 do
    breathe()
    local i = math.min(math.floor(row / ROWS) + 1, #span - 1)
    local t = row / ROWS - (i - 1)
    local a, b = span[i], span[i + 1]
    local x, z = lerp(a.x, b.x, t), lerp(a.z, b.z, t)
    local nx, nz = lerp(a.nx, b.nx, t), lerp(a.nz, b.nz, t)
    local wall, inner = lerp(a.wall, b.wall, t), lerp(a.inner, b.inner, t)
    local wx, wz = x + nx * wall, z + nz * wall
    local ending = 1
    if not span.from then ending = math.min(ending, row / (ROWS * 2)) end
    if not span.to then ending = math.min(ending, (rows - 1 - row) / (ROWS * 2)) end
    ending = ending * (2 - ending)
    local lumps = 0.45 + 0.4 * noise(wx / 7, wz / 7) + 0.25 * noise(wx / 1.7 + 50, wz / 1.7)
    local size = math.min(1, lerp(a.cap, b.cap, t) / HEIGHT)
    local high = HEIGHT * size * lumps * depth * ending
    local spread = (0.55 + 0.45 * noise(wx / 5 + 90, wz / 5)) * math.sqrt(depth) * (0.4 + 0.6 * ending) * (0.3 + 0.7 * size)
    local width = (wall - inner) * spread
    for col = 1, COLS do
      local across, up = profile[col][1], profile[col][2]
      local out = wall - width * (1 - across)
      local floor = lerp(a.atRoad, b.atRoad, t)
      floor = lerp(floor, lerp(a.atWall, b.atWall, t), math.saturateN((out - inner) / math.max(0.1, wall - inner)))
      local px, pz = x + nx * out, z + nz * out
      local bump = up > 0.3 and (noise(px * 2.3, pz * 2.3) - 0.5) * 0.16 * high or 0
      local v = raw[row * COLS + col - 1]
      v.pos:set(px, floor + (up > 0 and up * high + bump or up) - (1 - math.min(1, depth * ending * 8)) * 0.1, pz)
      v.uv:set((wx * -nz + wz * nx) / 2.5, across * (wall - inner) / 2.5)
    end
  end
  smooth(raw, rows, COLS)
end

-- the road under one point of a lane, from its left edge to its right
local function measureLane(s)
  if not land(s) then
    return
  end
  local middle, eye = s.y, s.y + 0.7
  for _, side in ipairs({ 'left', 'right' }) do
    if s[side] < 0 then
      local limit = -s[side]
      local way = side == 'left' and -1 or 1
      local edge = { x = s.x, y = s.y, z = s.z, nx = s.nx * way, nz = s.nz * way, limit = limit }
      local out = vec3(edge.nx, 0, edge.nz)
      local d = physics.raycastTrack(vec3(s.x, eye, s.z), out, limit)
      if d < 0 then d = physics.raycastTrack(vec3(s.x, s.y + 0.4, s.z), out, limit) end
      if d < 0 or d > 4 then
        edge.limit = d < 0 and limit or d
        d = findEdge(edge)
      end
      s[side] = math.max(0.5, d)
    end
  end
  -- the road you see isn't quite the one you drive on
  local seen = sees(s.x, middle + 0.5, s.z, DOWN, 1)
  local offset = seen and math.abs(0.5 - seen) < 0.12 and 0.5 - seen or 0
  s.ground = {}
  for i = 1, 9 do
    local across = (i - 5) / 4
    local out = across * (across < 0 and s.left or s.right) * 0.98
    local y = across == 0 and middle or ground(s.x + s.nx * out, eye, s.z + s.nz * out)
    s.ground[i] = (y and math.abs(y - middle) < 0.5 and y or middle) + offset
  end
  s.open = openSky(s.x, middle, s.z) and 1 or 0
  return true
end

local function laneSpans(samples, before, after)
  local found, span = {}, {}
  for i, s in ipairs(samples) do
    -- snow blows a little way in under a roof
    local sum, weight = 0, 0
    for j = math.max(1, i - 3), math.min(#samples, i + 3) do
      if samples[j].ground then sum, weight = sum + samples[j].open, weight + 1 end
    end
    s.cover = weight > 0 and sum / weight or 0
  end
  local function close()
    local snowy = false
    for _, s in ipairs(span) do snowy = snowy or s.cover > 0 end
    if #span > 1 and snowy then found[#found + 1] = span end
    span = {}
  end
  for i = before + 1, #samples - after do
    if samples[i].ground then
      if #span == 0 then span.from = i == before + 1 and before > 0 end
      span[#span + 1] = samples[i]
    else
      close()
    end
  end
  span.to = after > 0
  close()
  return found
end

-- from a sheet's column to metres from the middle of the lane, and back
local function driven(side) return math.min(side * 0.8, 1.9) end
local function toMetres(column, side)
  local inner, a = driven(side), math.abs(column)
  local out = a <= 1 and a * inner or inner + (a - 1) * (side - inner)
  return column < 0 and -out or out
end
local function toColumn(out, side)
  local inner, a = driven(side), math.abs(out)
  local column = a <= inner and a / inner or math.min(2, 1 + (a - inner) / (side - inner))
  return out < 0 and -column or column
end

local function shapeSheet(span, vertices, detail, lifts)
  local cols = #detail.across
  local rows = (#span - 1) * detail.rows + 1
  local raw = vertices.raw
  local ox, oz = math.floor(span[1].x / 2.5), math.floor(span[1].z / 2.5)
  for row = 0, rows - 1 do
    breathe()
    local i = math.min(math.floor(row / detail.rows) + 1, #span - 1)
    local t = row / detail.rows - (i - 1)
    local a, b = span[i], span[i + 1]
    local x, z = lerp(a.x, b.x, t), lerp(a.z, b.z, t)
    local nx, nz = lerp(a.nx, b.nx, t), lerp(a.nz, b.nz, t)
    local left, right = lerp(a.left, b.left, t), lerp(a.right, b.right, t)
    local cover = lerp(a.cover, b.cover, t) * depth
    for col = 1, cols do
      local across = detail.across[col]
      -- neighbours overlap a little, so no cracks show
      local side = (across < 0 and left or right) + 0.06
      local out = toMetres(across, side)
      local g = (out / side + 1) * 4
      local g1 = math.clampN(math.floor(g), 0, 7)
      local floor = lerp(lerp(a.ground[g1 + 1], b.ground[g1 + 1], t), lerp(a.ground[g1 + 2], b.ground[g1 + 2], t), g - g1)
      local px, pz = x + nx * out, z + nz * out
      -- traffic wears two tracks into every lane
      local worn = detail.rows == 1 and 0.3 or math.saturateN(1.3 - math.abs(math.abs(out) - 0.78) / 0.35)
      local level = cover * 1.5 - 0.05 - 0.6 * noise(px / 3.1, pz / 3.1) - 0.3 * noise(px / 0.9 + 40, pz / 0.9) - worn * 0.5
      if cover == 0 then level = -1 end
      local y = level > 0 and detail.lift + math.min(1.2, level) * THICK or math.max(-1, level * 3) * detail.hidden
      local v = raw[row * cols + col - 1]
      lifts[row * cols + col] = y
      v.pos:set(px, floor + y, pz)
      v.uv:set(px / 2.5 - ox, pz / 2.5 - oz)
    end
  end
  smooth(raw, rows, cols)
end

-- group: columns that belong together, when one mesh holds several ribbons
local function makeMesh(name, rows, cols, vertices, flip, group, texture, brightness)
  local indices = ac.IndicesBuffer((rows - 1) * cols / group * (group - 1) * 6)
  local i = 0
  for row = 0, rows - 2 do
    breathe()
    for col = 0, cols - 2 do
      if (col + 1) % group ~= 0 then
        local p = row * cols + col
        local along, across = p + cols, p + 1
        if flip then along, across = across, along end
        for _, index in ipairs({ p, along, across, across, along, p + cols + 1 }) do
          i, indices.raw[i] = i + 1, index
        end
      end
    end
  end
  local mesh = root:createMesh(name, 'SNOW_BANK', vertices, indices, false, false)
  mesh:ensureUniqueMaterials()
  mesh:applyShaderReplacements([[
    SHADER = ksPerPixel
    CAST_SHADOWS = 0
    PROP_0 = ksSpecular, 0
    PROP_1 = ksSpecularEXP, 1
    PROP_2 = ksEmissive, 0, 0, 0
  ]])
  mesh:setMaterialTexture('txDiffuse', folder .. texture)
  mesh:setMaterialProperty('ksAmbient', brightness)
  mesh:setMaterialProperty('ksDiffuse', brightness)
  return mesh
end

-- height of the sheet, and how much of that is snow
local function heightAt(part, row, across)
  local columns = part.detail.across
  local cols = #columns
  local col = 1
  while col < cols - 1 and columns[col + 1] < across do col = col + 1 end
  local c = math.saturateN((across - columns[col]) / (columns[col + 1] - columns[col]))
  local r1 = math.min(math.floor(row), part.rows - 1)
  local r2 = math.min(r1 + 1, part.rows - 1)
  local r = row - r1
  local raw, lifts = part.vertices.raw, part.lifts
  local a, b = r1 * cols + col, r2 * cols + col
  return lerp(lerp(raw[a - 1].pos.y, raw[a].pos.y, c), lerp(raw[b - 1].pos.y, raw[b].pos.y, c), r),
    lerp(lerp(lifts[a], lifts[a + 1], c), lerp(lifts[b], lifts[b + 1], c), r)
end

-- y is the snow's height at the middle, yl and yr at the track's edges
-- openLeft, openRight: another track runs along that edge, so there's nothing left standing between them
local function setTrackRow(raw, first, x, y, z, rx, rz, width, along, yl, yr, openLeft, openRight)
  for k = 1, #TRACK do
    local across, up, tilt = TRACK[k][1], TRACK[k][2], TRACK[k][3]
    local v = raw[first + k - 1]
    local u = across
    if across < 0 and openLeft or across > 0 and openRight then
      up, tilt, u = 0, 0, math.clampN(across, -0.38, 0.38)
    end
    local length = math.sqrt(1 + tilt * tilt)
    local snow = lerp(y, across < 0 and yl or yr, math.abs(across) / 0.62)
    v.pos:set(x + rx * across * width, snow + up, z + rz * across * width)
    v.normal:set(rx * tilt / length, 1 / length, rz * tilt / length)
    v.uv:set(u / 1.24 + 0.5, along)
  end
end

-- tracks from traffic that came through earlier
local function shapeOld(part)
  local span, raw = part.span, part.old.vertices.raw
  local group, cols = #TRACK, #TRACK * OLD * 2
  for row = 0, part.rows - 1 do
    breathe()
    local i = math.min(math.floor(row / part.detail.rows) + 1, #span - 1)
    local t = row / part.detail.rows - (i - 1)
    local a, b = span[i], span[i + 1]
    local x, z = lerp(a.x, b.x, t), lerp(a.z, b.z, t)
    local nx, nz = lerp(a.nx, b.nx, t), lerp(a.nz, b.nz, t)
    local left, right = lerp(a.left, b.left, t) + 0.06, lerp(a.right, b.right, t) + 0.06
    local ending = 1
    if not span.from then ending = math.min(ending, row / FADE) end
    if not span.to then ending = math.min(ending, (part.rows - 1 - row) / FADE) end
    local outs = {}
    for pass = 1, OLD do
      local seed = pass * 37
      local drift = (noise(x / 21 + seed, z / 21) - 0.5) * 1.1 + (pass - 2) * 0.12
      for side = 0, 1 do
        local out = drift + (side == 0 and -0.78 or 0.78)
        local room = math.min(out + left, right - out) - 0.15
        local size = ending * math.saturateN(room / 0.4) * math.saturateN((noise(x / 45 + seed, z / 45 + 9) - 0.3) / 0.12)
        outs[#outs + 1] = { out = out, size = size, width = 0.25 * size }
      end
    end
    part.old.outs[row + 1] = outs
    local function taken(edge, own)
      for n, other in ipairs(outs) do
        if n ~= own and math.abs(other.out - edge) < other.width / 2 - INSIDE then return true end
      end
    end
    for n, track in ipairs(outs) do
      local out = track.out
      local function at(d) return heightAt(part, row, toColumn(d, d < 0 and left or right)) end
      local y, lift = at(out)
      local yl, yr = at(out - track.width * 0.62), at(out + track.width * 0.62)
      local up = 0.002 + n * 0.0006
      if track.size == 0 or lift < -0.004 then up = -0.1 end
      setTrackRow(raw, row * cols + (n - 1) * group, x + nx * out, y + up, z + nz * out, nx, nz, track.width, row * 2, yl + up, yr + up,
        taken(out - track.width / 2, n), taken(out + track.width / 2, n))
    end
  end
end

local grid = {} -- where the detailed sheets are, for finding the snow under a wheel
local function cell(x, z) return math.floor(x / 8) * 65536 + math.floor(z / 8) end

local function build(piece, span, name)
  local detail = piece.kind == 'sheet' and SHEET[piece.detail]
  local cols = detail and #detail.across or COLS
  local rows = (#span - 1) * (detail and detail.rows or ROWS) + 1
  local vertices = ac.VertexBuffer(0)
  vertices:resize(rows * cols)
  local part = { span = span, detail = detail, rows = rows, lifts = {} }
  if detail then shapeSheet(span, vertices, detail, part.lifts) else shapeBank(span, vertices) end
  local a, b = span[1], span[2]
  local flip = (b.z - a.z) * a.nx - (b.x - a.x) * a.nz < 0
  part.mesh = makeMesh(name, rows, cols, vertices, flip, cols, '/snow.dds', BRIGHTNESS)
  part.vertices = part.mesh:getVertices()
  if piece.detail == 'close' then
    local columns = #TRACK * OLD * 2
    part.old = { vertices = ac.VertexBuffer(0), outs = {} }
    part.old.vertices:resize(rows * columns)
    shapeOld(part)
    part.old.mesh = makeMesh(name .. '_OLD', rows, columns, part.old.vertices, flip, #TRACK, '/track.dds', BRIGHTNESS)
    part.old.vertices = part.old.mesh:getVertices()
    for i, s in ipairs(span) do
      local key = cell(s.x, s.z)
      grid[key] = grid[key] or {}
      table.insert(grid[key], { part = part, i = i, s = s })
    end
  end
  return part
end

local function reshapePart(part)
  if not part.detail then
    shapeBank(part.span, part.vertices)
  else
    shapeSheet(part.span, part.vertices, part.detail, part.lifts)
  end
  part.mesh:alterVertices(part.vertices)
  if part.old then
    shapeOld(part)
    part.old.mesh:alterVertices(part.old.vertices)
  end
end

local function forget(piece)
  for _, part in ipairs(piece.parts or {}) do
    part.mesh:dispose()
    if part.old then part.old.mesh:dispose() end
    part.gone = true
  end
  piece.parts = nil
end

local function snowUnder(x, y, z)
  for cx = -1, 1 do
    for cz = -1, 1 do
      local entries = grid[cell(x + cx * 8, z + cz * 8)]
      for n = entries and #entries or 0, 1, -1 do
        local e = entries[n]
        local s, next = e.s, e.part.span[e.i + 1]
        if e.part.gone then
          table.remove(entries, n)
        elseif next and math.abs(s.y - y) < 1.5 then
          local dx, dz = next.x - s.x, next.z - s.z
          local t = ((x - s.x) * dx + (z - s.z) * dz) / (dx * dx + dz * dz)
          if t >= 0 and t <= 1 then
            local out = (x - lerp(s.x, next.x, t)) * lerp(s.nx, next.nx, t) + (z - lerp(s.z, next.z, t)) * lerp(s.nz, next.nz, t)
            local side = (out < 0 and lerp(s.left, next.left, t) or lerp(s.right, next.right, t)) + 0.06
            if math.abs(out) <= side then
              local height, lift = heightAt(e.part, (e.i - 1 + t) * e.part.detail.rows, toColumn(out, side))
              if lift <= 0 then return end
              -- does an old track already run here
              local old = e.part.old and e.part.old.outs[math.floor((e.i - 1 + t) * e.part.detail.rows + 0.5) + 1]
              local pressed = false
              for _, other in ipairs(old or {}) do pressed = pressed or math.abs(other.out - out) < other.width / 2 end
              return height, pressed
            end
          end
        end
      end
    end
  end
end

local slots, nextSlot, order = {}, 1, 0
local trails = {}

local function takeSlot(trail)
  local slot = slots[nextSlot]
  if not slot then
    local vertices = ac.VertexBuffer(0)
    vertices:resize(TRAIL * #TRACK)
    -- bounds are set once, so make them cover the whole map
    for i = 0, TRAIL * #TRACK - 1 do vertices.raw[i].pos:set(i == 0 and -1e5 or 1e5, i == 0 and -1e5 or 1e5, i == 0 and -1e5 or 1e5) end
    local mesh = makeMesh('SNOW_TRAIL_' .. nextSlot, TRAIL, #TRACK, vertices, true, #TRACK, '/track.dds', BRIGHTNESS * 0.92)
    slot = { mesh = mesh, vertices = mesh:getVertices() }
    slots[nextSlot] = slot
  end
  nextSlot = nextSlot % TRAILS + 1
  slot.owner, trail.slot = trail, slot
  for _, segment in ipairs(slot.segments or {}) do segment.gone = true end
  slot.segments = {}
  order = order % 12 + 1
  trail.up = 0.01 + order * 0.0006
  return slot
end

local fresh = {} -- pieces of fresh track by place
local function spot(x, z) return math.floor(x / 2) * 65536 + math.floor(z / 2) end

local function remember(slot, row, x1, z1, x2, z2, rx, rz, half)
  local segment = { slot = slot, row = row, x = (x1 + x2) / 2, z = (z1 + z2) / 2, rx = rx, rz = rz, half = half, reach = math.sqrt((x2 - x1) ^ 2 + (z2 - z1) ^ 2) / 2 + 0.2 }
  table.insert(slot.segments, segment)
  local key = spot(segment.x, segment.z)
  fresh[key] = fresh[key] or {}
  table.insert(fresh[key], segment)
end

local function flatten(segment, side)
  if segment[side] then return end
  segment[side] = true
  for row = segment.row - 1, segment.row do
    local raw, first = segment.slot.vertices.raw, row * #TRACK
    local inner, edge, rim = raw[first + 2], raw[first + 1], raw[first]
    if side == 'right' then inner, edge, rim = raw[first + 3], raw[first + 4], raw[first + 5] end
    for _, v in ipairs({ edge, rim }) do
      v.pos.y = inner.pos.y
      v.normal:set(0, 1, 0)
      v.uv.x = side == 'right' and 0.8 or 0.2
    end
  end
  segment.slot.dirty = true
end

-- joins this spot with the fresh tracks around it: are its own edges inside one of them
local function merge(own, x, z, rx, rz, half)
  local left, right = false, false
  for cx = -1, 1 do
    for cz = -1, 1 do
      local segments = fresh[spot(x + cx * 2, z + cz * 2)]
      for n = segments and #segments or 0, 1, -1 do
        local s = segments[n]
        if s.gone then
          table.remove(segments, n)
        elseif s.slot ~= own then
          local dx, dz = x - s.x, z - s.z
          if math.abs(dx * s.rz - dz * s.rx) < s.reach then
            local out = dx * s.rx + dz * s.rz
            local same = rx * s.rx + rz * s.rz < 0 and -1 or 1
            if math.abs(out - half * same) < s.half - INSIDE then left = true end
            if math.abs(out + half * same) < s.half - INSIDE then right = true end
            if math.abs(out + s.half) < half - INSIDE then flatten(s, 'left') end
            if math.abs(out - s.half) < half - INSIDE then flatten(s, 'right') end
          end
        end
      end
    end
  end
  return left, right
end

local function clearTrails()
  fresh = {}
  for _, slot in ipairs(slots) do
    for i = 0, TRAIL * #TRACK - 1 do slot.vertices.raw[i].pos:set(0, -1000, 0) end
    slot.mesh:alterVertices(slot.vertices)
    slot.owner, slot.segments = nil, {}
  end
  trails = {}
end

-- the rest of the piece waits under the tyre
local function press(trail, row, x, y, z, rx, rz, width)
  local reach, half = width * 0.62, width * 0.5
  local yl, oldLeft = snowUnder(x - rx * reach, y, z - rz * reach)
  local yr, oldRight = snowUnder(x + rx * reach, y, z + rz * reach)
  local left, right = merge(trail.slot, x, z, rx, rz, half)
  local up = trail.up
  for r = row, TRAIL - 1 do
    setTrackRow(trail.slot.vertices.raw, r * #TRACK, x, y + up, z, rx, rz, width, trail.along, (yl or y) + up, (yr or y) + up,
      left or oldLeft, right or oldRight)
  end
  trail.slot.dirty = true
end

local function roll(key, wheel, spacing)
  local p = wheel.contactPoint
  local x, z = p.x, p.z
  local y = snowUnder(x, p.y, z)
  local trail = trails[key]
  if not y then
    trails[key] = nil
    return
  end
  if not trail then
    trails[key] = { x = x, y = y, z = z, along = 0 }
    return
  end
  local dx, dz = x - trail.x, z - trail.z
  local moved = math.sqrt(dx * dx + dz * dz)
  if moved > 6 then
    trails[key] = nil
    return
  end
  if moved < 0.08 then return end
  local rx, rz = -dz / moved, dx / moved
  local width = math.clampN(wheel.tyreWidth, 0.15, 0.4) * math.min(1, 0.1 + trail.along / 6)
  local slot = trail.slot
  if not slot or slot.owner ~= trail then
    takeSlot(trail)
    press(trail, 0, trail.x, trail.y, trail.z, trail.rx or rx, trail.rz or rz, width)
    trail.row = 1
  end
  local along = trail.along
  trail.along = along + moved * 2
  press(trail, trail.row, x, y, z, rx, rz, width)
  if moved < spacing then
    trail.along = along
    return
  end
  remember(trail.slot, trail.row, trail.x, trail.z, x, z, rx, rz, width * 0.5)
  trail.x, trail.y, trail.z, trail.rx, trail.rz = x, y, z, rx, rz
  trail.row = trail.row + 1
  if trail.row == TRAIL then trail.slot = nil end
end

local function updateTrails()
  if depth == 0 then return end
  local others = 0
  for i = 0, sim.carsCount - 1 do
    local car = ac.getCar(i)
    if car and car.isActive and car.distanceToCamera < 120 and others < 12 then
      if i == 0 then
        for w = 0, 3 do roll(w, car.wheels[w], 0.35 + car.speedKmh * 0.004) end
      else
        others = others + 1
        for w = 2, 3 do roll(i * 4 + w, car.wheels[w], 0.8 + car.speedKmh * 0.008) end
      end
    end
  end
  for _, slot in ipairs(slots) do
    if slot.dirty then
      slot.dirty = false
      slot.mesh:alterVertices(slot.vertices)
    end
  end
end

local function create(piece)
  local sheet = piece.kind == 'sheet'
  if not piece.spans then
    local samples, before, after = parse(piece)
    for _, s in ipairs(samples) do
      if sheet then measureLane(s) else measure(s) end
      breathe()
    end
    piece.spans = sheet and laneSpans(samples, before, after) or spans(samples, before == 1, after == 1)
  end
  local parts = {}
  piece.version = version
  for i, span in ipairs(piece.spans) do
    parts[i] = build(piece, span, 'SNOW_' .. piece.kind .. '_' .. i)
    breathe()
  end
  forget(piece)
  piece.parts = parts
end

local function work()
  while true do
    local camera = sim.cameraPosition
    local near = {}
    for _, piece in ipairs(pieces) do
      local dx, dz = piece.x - camera.x, piece.z - camera.z
      piece.distance = math.sqrt(dx * dx + dz * dz)
      if piece.distance < RANGE[piece.kind] then
        near[#near + 1] = piece
      elseif piece.distance > RANGE[piece.kind] + 100 and piece.spans then
        forget(piece)
        piece.spans = nil
      end
    end
    table.sort(near, function(a, b) return a.distance < b.distance end)
    local started = os.preciseClock()
    for _, piece in ipairs(near) do
      local detail = piece.detail
      if piece.kind == 'sheet' and (not detail or detail == 'far' and piece.distance < CLOSE or detail == 'close' and piece.distance > CLOSE + 40) then
        detail = piece.distance < CLOSE and 'close' or 'far'
      end
      if not piece.parts or detail ~= piece.detail then
        piece.detail = detail
        create(piece)
      elseif piece.version ~= version then
        piece.version = version
        for _, part in ipairs(piece.parts) do
          reshapePart(part)
          breathe()
        end
      end
      -- start over from what's closest
      if os.preciseClock() - started > 1 then break end
    end
    coroutine.yield()
  end
end

local worker

-- the sheet lies on the highway, the ground beside it is painted
local painted = track:findMeshes('{ material:mat_jimen_01, material:mat_jimen_01_sh, material:mat_jimen_02, material:mat_jimen_02_sh, material:mat_jimen_03, material:mat_sitamiti00, material:mat_sitamiti00_sh, material:mat_sitamiti01, material:mat_sitamiti01_sh }')
local plants = track:findMeshes('{ material:mat_grass_wal_01, material:mat_tree_sitamichi00_sh_b, material:mat_ikegaki_1, material:mat_tree03_sh, material:mat_tree_sitamichi01_sh, material:mat_tree_sitamiti00_sh, material:mat_tree_sitamichi00_sh, material:mat_tree_sitamiti01_sh, material:mat_PA_tatsumi_syokubutu01, material:mat_PA_tatsumi_syokubutu02, material:mat_PA_siba_komono01, material:mat_PA_siba_syokubutu01, material:mat_PA_siba_syokubutu02, material:mat_tree_01, material:mat_tree_02_sh, material:mat_tree_02, material:mat_tree_2a, material:mat_tree_2b, material:mat_m_tree_03_sh, material:mat_tree_03_sh, material:mat_tree_03, material:mat_tree_04, material:mat_tree04_sh, material:mat_tree_06, material:mat_tree_06_01, material:mat_tree_06_02, material:mat_ikegaki_3_sh, material:mat_ikegaki_inner, material:mat_ikegaki_top, material:mat_ikegaki_side, material:mat_bush_03a, material:mat_bush_03b, material:mat_bush_04a, material:mat_bush_04b, material:mat_bush_04b_pink, material:mat_bush_04c, material:mat_bush_04c_pink, material:mat_bush_05a, material:mat_bush_05b, material:mat_bush_05c, material:mat_bush_06, material:mat_grass_seitaka, material:mat_tree_05, material:mat_tree_08_01, material:mat_tree_07 }')
local original = {}
for i = 1, #painted do
  original[i] = {
    ksAmbient = painted:getMaterialPropertyValue(i, 'ksAmbient'),
    ksDiffuse = painted:getMaterialPropertyValue(i, 'ksDiffuse'),
  }
end

local white = false
local function paint(on)
  if on == white then return end
  white = on
  if on then
    painted:setMaterialTexture('txDiffuse', folder .. '/snow.dds')
    painted:setMaterialProperty('ksAmbient', 0.25)
    painted:setMaterialProperty('ksDiffuse', 0.25)
    return
  end
  painted:resetSkin()
  for i, properties in ipairs(original) do
    for name, value in pairs(properties) do painted:at(i):setMaterialProperty(name, value) end
  end
end

local fallen -- what the server says, nil until it does

local function refresh()
  if not worker or not fallen then return end
  -- steps, as every one of them reshapes all the snow around
  local now = enabled:get() and math.ceil(fallen * 25) / 25 or 0
  if now == depth then return end
  -- new snow buries the tracks, but melting would leave them in the air
  if now < depth or now - depth > 0.2 then clearTrails() end
  depth = now
  version = version + 1
  root:setVisible(depth > 0)
  paint(depth > 0.3)
  plants:setMaterialProperty('seasonWinter', depth)
end

local function toggle(on)
  enabled:set(on)
  refresh()
end

local function ask()
  web.get(address, function(err, response)
    local amount = not err and response.status == 200 and tonumber(response.body)
    if not amount then return end
    fallen = math.saturateN(amount)
    refresh()
  end)
end

function script.update()
  if failed or not worker then return end
  deadline = os.preciseClock() + BUDGET
  if depth > 0 then
    local ok, err = coroutine.resume(worker)
    if not ok then
      failed = tostring(err)
      ac.log('snow: ' .. debug.traceback(worker, failed))
    end
  end
  updateTrails()
end

ac.onChatMessage(function(message, sender)
  local state = message:lower():match('^%s*snow (%a+)%s*$')
  if state ~= 'on' and state ~= 'off' then return false end
  if sender == 0 then toggle(state == 'on') end
  return true
end)

-- buttons in the Snow Roads app
ac.onSharedEvent('snowRoads', function(on) toggle(on == true) end)

web.loadRemoteAssets(files .. 'snow-textures-1.zip', function(err, result)
  if err then return ac.log('snow: no textures: ' .. tostring(err)) end
  folder = result
  web.get(files .. 'snow-lanes-1.zip', function(err, response)
    if err or response.status ~= 200 then return ac.log('snow: no lanes: ' .. tostring(err or response.status)) end
    local ok, problem = pcall(function()
      load(response.body, 'edges.txt', 'bank')
      load(response.body, 'lanes.txt', 'sheet')
    end)
    if not ok then return ac.log('snow: bad lanes: ' .. tostring(problem)) end
    ac.log('snow: ' .. #pieces .. ' pieces')
    worker = coroutine.create(work)
    ask()
    setInterval(ask, 10)
  end)
end)
