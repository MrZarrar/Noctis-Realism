-- Offline only. Park on a straight, open the app and start a pass.
local node, model, origin, forward, distance
local status = 'Park on a straight first.'

local function offline()
  local sim = ac.getSim()
  return not sim.isOnlineRace and not sim.isAltOnlineRace
end

local function stop()
  if model then model:dispose() end
  if node then node:dispose() end
  node, model = nil, nil
end
ac.onRelease(stop)

local function start()
  stop()
  -- LOD D merges the painted panels into a black silhouette.
  local file = ac.getFolder(ac.FolderID.ContentCars) .. '/nohesi_traffic_audi_a6/van_lod_b.kn5'
  if not io.fileExists(file) then status = 'Missing No Hesi traffic A6 LOD B.' return end
  local car = ac.getCar(0)
  local wrapper = ac.findNodes('carsRoot:yes'):createBoundingSphereNode('nohesi_traffic_probe', 4)
  if not wrapper then status = 'Could not create the wrapper.' return end
  node, distance = wrapper, 10
  origin, forward = car.position:clone(), car.look:clone()
  wrapper:setOrientation(forward, car.up):setPosition(origin + forward * distance)
  status = 'Loading the A6.'
  wrapper:loadKN5Async(file, function (err, loaded)
    if wrapper ~= node or not offline() then
      if loaded then loaded:dispose() end
      return
    end
    if err or not loaded then stop() status = 'Could not load the A6.' return end
    model, status = loaded, 'Check Traffic on the Noctis page.'
  end)
end

function script.update(dt)
  if not node then return end
  if not offline() then stop() return end
  if model then
    distance = distance + dt * 12
    if distance > 105 then distance = 10 end
    node:setPosition(origin + forward * distance)
  end
end

function script.windowMain()
  if not offline() then ui.text('Offline sessions only.') return end
  ui.text(status)
  if node then
    if ui.button('Stop') then stop() status = 'Stopped.' end
  elseif ui.button('Start') then start() end
end
