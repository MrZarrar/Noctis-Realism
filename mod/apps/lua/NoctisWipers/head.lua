-- The view from the cockpit moves like a camera in a pair of glasses: a head is never still. It drifts slowly, trembles a little, nods
-- under braking, leans in corners and gets the road through the seat. Sits below Neck FX, so looking into corners stays as it is set.
-- The seat position is only moved while driving in the cockpit and always given back.
local sin, exp, min, max, abs = math.sin, math.exp, math.min, math.max, math.abs
local base, was, clock = nil, nil, math.random() * 100

local function spring(rate, damping)
  local value, speed = 0, 0
  return function (target, dt, kick)
    local steps = max(1, math.ceil(dt / 0.008)) local h = dt / steps
    speed = speed + (kick or 0)
    for _ = 1, steps do
      speed = speed + ((target - value) * rate * rate - 2 * damping * rate * speed) * h
      value = value + speed * h
    end
    return value
  end
end
local nod, lean, bob, turn = spring(7, 0.55), spring(5.5, 0.6), spring(17, 0.28), spring(6, 0.8)
local function limit(v, most) return v ~= v and 0 or max(-most, min(most, v)) end
-- Never repeats in a way one would notice
local function wander(t, a) return (sin(t * 1.00 + a) + sin(t * 1.73 + a * 2.1) * 0.6 + sin(t * 2.91 + a * 3.7) * 0.35) / 1.95 end

local function same(a, b)
  return abs(a.position.x - b.x) + abs(a.position.y - b.y) + abs(a.position.z - b.z) < 2e-4 and abs(a.pitch - b.pitch) + abs(a.yaw - b.yaw) < 2e-3
end
local function put(x, y, z, pitch, yaw)
  ac.setOnboardCameraParams(0, ac.SeatParams(vec3(x, y, z), pitch, yaw), false)
  was = { x = x, y = y, z = z, pitch = pitch, yaw = yaw }
end
local head = {}
function head.release()
  if base and was then put(base.x, base.y, base.z, base.pitch, base.yaw) end
  base, was = nil, nil
end

function head.update(dt, strength)
  local sim, car = ac.getSim(), ac.getCar(0)
  if strength <= 0 or not car or sim.isVRMode or sim.isInMainMenu or sim.isReplayActive or sim.cameraMode ~= ac.CameraMode.Cockpit or sim.focusedCar ~= 0 then
    return head.release()
  end
  local now = ac.getOnboardCameraParams(0)
  if not base then base = { x = now.position.x, y = now.position.y, z = now.position.z, pitch = now.pitch, yaw = now.yaw }
  elseif was and not same(now, was) then -- the seat was moved by hand: that is the new middle
    base.x, base.y, base.z = base.x + now.position.x - was.x, base.y + now.position.y - was.y, base.z + now.position.z - was.z
    base.pitch, base.yaw = base.pitch + now.pitch - was.pitch, base.yaw + now.yaw - was.yaw
  end
  dt = min(dt, 0.1)
  if dt <= 0 then return end
  clock = clock + dt
  local g, moving = car.acceleration, min(1, car.speedKmh / 25)
  local pace = min(1, car.speedKmh / 260)
  local ahead, sideways, jolt = limit(g.z, 1.6) * moving, limit(g.x, 1.8) * moving, limit(g.y - 1, 1.5) * moving

  local tip = nod(ahead, dt)                              -- pushed into the seat, or towards the wheel
  local side = lean(sideways, dt)
  local jump = bob(jolt * 0.35, dt)                       -- bumps, twice and gone
  local look = turn(limit(car.localAngularVelocity.y, 1), dt)
  local shiver = (0.25 + 0.75 * pace * pace) * moving     -- engine and wind, more of it the faster it goes
  local road = (0.35 + 0.65 * pace) * moving              -- the seat never sits still on a real road, two to five times a second

  -- One degree is about 30 pixels: less than a third of that nobody sees next to Neck FX
  put(base.x + strength * (0.009 * wander(clock * 0.9, 1) + 0.025 * side + 0.0015 * shiver * wander(clock * 31, 4)),
    base.y + strength * (0.006 * wander(clock * 1.5, 2) - 0.025 * jump + 0.004 * road * wander(clock * 12, 11) + 0.0020 * shiver * wander(clock * 37, 5)),
    base.z + strength * (0.006 * wander(clock * 0.7, 3) - 0.040 * tip),
    base.pitch + strength * (0.70 * wander(clock * 0.8, 6) + 1.80 * tip + 1.60 * jump + 0.32 * road * wander(clock * 11, 10) + 0.12 * shiver * wander(clock * 29, 7)),
    base.yaw + strength * (1.00 * wander(clock * 0.6, 8) + 1.80 * look + 0.20 * road * wander(clock * 9, 12) + 0.08 * shiver * wander(clock * 26, 9)))
end
return head
