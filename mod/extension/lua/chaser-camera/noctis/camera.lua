-- Noctis third-person cameras for CSP. Chase sits close and moves on springs.
-- Gap sits farther back with a fixed lens and follows the car's heading.

local cfg = ac.INIConfig.scriptSettings():mapSection('SETTINGS', { STRENGTH = 1, SHAKE = 1 })
local worldUp = vec3(0, 1, 0)
local bumper, bumperMargin = 0.20, 1.45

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
    size and size.x > 0 and size.x * 0.5 or 0.95, ground, center and center.z or 0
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

  local roof, half, halfWidth, ground, center = carGeometry(origin)
  local pivot = origin + car.up * ground + car.look * center
  local moving = math.saturateN((speed - 3) / 25)
  local arm, eye, fov, pitch, angle, pitchForFit
  local shift, heave, roll = 0, 0, 0
  if cameraIndex == 1 then
    -- Aim down a few degrees like the stock view after its pitch correction.
    -- Moving in as the lens widens keeps the close view filled at speed.
    local g = car.acceleration
    local ahead = clamp(g.z, -1.6, 1.4) * moving
    local sideways = clamp(g.x, -1.8, 1.8) * moving
    if car.gear > lastGear and lastGear > 0 and car.gas > 0.4 then
      pull.kick(-1.5 * strength)
      dive.kick(-5 * strength)
    end
    lastGear = car.gear

    local travel = pull.update(ahead * (ahead > 0 and 0.95 or 0.28) * strength, dt)
    local tip = dive.update(ahead * (ahead > 0 and 0.7 or 2.4) * strength, dt)
    local lag = turn.update(clamp(car.localAngularVelocity.y, -1.2, 1.2) * -0.16 * moving * strength, dt)
    velocity:set(math.applyLag(velocity, car.velocity, 0.975, dt))
    local pace = #velocity
    local slip = -math.dot(side, velocity) / math.max(pace, 0.1) * math.sqrt(pace) / 10
    angle = clamp(slip, -1, 1) * math.rad(40) * moving * math.min(strength, 1) + lag

    fast = smooth(fast, speedTarget, 1.6, dt)
    fov = 56 + (17 * fast ^ 1.15 + clamp(ahead, 0, 1) * 2.5) * math.min(strength, 1.4)
    local lensScale = math.tan(math.rad(28)) / math.tan(math.rad(fov * 0.5))
    local brakeRoom = 1.08 * fast * (1 - fast) * math.min(strength, 1)
    arm = (parameters.distance - 0.70) * lensScale + travel + brakeRoom
    eye = math.max(parameters.height + 0.20, roof + 0.16)
    local basePitch = clamp(parameters.pitch - 6 - clamp((roof - 1.45) / 0.30, 0, 1), -9, 0)

    clock = (clock + dt) % 1000
    rough = smooth(rough, clamp(math.abs(g.y - 1), 0, 1.2) * moving, 7, dt)
    local shake = (fast ^ 2.2 * 0.55 + rough * 0.5) * cfg.SHAKE * strength
    heave = math.perlin(clock * 6.1 + 40, 2) * 0.016 * shake
    shift = sway.update(sideways * 0.16 * strength, dt) + math.perlin(clock * 5.3 + 3, 2) * 0.012 * shake
    roll = lean.update(sideways * 1.1 * strength, dt) + math.perlin(clock * 3.9 + 120, 2) * 0.12 * shake
    pitch = clamp(basePitch - 0.6 * tip - math.perlin(clock * 4.7 + 80, 2) * 0.16 * shake, -12, 4)
    pitchForFit = math.min(pitch, basePitch + 1.8 * clamp(travel, -0.6, 0))
  else
    -- CHASE_1 is a level mount with a fixed lens. Only a little sideslip
    -- rotates the mount off the heading, independent of steering and braking.
    local slip = -math.dot(side, car.velocity) / math.max(car.speedMs, 1)
    gapAngle = smooth(gapAngle, clamp(slip * 0.091, -0.012, 0.012) * moving, 12, dt)
    angle = gapAngle * math.min(strength, 2)
    arm = parameters.distance + 1.30 + 0.40 * clamp((2 * half - 4.70) / 0.25, 0, 1)
    eye = math.max(clamp(parameters.height + 0.16, 2.0, 2.10), roof + 0.56)
    pitch, fov = clamp(parameters.pitch - 2.2, -5, -3), 64
  end

  angle = angle + lookAround * math.pi
  local sin, cos = math.sin(angle), math.cos(angle)
  local back = side * sin - look * cos
  local distance = half + arm
  if cameraIndex == 1 then
    -- Test the closest rear corner during an orbit as well as straight ahead.
    local nearEdge = half * math.abs(cos) + halfWidth * math.abs(sin)
    local rise = eye + heave - bumper
    local slope = math.tan(math.rad(fov * 0.5 - pitchForFit - bumperMargin))
    distance = math.max(distance, nearEdge + rise / slope)
    -- Give up a little upward tilt before giving up inward travel under braking.
    local bumperAngle = math.deg(math.atan(rise / (distance - nearEdge)))
    pitch = math.min(pitch, fov * 0.5 - bumperMargin - bumperAngle)
  end
  ac.Camera.position = pivot + back * distance + worldUp * (eye + heave) + side * shift
  ac.Camera.direction = (-1 * back + worldUp * math.tan(math.rad(pitch))):normalize()
  local orbitSide = side * cos + look * sin
  ac.Camera.up = (worldUp + orbitSide * math.tan(math.rad(roll))):normalize()
  ac.Camera.fov = fov
end
