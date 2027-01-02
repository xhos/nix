local track = ac.findNodes('trackRoot:yes')
local groups = {
  -- highway
  { brightness = 0.35, filter = '{ material:mat_road_01, material:mat_road_01_seamless, material:mat_road_02, material:mat_road_03, material:mat_road_03_side, material:mat_road_04, material:roadr1 }' },
  -- ground and city streets
  { brightness = 0.25, filter = '{ material:mat_jimen_01, material:mat_jimen_01_sh, material:mat_jimen_02, material:mat_jimen_02_sh, material:mat_jimen_03, material:mat_sitamiti00, material:mat_sitamiti00_sh, material:mat_sitamiti01, material:mat_sitamiti01_sh }' },
}

local enabled = ac.storage('snowRoads', true)
local roads = track:findMeshes('{ ?ROAD?, ?Road?, ?road?, ?ASPH?, ?Asph?, ?asph?, ?jnc_asp? }')
local folder

for _, group in ipairs(groups) do
  group.meshes = track:findMeshes(group.filter)
  group.original = {}
  for i = 1, #group.meshes do
    group.original[i] = {
      ksAmbient = group.meshes:getMaterialPropertyValue(i, 'ksAmbient'),
      ksDiffuse = group.meshes:getMaterialPropertyValue(i, 'ksDiffuse'),
    }
  end
end

local function cover()
  roads:setMaterialProperty('seasonWinter', 1)
  if not folder then return end
  for _, group in ipairs(groups) do
    group.meshes:setMaterialTexture('txDiffuse', folder .. '/slush.dds')
    group.meshes:setMaterialProperty('ksAmbient', group.brightness)
    group.meshes:setMaterialProperty('ksDiffuse', group.brightness)
  end
end

local function clear()
  roads:setMaterialProperty('seasonWinter', 0)
  for _, group in ipairs(groups) do
    group.meshes:resetSkin()
    for i, properties in ipairs(group.original) do
      local mesh = group.meshes:at(i)
      for name, value in pairs(properties) do mesh:setMaterialProperty(name, value) end
    end
  end
end

local sim = ac.getSim()
local covered = false

-- warm weather brings rain, so the snow goes
local function refresh()
  local on = enabled:get() and sim.ambientTemperature < 5
  if on == covered then return end
  covered = on
  if on then cover() else clear() end
end

local function toggle(on)
  enabled:set(on)
  refresh()
  ac.log('snow: roads ' .. (on and 'on' or 'off'))
end

ac.onChatMessage(function(message, sender)
  local state = message:lower():match('^%s*snow (%a+)%s*$')
  if state ~= 'on' and state ~= 'off' then return false end
  if sender == 0 then toggle(state == 'on') end
  return true
end)

-- buttons in the Snow Roads app
ac.onSharedEvent('snowRoads', function(on) toggle(on == true) end)

local url = string.format('http://%s:%d/static/snow.zip', ac.getServerIP(), ac.getServerPortHTTP())
web.loadRemoteAssets(url, function(err, result)
  if err then
    ac.log('snow: download failed: ' .. tostring(err))
    return
  end
  folder = result
  covered = false
  refresh()
end)
setInterval(refresh, 2)
