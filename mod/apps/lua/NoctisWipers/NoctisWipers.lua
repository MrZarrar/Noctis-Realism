-- Wipers follow the rain. Whoever turns them by hand keeps control until the rain has stopped and starts again
local settings = ac.storage({ active = true, widen = true })
local set, byHand, wait = nil, false, 0

local function wanted(car, rain)
  if rain < 0.02 then return 0 end
  -- Mode 0 is off. Drizzle gets the slowest, a storm the fastest one the car has
  local fastest = car.wiperModes - 1
  return math.max(1, math.min(fastest, math.ceil(math.min(1, rain * 2) * fastest)))
end

-- Speed from the cockpit: the view widens as the car goes faster and a bit more while it accelerates. Head movement is left alone. The
-- own field of view is kept, also when the game ends while the view is wider
local kept = ac.storage({ base = 0, wide = false }, 'view_') -- written when widening starts and ends only: each change is a file on the disk
local base, applied, extra, thrust = nil, nil, 0, 0

local headWorks, head = true, require('head')
local passengerButton = ac.ControlButton('noctis.realism/Passenger phone camera', { keyboard = { key = ui.KeyIndex.P, ctrl = true, shift = true }, hold = false })
passengerButton:onPressed(function () head.passenger = not head.passenger end)
-- Vertical field of view of a phone held sideways. Its normal lens is 26 mm, the wide one is 0.5x
local function phoneView()
  local lens = tonumber(ac.load('noctis.phoneLens')) or 0
  return 2 * math.deg(math.atan(10.1 / (26 * (lens >= 0.4 and lens or 0.5))))
end

-- The passenger's view takes the place of the dashboard view, so the button of the game that changes views reaches it
local bySlot, settle = false, 0
local function updateSlot(dt)
  local sim = ac.getSim()
  settle = settle - dt
  if settle > 0 or sim.isVRMode or sim.isReplayActive or sim.isInMainMenu or sim.focusedCar ~= 0 then return end
  local mode = sim.cameraMode
  if bySlot and not head.passenger then bySlot = false end
  if bySlot and mode ~= ac.CameraMode.Cockpit then
    bySlot, head.passenger, head.cut = false, false, true
    -- The next press leads to the seat of the driver, as it does after the dashboard view. Other cameras are left alone
    if mode == ac.CameraMode.Drivable then
      ac.setCurrentDrivableCamera(ac.DrivableCamera.Chase) -- the game would go back to the last one it had
      ac.setCurrentCamera(ac.CameraMode.Cockpit) settle = 0.25
    end
  elseif not bySlot and mode == ac.CameraMode.Drivable and sim.driveableCameraMode == ac.DrivableCamera.Dash then
    bySlot, head.passenger, head.cut = true, true, true
    ac.setCurrentCamera(ac.CameraMode.Cockpit) settle = 0.25
  end
end

local function updateView(dt)
  local sim, car = ac.getSim(), ac.getCar(0)
  if not car or sim.isVRMode then return end
  local now = sim.firstPersonCameraFOV
  if not base then
    base = (kept.wide and math.abs(now - kept.base) < 50) and kept.base or now
    applied = now
  elseif math.abs(now - applied) > 0.05 then
    base = base + (now - applied) -- changed by hand
    applied = now
  end
  local wish = 0
  -- Road cars pull about half a g: that is full effect. It hits at once and eases off slowly, like being pushed into the seat
  local g = math.max(0, math.min(1, car.acceleration.z / 0.5)) * math.min(1, car.speedKmh / 15)
  thrust = thrust + (g - thrust) * (1 - math.exp(-(g > thrust and 7 or 2) * dt))
  if g == 0 and thrust < 0.005 then thrust = 0 end
  if settings.widen and sim.cameraMode == ac.CameraMode.Cockpit and sim.focusedCar == 0 then
    local fast = math.max(0, math.min(1, (car.speedKmh - 30) / 210))
    wish = (5 * fast ^ 1.1 + 2.5 * thrust) * (tonumber(ac.load('noctis.cockpit')) or 0)
  end
  local phone = head.passenger and sim.cameraMode == ac.CameraMode.Cockpit and sim.focusedCar == 0
  if phone then wish = phoneView() - base end
  if head.cut then extra = wish end
  extra = extra + (wish - extra) * (1 - math.exp(-((phone or wish > extra) and 8 or 3) * dt))
  if wish == 0 and math.abs(extra) < 0.05 then extra = 0 end
  local to = base + extra
  if math.abs(to - applied) > 0.02 or (extra == 0 and applied ~= base) then
    ac.setFirstPersonCameraFOV(to)
    applied = to
    local wide = extra ~= 0
    if wide ~= kept.wide or (wide and math.abs(base - kept.base) > 0.02) then kept.base, kept.wide = base, wide end
  end
end

local viewWorks, slotWorks, lampsWork, lamps = true, true, true, require('lamps')
ac.onRelease(function ()
  pcall(head.release)
  if base and applied ~= base then ac.setFirstPersonCameraFOV(base) end
end)

function script.update(dt)
  if slotWorks then
    local ok, err = pcall(updateSlot, dt)
    if not ok then slotWorks = false ac.log('Noctis Wipers: passenger view, ' .. tostring(err)) end
  end
  if viewWorks then
    local ok, err = pcall(updateView, dt) -- never in the way of the wipers
    if not ok then viewWorks = false ac.log('Noctis Wipers: view, ' .. tostring(err)) end
  end
  if headWorks then
    local ok, err = pcall(head.update, dt, tonumber(ac.load('noctis.head')) or 1, tonumber(ac.load('noctis.shake')) or 1)
    if not ok then headWorks = false ac.log('Noctis Wipers: head, ' .. tostring(err)) end
  end
  if lampsWork then
    local ok, err = pcall(lamps, dt)
    if not ok then lampsWork = false ac.log('Noctis Wipers: lamps, ' .. tostring(err)) end
  end
  local car = ac.getCar(0)
  if not settings.active or not car or car.wiperModes < 2 then return end
  local rain = ac.getSim().rainIntensity
  if rain < 0.02 then byHand = false end
  if set and car.wiperSelectedMode ~= set and wait < -1 then byHand, set = rain >= 0.02, nil end
  wait = wait - dt
  if byHand or wait > 0 then return end
  local mode = wanted(car, rain)
  if mode ~= car.wiperSelectedMode then
    ac.setWiperMode(mode)
    wait = 3 -- no jumping between two speeds
  end
  set = mode
end

function windowMain()
  if ui.checkbox('Wipers follow the rain', settings.active) then settings.active = not settings.active end
  ui.text('Passenger phone camera, extra button')
  passengerButton:control(vec2(260, 0))
  if ui.checkbox('View widens with speed', settings.widen) then settings.widen = not settings.widen end
  local car = ac.getCar(0)
  if car and car.wiperModes < 2 then ui.text('This car has no wipers') elseif byHand then ui.text('Set by hand until the rain stops') end
end
