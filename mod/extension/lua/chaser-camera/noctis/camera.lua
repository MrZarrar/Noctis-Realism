-- Noctis third-person cameras for CSP. Chase hangs behind the car on springs: the car pulls away when it accelerates and comes back
-- under braking, the view opens up with speed, corners show the side of the car. It takes nothing from the wheels, their travel shakes it.
-- Gap sits farther back with a fixed lens and follows the car's heading.

local cfg = ac.INIConfig.scriptSettings():mapSection('SETTINGS', { STRENGTH = 1, SHAKE = 1 })
local worldUp = vec3(0, 1, 0)

-- The close camera hangs on springs. Substeps keep the integration stable at low frame rates.
local function spring(rate, damping)
  local value, speed = 0, 0
  return {
    update = function (target, dt)
      local steps = math.max(1, math.ceil(dt / 0.008))
      local h = dt / steps
      for _ = 1, steps do
        speed = speed + ((target - value) * rate * rate - 2 * damping * rate * speed) * h
        value = value + speed * h
      end
      return value
    end,
    kick = function (by) speed = speed + by end,
    reset = function () value, speed = 0, 0 end,
  }
end

local pull, lean, sway, turn, dive = spring(5.5, 0.62), spring(5, 0.8), spring(4.5, 0.85), spring(6, 0.9), spring(6.5, 0.6)
local springs = { pull, lean, sway, turn, dive }
local velocity, lookAround, fast, rough, gapAngle = vec3(), 0, 0, 0, 0
local lastGear, lastPos, lastIndex, clock = 0, vec3(), nil, 0

local function smooth(value, target, rate, dt) return value + (target - value) * (1 - math.exp(-rate * dt)) end
local function clamp(v, low, high) return v ~= v and 0 or math.max(low, math.min(high, v)) end

local function carGeometry(origin)
  local ground, count = 0, 0
  if car.wheels then
    for i = 0, 3 do
      local wheel = car.wheels[i]
      if wheel and wheel.tyreRadius > 0 then
        local radius = wheel.tyreLoadedRadius
        if not radius or radius < wheel.tyreRadius * 0.7 or radius > wheel.tyreRadius then radius = wheel.tyreRadius end
        ground = ground + math.dot(wheel.position - origin, car.up) - radius
        count = count + 1
      end
    end
  end
  ground = count > 0 and ground / count or 0
  if ground ~= ground or ground < -1 or ground > 0.3 then ground = 0 end

  local size, center = car.aabbSize, car.aabbCenter
  local roof = size and size.y > 0 and size.y or 1.35
  if size and center then roof = math.max(roof, center.y + size.y * 0.5 - ground) end
  return roof, size and size.z > 0 and size.z * 0.5 or 2.25,
    ground, center and center.z or 0
end

-- Height, arm and aim of 3.4, the ones that felt right
local function chase(dt, strength, parameters, pos, moving)
  local look, side, up = car.look, car.side, car.up
  local g = car.acceleration
  local ahead, sideways = clamp(g.z, -1.6, 1.4) * moving, clamp(g.x, -1.8, 1.8) * moving
  -- Gear changes: thrust is gone for a moment and comes back
  if car.gear > lastGear and lastGear > 0 and car.gas > 0.4 then
    pull.kick(-1.5 * strength)
    dive.kick(-5 * strength)
  end
  lastGear = car.gear

  -- Metres the car is further away or closer, degrees the view tips
  local away = pull.update(ahead * (ahead > 0 and 0.95 or 0.28) * strength, dt)
  local tip = dive.update(ahead * (ahead > 0 and 0.7 or 2.4) * strength, dt)
  local roll = lean.update(sideways * 1.1 * strength, dt)
  local shift = sway.update(sideways * 0.16 * strength, dt)
  -- The camera turns a moment later than the car
  local late = turn.update(clamp(car.localAngularVelocity.y, -1.2, 1.2) * -0.16 * moving * strength, dt)

  -- The view opens with speed. The camera comes closer meanwhile, so the car keeps its size and only the world rushes past
  fast = smooth(fast, math.saturateN((car.speedKmh - 40) / 260), 1.6, dt)
  local fov = 56 + (17 * fast ^ 1.15 + clamp(ahead, 0, 1) * 2.5) * math.min(strength, 1.4)
  local size = car.aabbSize
  local over = size and math.max(0, size.y - 1.35) or 0 -- how much taller than a sports car it is
  local arm = parameters.distance + 1.6 + 3.2 * over -- the rear bumper stays in the picture
  local distance = arm * (1 - 0.55 * (1 - math.tan(math.rad(28)) / math.tan(math.rad(fov / 2)))) + away
  distance = math.max(distance, arm * (over > 0.1 and 0.85 or 0.7))
  -- Tall cars: the camera has to look over the roof, or the road ahead is hidden
  local height = math.max(parameters.height - 0.3 - 0.14 * fast * strength, size and size.y + 0.25 + over * 0.9 or 0)

  -- Slides: the camera looks along the way the car goes. At walking pace it stays behind the car
  velocity:set(math.applyLag(velocity, car.velocity, 0.975, dt))
  local pace = #velocity
  local slip = clamp(-math.dot(side, velocity) / math.max(pace, 0.1) * math.sqrt(pace) / 10, -1, 1) * math.saturateN(car.speedMs - 1)
  local angle = slip * math.rad(40) * math.min(strength, 1) + late + lookAround * math.pi
  local sin, cos = math.sin(angle), math.cos(angle)

  -- Air and road shake the camera, more of it the faster it goes. Slow noise, a camera on an arm does not rattle
  clock = (clock + dt) % 1000
  rough = smooth(rough, clamp(math.abs(g.y - 1), 0, 1.2) * moving, 7, dt)
  local shake = (fast ^ 2.2 * 0.55 + rough * 0.5) * cfg.SHAKE * strength
  local function wobble(rate, seed) return math.perlin(clock * rate + seed, 2) end

  local position = pos + side * (shift + wobble(5.3, 3) * 0.012 * shake) + (side * sin - look * cos) * distance + worldUp * (height + wobble(6.1, 40) * 0.016 * shake)
  -- Looks further ahead and a bit higher over a tall car, so the road stays in the picture
  local direction = (pos + look * (1 + over * 6) + up * (1 - math.abs(lookAround) + over * 0.5) - position):normalize()
  direction:rotate(quat.fromAngleAxis(math.rad(5 - parameters.pitch + tip * 0.6 + wobble(4.7, 80) * 0.16 * shake), side))
  ac.Camera.position = position
  ac.Camera.direction = direction
  -- Horizon follows the car a bit, and tips in corners
  ac.Camera.up = (up + worldUp * 3 + side * (math.rad(roll + wobble(3.9, 120) * 0.12 * shake) * 4)):normalize()
  ac.Camera.fov = fov
end

function script.onCarChanged()
  lastIndex = nil
end

function script.update(dt, cameraIndex)
  dt = math.min(dt, 0.1)
  local strength = clamp(cfg.STRENGTH * (tonumber(ac.load('noctis.chase')) or 1), 0, 4)
  local parameters = ac.getCameraParameters(cameraIndex)
  local pos = car.transform.position
  local origin = car.position or pos
  local flatLook = vec3(car.look.x, 0, car.look.z)
  if flatLook:lengthSquared() < 1e-4 then flatLook = vec3(-car.side.z, 0, car.side.x) end
  local look = flatLook:normalize()
  local side = vec3(look.z, 0, -look.x)
  if math.dot(side, car.side) < 0 then side = side * -1 end

  local speed = car.speedKmh
  local speedTarget = math.saturateN((speed - 40) / 260)
  local desiredLook = ac.getDesiredLookDirection()
  local jumped = car.justJumped or (pos - lastPos):lengthSquared() > 400
  if jumped or lastIndex ~= cameraIndex or strength == 0 then
    for _, s in ipairs(springs) do s.reset() end
    velocity:set(car.velocity)
    fast, lastGear, rough, gapAngle = speedTarget, car.gear, 0, 0
    if jumped or not lastIndex then lookAround = desiredLook end
  end
  lastPos:set(pos)
  lastIndex = cameraIndex
  lookAround = smooth(lookAround, desiredLook, 9, dt)

  local moving = math.saturateN((speed - 3) / 25)
  if cameraIndex == 1 then return chase(dt, strength, parameters, pos, moving) end

  -- Gap is a level mount with a fixed lens. Only a little sideslip rotates it off the heading, independent of steering and braking
  local roof, half, ground, center = carGeometry(origin)
  local pivot = origin + car.up * ground + car.look * center
  local slip = -math.dot(side, car.velocity) / math.max(car.speedMs, 1)
  gapAngle = smooth(gapAngle, clamp(slip * 0.091, -0.012, 0.012) * moving, 12, dt)
  local angle = gapAngle * math.min(strength, 2)
  local arm = parameters.distance + 1.30 + 0.40 * clamp((2 * half - 4.70) / 0.25, 0, 1)
  local eye = math.max(clamp(parameters.height + 0.16, 2.0, 2.10), roof + 0.56)
  local pitch, fov = clamp(parameters.pitch - 2.2, -5, -3), 64

  angle = angle + lookAround * math.pi
  local sin, cos = math.sin(angle), math.cos(angle)
  local back = side * sin - look * cos
  local distance = half + arm
  ac.Camera.position = pivot + back * distance + worldUp * eye
  ac.Camera.direction = (-1 * back + worldUp * math.tan(math.rad(pitch))):normalize()
  ac.Camera.up = worldUp
  ac.Camera.fov = fov
end
