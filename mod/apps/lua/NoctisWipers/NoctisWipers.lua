-- Wipers follow the rain. Whoever turns them by hand keeps control until the rain has stopped and starts again
local settings = ac.storage({ active = true })
local set, byHand, wait = nil, false, 0

local function wanted(car, rain)
  if rain < 0.02 then return 0 end
  -- Mode 0 is off. Drizzle gets the slowest, a storm the fastest one the car has
  local fastest = car.wiperModes - 1
  return math.max(1, math.min(fastest, math.ceil(math.min(1, rain * 2) * fastest)))
end

function script.update(dt)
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
  local car = ac.getCar(0)
  if car and car.wiperModes < 2 then ui.text('This car has no wipers') elseif byHand then ui.text('Set by hand until the rain stops') end
end
