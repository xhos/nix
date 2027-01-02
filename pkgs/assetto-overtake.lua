-- GARAGE in the script's section sends best runs to asseta garage.
local config = ac.configValues({ GARAGE = '' })
local sim = ac.getSim()
local me = ac.getCar(0)

local MIN_SPEED = 80 -- km/h
local RUN_TIME = 10 -- seconds without an overtake until the run is saved
local CRASH = 3 -- m/s
local TRIM = 0.3 -- metres shaved off the boxes, so mirrors can touch

local best = {
  score = ac.storage('overtakeScore', 0),
  overtakes = ac.storage('overtakeCount', 0),
  car = ac.storage('overtakeCar', ''),
}
local hud = ac.storage('overtakeHud', true)
local run = { score = 0, overtakes = 0, left = 0 }
local cars = {} -- per traffic car: last position, and how it's being passed
local board = {} -- driver name -> best
local note, noteLeft, noteColor = '', 0, rgbm(1, 1, 1, 1)
local boardLeft = 0
local graceLeft = 5 -- after a teleport, cars may overlap
local lastPos, lastVelocity = me.position:clone(), me.velocity:clone()

local function say(text, color)
  note, noteLeft, noteColor = text, 3, color or rgbm(1, 1, 1, 1)
end

ac.onChatMessage(function(message, sender)
  local state = message:lower():match('^%s*hud (%a+)%s*$')
  if state ~= 'on' and state ~= 'off' then return false end
  if sender == 0 then
    hud:set(state == 'on')
    say('Overtake score on')
  end
  return true
end)

local function commas(n)
  local s = tostring(math.floor(n)):reverse():gsub('(%d%d%d)', '%1,'):reverse()
  return (s:gsub('^,', ''))
end

local function multiplier() return math.min(5, 1 + run.overtakes * 0.1) end

-- everyone on the server keeps the others' bests
local scoreEvent
scoreEvent = ac.OnlineEvent({
  ac.StructItem.key('overtakeScore'),
  score = ac.StructItem.int32(),
  overtakes = ac.StructItem.int32(),
  hello = ac.StructItem.boolean(),
}, function(sender, data)
  if not sender then return end
  if data.score > 0 then
    board[ac.getDriverName(sender.index) or '?'] = { score = data.score, overtakes = data.overtakes }
  end
  if data.hello and sender.index ~= 0 then
    setTimeout(function()
      scoreEvent({ score = best.score:get(), overtakes = best.overtakes:get(), hello = false })
    end, 1 + math.random() * 3, 'overtakeReply')
  end
end)

local function share(hello)
  scoreEvent({ score = best.score:get(), overtakes = best.overtakes:get(), hello = hello })
  if config.GARAGE == '' or best.score:get() == 0 then return end
  web.post(config.GARAGE .. '/api/scores', { ['Content-Type'] = 'application/json' }, JSON.stringify({
    by = ac.getUserSteamID(),
    name = ac.getDriverName(0),
    car = best.car:get(),
    score = best.score:get(),
    overtakes = best.overtakes:get(),
  }), function(err, response)
    if err and err ~= '' then
      ac.log('overtake: ' .. tostring(err))
    elseif response.status >= 300 then
      ac.log('overtake: garage said ' .. response.status .. ' ' .. tostring(response.body))
    end
  end)
end
setTimeout(function() share(true) end, 15)

local function finish()
  if run.score > best.score:get() then
    best.score:set(run.score)
    best.overtakes:set(run.overtakes)
    best.car:set(ac.getCarID(0))
    share(false)
    say('New best: ' .. commas(run.score), rgbm(0.4, 1, 0.6, 1))
  elseif run.score > 0 then
    say('Saved: ' .. commas(run.score))
  end
  if run.score > 0 then boardLeft = 8 end
  run = { score = 0, overtakes = 0, left = 0 }
end

local function crash()
  if run.score > 0 then
    say('Crash, lost ' .. commas(run.score), rgbm(1, 0.4, 0.35, 1))
    boardLeft = 8
  end
  run = { score = 0, overtakes = 0, left = 0 }
  for _, t in pairs(cars) do t.ahead = false end
end

-- half of a car's size along an axis
local function reach(car, axis)
  return math.abs(car.side:dot(axis)) * math.max(car.aabbSize.x, 1.5) / 2
    + math.abs(car.look:dot(axis)) * math.max(car.aabbSize.z, 3) / 2
end

local function center(car) return car.position + car.look * car.aabbCenter.z end

-- Returns how fast we're driving into the car, and the way out.
local function impact(other)
  local between = center(me) - center(other)
  if math.abs(between.y) > 2 then return end
  local relative = me.velocity - other.velocity
  local speed, out, soonest = 0, nil, math.huge
  for _, axis in ipairs({ other.side, other.look }) do
    local offset = between:dot(axis)
    local depth = reach(me, axis) + reach(other, axis) - TRIM - math.abs(offset)
    if depth <= 0 then return end
    local away = offset < 0 and -1 or 1
    local closing = -away * relative:dot(axis)
    -- the side that was crossed last is the one that was hit
    if closing > 0 and depth / closing < soonest then
      soonest, speed, out = depth / closing, closing, axis * away
    end
  end
  return speed, out
end

local function overtaken(other, gap)
  local near, text = 1, ''
  if gap < 0.6 then
    near, text = 3, 'Very close '
  elseif gap < 1.2 then
    near, text = 2, 'Close '
  end
  run.overtakes = run.overtakes + 1
  local points = math.floor(10 * math.min(me.speedKmh, 450) / 100 * near * multiplier())
  run.score = run.score + points
  run.left = RUN_TIME
  say(text .. '+' .. points, near == 3 and rgbm(1, 0.8, 0.3, 1) or nil)
end

local function traffic(other, t, dt)
  local jumped = t.pos:distance(other.position) > other.velocity:length() * dt + 5
  t.pos:set(other.position)
  if jumped then t.ahead, t.grace = false, 1 end
  t.grace = math.max(0, t.grace - dt)
  t.cooldown = math.max(0, t.cooldown - dt)

  local offset = other.position - me.position
  if offset:length() > 60 then
    t.ahead = false
    return
  end

  if graceLeft == 0 and t.grace == 0 then
    local speed, out = impact(other)
    if speed and speed > 1 then
      if physics.allowed() then physics.setCarVelocity(0, me.velocity + out * speed) end
      if speed > CRASH then return true end
    end
    if me.collidedWith == other.index + 1 and (me.velocity - lastVelocity):length() > CRASH then return true end
  end

  local along = offset:dot(me.look)
  if along > 2 then
    if not t.ahead then t.ahead, t.gap = true, math.huge end
  end
  if not t.ahead then return end
  if math.abs(along) < reach(me, me.look) + reach(other, me.look) then
    t.gap = math.min(t.gap, math.abs(offset:dot(me.side)) - reach(me, me.side) - reach(other, me.side))
  end
  if along < -2 then
    t.ahead = false
    local gap = math.min(t.gap, math.abs(offset:dot(me.side)) - reach(me, me.side) - reach(other, me.side))
    if gap < 6 and math.abs(offset.y) < 3 and other.look:dot(me.look) > 0.5 and t.cooldown == 0
      and me.speedKmh > MIN_SPEED and me.speedKmh - other.speedKmh > 10 then
      t.cooldown = 5
      overtaken(other, gap)
    end
  end
end

function script.update(dt)
  if not sim.isLive or dt <= 0 then return end
  noteLeft = math.max(0, noteLeft - dt)
  boardLeft = math.max(0, boardLeft - dt)
  graceLeft = math.max(0, graceLeft - dt)

  if me.position:distance(lastPos) > me.velocity:length() * dt + 5 then
    finish()
    graceLeft = 6 -- the teleport map turns collisions off for 5
    for _, t in pairs(cars) do t.ahead = false end
  end
  lastPos:set(me.position)

  local crashed = false
  for i = 1, sim.carsCount - 1 do
    local other = ac.getCar(i)
    if other and other.isConnected and (ac.getCarID(i) or ''):sub(1, 8) == 'traffic_' then
      cars[i] = cars[i] or { pos = other.position:clone(), ahead = false, gap = math.huge, grace = 1, cooldown = 0 }
      crashed = traffic(other, cars[i], dt) or crashed
    else
      cars[i] = nil
    end
  end
  -- scraping the ground also counts as a contact, so go by the speed lost
  if me.collidedWith == 0 and lastVelocity:length() - me.velocity:length() > CRASH and graceLeft == 0 then crashed = true end
  lastVelocity:set(me.velocity)
  if crashed then crash() end

  if run.left > 0 then
    run.left = run.left - dt
    if run.left <= 0 then finish() end
  end
end

local function text(value, size, x, y, width, align, color)
  ui.dwriteDrawTextClipped(value, size, vec2(x, y), vec2(x + width, y + size * 1.5), align, ui.Alignment.Center, false, color)
end

local function drawBoard(screen)
  local rows = {}
  for name, b in pairs(board) do rows[#rows + 1] = { name = name, score = b.score, overtakes = b.overtakes } end
  if #rows == 0 then return end
  table.sort(rows, function(a, b) return a.score > b.score end)
  local count = math.min(#rows, 8)
  local x, y = screen.x - 360, screen.y * 0.2
  ui.drawRectFilled(vec2(x, y), vec2(x + 330, y + 50 + count * 28), rgbm(0, 0, 0, 0.75), 10)
  text('Overtakes', 18, x + 16, y + 10, 298, ui.Alignment.Start, rgbm(1, 1, 1, 1))
  for i = 1, count do
    local row, top = rows[i], y + 14 + i * 28
    local color = row.name == ac.getDriverName(0) and rgbm(1, 0.8, 0.3, 1) or rgbm(1, 1, 1, 0.9)
    text(row.name, 16, x + 16, top, 200, ui.Alignment.Start, color)
    text(commas(row.score), 16, x + 216, top, 98, ui.Alignment.End, color)
  end
end

function script.drawUI()
  if not sim.isLive or not hud:get() then return end
  local screen = ac.getUI().windowSize
  local x, y = screen.x / 2 - 200, screen.y * 0.07
  ui.pushDWriteFont('Segoe UI;Weight=Bold')
  if run.left > 0 then
    ui.beginOutline()
    text(commas(run.score), 44, x, y, 400, ui.Alignment.Center, rgbm(1, 1, 1, 1))
    text(string.format('x%.1f   %d passed', multiplier(), run.overtakes), 18, x, y + 62, 400, ui.Alignment.Center, rgbm(1, 1, 1, 0.85))
    ui.endOutline(rgbm(0, 0, 0, 0.6), 1)
    local half = 90 * run.left / RUN_TIME
    ui.drawRectFilled(vec2(screen.x / 2 - half, y + 92), vec2(screen.x / 2 + half, y + 95), rgbm(1, 1, 1, 0.8))
  end
  if noteLeft > 0 then
    ui.beginOutline()
    text(note, 24, x, y + 102, 400, ui.Alignment.Center, rgbm(noteColor.r, noteColor.g, noteColor.b, math.min(1, noteLeft)))
    ui.endOutline(rgbm(0, 0, 0, 0.6 * math.min(1, noteLeft)), 1)
  end
  if boardLeft > 0 or me.speedKmh < 3 then drawBoard(screen) end
  ui.popDWriteFont()
end
