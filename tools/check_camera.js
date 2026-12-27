// Exercises the shipped camera in Fengari. The camera sheet uses --geometry for its poses.
// Usage: node tools/check_camera.js <Lua dependency cache> <camera.lua> <app.lua|--geometry>
const path = require('path'), fs = require('fs')
const { lua, lauxlib, lualib, to_luastring } = require(path.join(process.argv[2], 'node_modules', 'fengari'))
const mock = `
local V = {}
V.__index = V
function vec3(x, y, z) return setmetatable({x = x or 0, y = y or 0, z = z or 0}, V) end
V.__add = function (a, b) return vec3(a.x + b.x, a.y + b.y, a.z + b.z) end
V.__sub = function (a, b) return vec3(a.x - b.x, a.y - b.y, a.z - b.z) end
V.__mul = function (a, k) if type(a) == 'number' then a, k = k, a end return vec3(a.x * k, a.y * k, a.z * k) end
function V.set(a, b) a.x, a.y, a.z = b.x, b.y, b.z return a end
function V.lengthSquared(a) return a.x * a.x + a.y * a.y + a.z * a.z end
V.__len = function (a) return math.sqrt(a:lengthSquared()) end
function V.normalize(a) local l = #a a.x, a.y, a.z = a.x / l, a.y / l, a.z / l return a end
quat = {fromAngleAxis = function (a, n) return {a = a, n = n} end}
function V.rotate(v, q)
  local c, s, n = math.cos(q.a), math.sin(q.a), q.n local x, d = math.cross(n, v), math.dot(n, v) * (1 - math.cos(q.a))
  return v:set(v * c + x * s + n * d)
end
function math.saturateN(v) return math.max(0, math.min(1, v)) end
function math.dot(a, b) return a.x * b.x + a.y * b.y + a.z * b.z end
function math.cross(a, b) return vec3(a.y*b.z - a.z*b.y, a.z*b.x - a.x*b.z, a.x*b.y - a.y*b.x) end
function math.applyLag(v, t, lag, dt) return v + (t - v) * (1 - lag ^ (dt * 60)) end
function math.perlin(x) return math.sin(x) * 0.5 end
STRENGTH, LOOK = 1.59, 0
local parameters = {{distance = 3, height = 1.4, pitch = 2}, {distance = 3.9, height = 1.9, pitch = -1}}
ac = {
  INIConfig = {scriptSettings = function () return {mapSection = function (_, _, defaults) return defaults end} end},
  load = function (key) assert(key == 'noctis.chase') return STRENGTH end,
  getCameraParameters = function (i) return parameters[i] end,
  getDesiredLookDirection = function () return LOOK end,
  Camera = {}
}
script = {}
local dt = 1/60
fixtures = {{1.12, 1.98, 4.40}, {1.44, 1.86, 4.70}, {1.75, 2.02, 4.95}}

function fixture(dimensions)
  local roof, width, length = table.unpack(dimensions)
  car = {
    transform = {position = vec3(0, 0.50, 0)}, position = vec3(0, 0.50, 0),
    look = vec3(0, 0, 1), side = vec3(1, 0, 0), up = vec3(0, 1, 0),
    velocity = vec3(), speedMs = 0, speedKmh = 0, gear = 4, gas = 1,
    acceleration = vec3(0, 1, 0), localAngularVelocity = vec3(),
    aabbSize = vec3(width, roof, length), aabbCenter = vec3(0, roof / 2 - 0.5, 0.15),
  }
  script.onCarChanged()
end

BUMP = 0
function step(index, kmh, lateral, longitudinal, yaw, slip, yawRate)
  yaw = yaw or 0
  car.look, car.side = vec3(math.sin(yaw), 0, math.cos(yaw)), vec3(math.cos(yaw), 0, -math.sin(yaw))
  car.speedKmh, car.speedMs = kmh, kmh / 3.6
  slip = slip or 0
  car.velocity = (car.look * math.cos(slip) + car.side * math.sin(slip)) * car.speedMs
  car.acceleration = vec3(lateral or 0, 1, longitudinal or 0)
  car.localAngularVelocity.y = yawRate or 0
  car.transform.position = car.transform.position + car.velocity * dt
  car.position = car.transform.position
  car.wheels = {}
  for i = 0, 3 do
    car.wheels[i] = {
      position = car.position + car.side * (i % 2 == 0 and -0.8 or 0.8)
        + car.look * (i < 2 and 1.5 or -1.5) + vec3(0, -0.17 + BUMP, 0),
      tyreRadius = 0.33, tyreLoadedRadius = 0.33,
    }
  end
  script.update(dt, index)
  local c = ac.Camera
  for _, v in ipairs{c.position.x, c.position.y, c.position.z, c.direction.x, c.direction.y, c.direction.z,
      c.up.x, c.up.y, c.up.z, c.fov} do
    assert(v == v and math.abs(v) < 1e6, 'finite camera pose')
  end
  assert(c.fov > 40 and c.fov < 90, 'unexpected FOV ' .. c.fov)
  return c
end

function drive(index, frames, kmh, lateral, longitudinal)
  for _ = 1, frames do step(index, kmh, lateral, longitudinal) end
end

function cameraOffset()
  local origin = car.position + car.look * car.aabbCenter.z - vec3(0, 0.50, 0)
  local offset = ac.Camera.position - origin
  return vec3(math.dot(offset, car.side), offset.y, -math.dot(offset, car.look))
end

function roadPoint(x, y, z)
  -- z is measured forward from the rear bumper.
  return car.position + car.side * x + vec3(0, y - 0.5, 0)
    + car.look * (car.aabbCenter.z - car.aabbSize.z / 2 + z)
end

function project(point)
  local c = ac.Camera
  local right = math.cross(c.up, c.direction):normalize()
  local up = math.cross(c.direction, right)
  local delta = point - c.position
  local scale = math.dot(delta, c.direction) * math.tan(math.rad(c.fov / 2))
  assert(scale > 0, 'car behind camera')
  return math.dot(delta, right) / (scale * 16/9), math.dot(delta, up) / scale
end

function framing()
  local roof, width, length = car.aabbSize.y, car.aabbSize.x, car.aabbSize.z
  local right, top, bottom = 0, -math.huge, math.huge
  for _, point in ipairs{
    {0.50, 0.20, 0}, {0.50, roof * 0.57, 0}, {0.41, roof, 0.32 * length},
    {0.41, roof, 0.68 * length}, {0.48, 0.21, length}, {0.48, roof * 0.50, length},
    {0.39, 0, 0.20 * length}, {0.39, 0, 0.79 * length},
  } do
    for _, side in ipairs{-1, 1} do
      local x, y = project(roadPoint(side * width * point[1], point[2], point[3]))
      right, top, bottom = math.max(right, math.abs(x)), math.max(top, y), math.min(bottom, y)
    end
  end
  local offset = cameraOffset()
  local bumper = offset.z - length / 2
  local clearance = offset.y - roof
  return {
    distance = bumper, eye = offset.y, pitch = math.deg(math.asin(ac.Camera.direction.y)),
    fov = ac.Camera.fov, width = right, height = (top - bottom) / 2, center = 0.5 - (top + bottom) / 4,
    road = clearance > 0 and offset.y * (bumper + 0.68 * length) / clearance - bumper - length or math.huge,
    top = top,
    horizon = -math.tan(math.asin(ac.Camera.direction.y)) / math.tan(math.rad(ac.Camera.fov / 2)),
  }
end

function bumperInFrame()
  for _, side in ipairs{-1, 1} do
    local x, y = project(roadPoint(side * car.aabbSize.x / 2, 0.20, 0))
    assert(math.abs(x) < 0.94 and y > -0.97 and y < 0.9, 'rear bumper framing: ' .. x .. ', ' .. y)
  end
end
`

const test = `
for _, dimensions in ipairs(fixtures) do
  local roof = dimensions[1]
  for _, speed in ipairs{0, 100, 150, 180, 200, 225, 250, 300} do
    fixture(dimensions)
    drive(1, 360, speed)
    local chase = framing()
    assert(chase.eye > roof and chase.road < 75, 'chase sightline ' .. chase.eye .. ' ' .. chase.road)
    assert(chase.width > 0.20 and chase.width < 0.62, string.format('chase width %.4f at %d km/h for %.2f m', chase.width, speed, roof))
    assert(chase.top < 0.75 and chase.center - chase.height / 2 > 0 and chase.center + chase.height / 2 < 1.02, 'the whole car is in the chase picture')
    drive(2, 360, speed)
    local gap = framing()
    bumperInFrame()
    assert(gap.road < 30 and gap.pitch >= -5 and gap.pitch <= -3, 'gap sightline or pitch')
    assert(gap.eye < 2.4 and gap.eye >= 2.0, 'gap eye height')
    assert(gap.eye <= (roof <= 1.45 and 2.10 or 2.35), 'gap roof height limit')
    assert(gap.distance >= 5.0 and gap.distance <= 5.60 + 1e-8, 'gap bumper distance')
    assert(gap.width >= 0.15 and gap.width <= 0.18, 'gap width')
    assert(chase.width / gap.width >= 1.4,
      string.format('chase/gap width ratio %.3f at %d km/h for %.2f m', chase.width / gap.width, speed, roof))
    assert(gap.center > 0.60 and gap.horizon > 0.05 and gap.horizon < 0.16, 'gap placement')
    assert(gap.height < chase.height * 0.8, 'gap silhouette')
    for _, side in ipairs{-1, 1} do
      for _, z in ipairs{0, dimensions[3], dimensions[3] + 25} do
        for _, laneEdge in ipairs{0.5, 1.5} do
          local x, y = project(roadPoint(side * laneEdge * 3.65, 0, z))
          assert(math.abs(x) < 0.98 and y > -0.98 and y < 0.5, 'both neighbouring lanes in frame')
        end
      end
    end
  end
end

fixture(fixtures[2])
drive(1, 240, 0)
local narrow = ac.Camera.fov
drive(1, 360, 300)
assert(ac.Camera.fov > narrow + 20, 'chase widens with speed')
drive(1, 240, 180)
local cruise = cameraOffset().z
drive(1, 90, 180, 0, 0.8)
assert(cameraOffset().z > cruise + 0.5, 'chase pulls away under power')
drive(1, 240, 180)
drive(1, 60, 180, 0, -1.2)
assert(cameraOffset().z < cruise - 0.15, 'chase closes in under braking: ' .. cruise .. ' to ' .. cameraOffset().z)

for _, dimensions in ipairs(fixtures) do
  fixture(dimensions)
  STRENGTH = 2
  drive(2, 120, 250)
  local rest, pitch, fov = cameraOffset(), ac.Camera.direction.y, ac.Camera.fov
  local lanePeak, yawPeak, brakePeak = 0, 0, 0
  for i = 1, 90 do
    local phase = i / 90 * 2 * math.pi
    local yaw = 0.07 * math.sin(phase / 2)
    step(2, 250, 1.2 * math.sin(phase), 0, yaw, 0.13 * math.sin(phase), 0.15 * math.cos(phase))
    lanePeak = math.max(lanePeak, #(cameraOffset() - rest))
    local deviation = math.atan(math.dot(ac.Camera.direction, car.side), math.dot(ac.Camera.direction, car.look))
    yawPeak = math.max(yawPeak, math.abs(math.deg(deviation)))
    assert(math.abs(ac.Camera.direction.y - pitch) < 1e-9 and ac.Camera.fov == fov and ac.Camera.up.y == 1, 'gap lens and horizon')
    bumperInFrame()
  end
  drive(2, 120, 250)
  for i = 1, 90 do
    step(2, 250 - 1.2 * 9.81 * i / 60 * 3.6, 0, -1.2)
    brakePeak = math.max(brakePeak, #(cameraOffset() - rest))
    assert(math.abs(ac.Camera.direction.y - pitch) < 1e-9 and ac.Camera.fov == fov, 'gap pitch and FOV under braking')
    bumperInFrame()
  end
  assert(lanePeak > 0.03 and lanePeak < 0.20, 'gap peak lane change movement ' .. lanePeak)
  assert(yawPeak < 1.9, 'gap peak yaw ' .. yawPeak)
  assert(brakePeak < 0.001, 'gap peak braking movement ' .. brakePeak)
  print(string.format('GAP %.2f m roof: lane change %.3f m, yaw %.2f degrees, braking %.3f m',
    dimensions[1], lanePeak, yawPeak, brakePeak))
end

-- Travel of the wheels must not shake the chase view, it did in 3.7
fixture(fixtures[2]) drive(1, 240, 150)
local quiet = cameraOffset()
for i = 1, 60 do BUMP = i % 2 * 0.03 step(1, 150) assert(math.abs(cameraOffset().y - quiet.y) < 0.02, 'wheel travel shakes the chase view') end
BUMP = 0

for index = 1, 2 do
  fixture(fixtures[2])
  STRENGTH = 1.59
  step(index, 80)
  local baseline = cameraOffset()
  local baseFov = ac.Camera.fov
  for _, explicit in ipairs{true, false} do
    for _ = 1, 90 do step(index, 250, 1.2, 0.8, 0, 0.18, 0.35) end
    if explicit then car.justJumped = true else car.transform.position = vec3(5000, 20, -3000) end
    step(index, 80)
    assert(#(cameraOffset() - baseline) < 0.012 and math.abs(ac.Camera.fov - baseFov) < 1e-6, 'jump reset')
    car.justJumped = false
  end

  for _ = 1, 90 do step(index, 250, 1.2, 0.8, 0, 0.18, 0.35) end
  STRENGTH = 0
  step(index, 0)
  local fixed, pitch, fov = cameraOffset(), ac.Camera.direction.y, ac.Camera.fov
  for i = 1, 120 do
    if i == 20 then car.gear = car.gear + 1 end
    step(index, 300, 1.2, i < 60 and 0.9 or -1.2, 0.05, 0.18, 0.35)
    assert(#(cameraOffset() - fixed) < 1e-7 and math.abs(ac.Camera.direction.y - pitch) < 1e-9
      and ac.Camera.fov == fov, 'strength 0 fixes each view')
  end
  LOOK = 0.5
  drive(index, 90, 100)
  assert(math.abs(ac.Camera.direction.x) > 0.88, 'manual look remains available')
  LOOK = 0
  drive(index, 120, 100)
  assert(math.abs(ac.Camera.direction.x) < 0.001, 'manual look returns to centre')
end
`

const report = `
for _, dimensions in ipairs(fixtures) do
  for index = 1, 2 do
    for _, speed in ipairs{0, 250, 300} do
      fixture(dimensions)
      drive(index, 480, speed)
      local pose = framing()
      local values = {dimensions[1], dimensions[2], dimensions[3], index, speed, pose.distance,
        pose.eye, pose.pitch, pose.fov, pose.width, pose.height, pose.road}
      for i, v in ipairs(values) do values[i] = string.format('%.8f', v) end
      print(table.concat(values, ','))
    end
  end
end
`
const geometry = process.argv[4] === '--geometry'
const L = lauxlib.luaL_newstate()
lualib.luaL_openlibs(L)
for (const [name, code] of [['mock', mock], ['camera', fs.readFileSync(process.argv[3], 'utf8')], ['test', geometry ? report : test]]) {
  if (lauxlib.luaL_loadbuffer(L, to_luastring(code), null, to_luastring(name)) || lua.lua_pcall(L, 0, 0, 0)) {
    console.error(name + ': ' + lua.lua_tojsstring(L, -1))
    process.exit(1)
  }
}
if (geometry) process.exit(0)

// The app that widens the view from the cockpit: wider with speed, the own field of view comes back, also after a session that ended wide
const app = `
SIM = {firstPersonCameraFOV = 56, cameraMode = 0, focusedCar = 0, rainIntensity = 0}
CAR = {speedKmh = 0, acceleration = {z = 0}, wiperModes = 3, wiperSelectedMode = 0}
STORE = {base = 0, set = 0}
require = function (n) if n == 'head' then return {update = function () end, release = function () end} end return function () end end
ac = {CameraMode = {Cockpit = 0}, getSim = function () return SIM end, getCar = function () return CAR end, storage = function (t) if t.set then return STORE end if t.widen == false then t.widen = true end return t end, log = function (m) error(m) end,
  load = function () return 1 end, setFirstPersonCameraFOV = function (v) assert(v == v and v > 30 and v < 90, 'fov ' .. v) SIM.firstPersonCameraFOV = v end, onRelease = function (f) RELEASE = f end, setWiperMode = function () end}
script = {}
ui = {}
`
const drive = `
function run(seconds) for i = 1, seconds * 60 do script.update(1 / 60) end return SIM.firstPersonCameraFOV end
assert(run(1) == 56, 'still')
CAR.speedKmh = 60 local cruise = run(4) CAR.acceleration.z = 0.5 local pushed = run(0.5) assert(pushed > cruise + 1.8, 'felt at once ' .. pushed - cruise)
CAR.acceleration.z = 0 assert(math.abs(run(5) - cruise) < 0.1, 'eases off')
CAR.speedKmh = 300 local wide = run(4) assert(wide > 60 and wide < 63, 'wider when fast ' .. wide)
SIM.firstPersonCameraFOV = wide + 2 run(1) CAR.speedKmh = 0 assert(math.abs(run(4) - 58) < 1e-6, 'a change by hand stays ' .. SIM.firstPersonCameraFOV)
CAR.speedKmh = 300 run(4) SIM.cameraMode = 2 assert(math.abs(run(4) - 58) < 1e-6, 'outside views keep the own one')
SIM.cameraMode = 0 run(4) RELEASE() assert(math.abs(SIM.firstPersonCameraFOV - 58) < 1e-6, 'given back on release')
`
const afterCrash = `
SIM.firstPersonCameraFOV, STORE.base, STORE.set = 66, 56, 66
`
for (const steps of [['', drive], [afterCrash, "CAR.speedKmh = 0 for i = 1, 300 do script.update(1 / 60) end assert(math.abs(SIM.firstPersonCameraFOV - 56) < 1e-6, 'left over width is undone ' .. SIM.firstPersonCameraFOV)"]]) {
  const A = lauxlib.luaL_newstate(); lualib.luaL_openlibs(A)
  for (const [name, code] of [['mock', app + steps[0]], ['app', fs.readFileSync(process.argv[4], 'utf8')], ['test', steps[1]]])
    if (lauxlib.luaL_loadbuffer(A, to_luastring(code), null, to_luastring(name)) || lua.lua_pcall(A, 0, 0, 0)) { console.error(name + ': ' + lua.lua_tojsstring(A, -1)); process.exit(1) }
}
