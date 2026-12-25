--------
-- Noctis chase camera. It hangs behind the car on a spring: the car pulls away when it accelerates and comes back under braking, the view
-- opens up with speed, corners show the side of the car and gear changes are felt. It only moves the view, nothing about driving changes.
--------

local cfg = ac.INIConfig.scriptSettings():mapSection('SETTINGS', { STRENGTH = 1, SHAKE = 1 })
local maximumAngle = { 40, 55 } -- degrees, how far the camera follows a slide, for both chase cameras

-- Follows a target like a mass on a spring. rate: how fast, damping below 1 swings a bit past it
local function spring(rate, damping)
  local value, speed = 0, 0
  return {
    update = function (target, dt)
      -- In small steps, so it stays calm at low frame rates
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
local velocity, lookAround, fast, rough = vec3(), 0, 0, 0
local lastGear, lastPos, clock = 0, vec3(), 0

local function smooth(value, target, rate, dt) return value + (target - value) * (1 - math.exp(-rate * dt)) end
local function clamp(v, low, high) return v ~= v and 0 or math.max(low, math.min(high, v)) end

function script.update(dt, cameraIndex)
  dt = math.min(dt, 0.1)
  local strength = cfg.STRENGTH * (tonumber(ac.load('noctis.chase')) or 1)
  local parameters = ac.getCameraParameters(cameraIndex)
  local pos, look, side, up = car.transform.position, car.look, car.side, car.up

  -- A car that was moved to another place takes the camera with it
  if car.justJumped or (pos - lastPos):lengthSquared() > 400 then
    for _, s in ipairs(springs) do s.reset() end
    velocity:set(car.velocity)
    fast, lastGear = 0, car.gear
    rough = 0
  end
  lastPos:set(pos)

  local speed = car.speedKmh
  local moving = math.saturateN((speed - 3) / 25)
  velocity:set(math.applyLag(velocity, car.velocity, 0.975, dt))
  local g = car.acceleration
  local ahead, sideways = clamp(g.z, -1.6, 1.4) * moving, clamp(g.x, -1.8, 1.8) * moving

  -- Gear changes: thrust is gone for a moment and comes back
  if car.gear ~= lastGear then
    if car.gear > lastGear and lastGear > 0 and car.gas > 0.4 then
      pull.kick(-1.5 * strength)
      dive.kick(-5 * strength)
    end
    lastGear = car.gear
  end

  -- Metres the car is further away or closer, degrees the view tips
  local away = pull.update((ahead > 0 and ahead * 0.95 or ahead * 0.28) * strength, dt)
  local tip = dive.update(ahead * (ahead > 0 and 0.7 or 2.4) * strength, dt)
  local roll = lean.update(sideways * 1.1 * strength, dt)
  local shift = sway.update(sideways * 0.16 * strength, dt)
  -- The camera turns a moment later than the car
  local late = turn.update(clamp(car.localAngularVelocity.y, -1.2, 1.2) * -0.16 * moving * strength, dt)

  -- The view opens with speed. The camera comes closer meanwhile, so the car keeps its size and only the world rushes past
  fast = smooth(fast, math.saturateN((speed - 40) / 260), 1.6, dt)
  local fov = 56 + (17 * fast ^ 1.15 + clamp(ahead, 0, 1) * 2.5 * moving) * math.min(strength, 1.4)
  local near = cameraIndex == 1
  local size, mid = car.aabbSize, car.aabbCenter
  local origin = car.position or pos

  -- Ground relative to the vehicle model origin.
  local ground = 0
  if car.wheels then
    for i = 0, 3 do
      local w = car.wheels[i]
      ground = ground
        + (math.dot(w.position - origin, up) - w.tyreRadius) / 4
    end

    if ground ~= ground or ground < -1 or ground > 0.3 then
      ground = 0
    end
  end

  local roof = size and size.y or 1.35
  if mid and size then
    roof = math.max(roof, mid.y + size.y * 0.5 - ground)
  end

  local t = clamp((roof - 1.2) / 0.55, 0, 1)
  local half = size and size.z * 0.5 or 2.25

  -- Longer arm for taller vehicles.
  local base = parameters.distance + 2.05 + 0.90 * t

  local height = roof + (
    near and 0.26 + 0.08 * t
         or 0.22 + 0.06 * t
  )

  -- Preserve the speed effect with less movement towards the roof.
  local zoom = 1 - math.tan(math.rad(28))
    / math.tan(math.rad(fov * 0.5))

  local distance = math.max(
    base * (1 - 0.24 * zoom) + away,
    half + height / math.tan(math.rad(fov * 0.5 + 7))
  )

  local pivot = origin + up * ground
    + look * (mid and mid.z or 0)

  -- Slides: the camera looks along the way the car goes. At walking pace it stays behind the car
  local pace = #velocity
  local slip = clamp(-math.dot(side, velocity) / math.max(pace, 0.1) * math.sqrt(pace) / 10, -1, 1) * math.saturateN(car.speedMs - 1)
  lookAround = smooth(lookAround, ac.getDesiredLookDirection(), 9, dt)
  local angle = slip * math.rad(maximumAngle[cameraIndex] or 45) + late + lookAround * math.pi
  local sin, cos = math.sin(angle), math.cos(angle)

  -- Air and road shake the camera, more of it the faster it goes. Slow noise, a camera on an arm does not rattle
  clock = (clock + dt) % 1000
  rough = smooth(rough, clamp(math.abs(g.y - 1), 0, 1.2) * moving, 7, dt)
  local shake = (fast ^ 2.2 * 0.55 + rough * 0.5) * cfg.SHAKE * strength
  local function wobble(rate, seed) return math.perlin(clock * rate + seed, 2) end

  local back = side * sin - look * cos

  local eye = height
    + wobble(6.1, 40) * 0.016 * shake

  local position = pivot
    + back * distance
    + up * eye
    + side * (shift + wobble(5.3, 3) * 0.012 * shake)

  -- Fixed resting pitch with the original dive spring.
  local down = (near and 5.5 or 3.5)
    + 0.6 * tip
    + wobble(4.7, 80) * 0.16 * shake

  -- Keep the rear bumper inside the bottom of the frame.
  down = math.max(
    down,
    math.deg(math.atan(eye / (distance - half)))
      + 1 - fov * 0.5
  )

  local direction = (
    back * -1 - up * math.tan(math.rad(down))
  ):normalize()

  ac.Camera.position = position
  ac.Camera.direction = direction
  -- Horizon follows the car a bit, and tips in corners
  ac.Camera.up = (up + vec3(0, 3, 0) + side * (math.rad(roll + wobble(3.9, 120) * 0.12 * shake) * 4)):normalize()
  ac.Camera.fov = fov
end
