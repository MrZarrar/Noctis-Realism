// Drives the chase camera with made up cars: it has to pull back when accelerating, close in when braking, open up with speed, stay
// finite when the car jumps to another place, and be a fixed camera at strength 0.
// Usage: node tools/check_camera.js <folder with node_modules/fengari> <camera.lua>
const path = require('path'), fs = require('fs')
const { lua, lauxlib, lualib, to_luastring } = require(path.join(process.argv[2], 'node_modules', 'fengari'))
const mock = `
local V = {}
V.__index = function (a, k) return V[k] end
function vec3(x, y, z) return setmetatable({x = x or 0, y = y or 0, z = z or 0}, V) end
V.__add = function (a, b) return vec3(a.x + b.x, a.y + b.y, a.z + b.z) end
V.__sub = function (a, b) return vec3(a.x - b.x, a.y - b.y, a.z - b.z) end
V.__mul = function (a, k) if type(a) == 'number' then a, k = k, a end return vec3(a.x * k, a.y * k, a.z * k) end
V.__len = function (a) return math.sqrt(a.x * a.x + a.y * a.y + a.z * a.z) end
function V.set(a, b) a.x, a.y, a.z = b.x, b.y, b.z return a end
function V.lengthSquared(a) return a.x * a.x + a.y * a.y + a.z * a.z end
function V.normalize(a) local l = #a a.x, a.y, a.z = a.x / l, a.y / l, a.z / l return a end
function V.rotate(a, q) return a end
quat = {fromAngleAxis = function (a) assert(a == a and math.abs(a) < 1, 'pitch ' .. a) return a end}
function math.saturateN(v) return math.max(0, math.min(1, v)) end
function math.dot(a, b) return a.x * b.x + a.y * b.y + a.z * b.z end
function math.applyLag(v, t, lag, dt) local k = (1 - lag) ^ 1 k = 1 - (1 - k) ^ (dt * 60) return v + (t - v) * k end
function math.perlin(x) assert(type(x) == 'number') return math.sin(x) * 0.5 end
STRENGTH, LOOK = 1, 0
ac = {INIConfig = {scriptSettings = function () return {mapSection = function (_, _, d) return d end} end}, load = function () return STRENGTH end,
  getCameraParameters = function () return {distance = 4, height = 1.5, pitch = 0} end, getDesiredLookDirection = function () return LOOK end, Camera = {}}
script = {}
car = {transform = {position = vec3()}, look = vec3(0, 0, 1), side = vec3(1, 0, 0), up = vec3(0, 1, 0), velocity = vec3(), speedKmh = 0, speedMs = 0, gear = 1, gas = 1,
  acceleration = vec3(0, 1, 0), localAngularVelocity = vec3()}
`
const test = `
function drive(seconds, kmh, g, x)
  car.speedKmh, car.speedMs, car.velocity = kmh, kmh / 3.6, vec3(0, 0, kmh / 3.6)
  car.acceleration = vec3(x or 0, 1, g or 0)
  for i = 1, seconds * 60 do
    car.transform.position = car.transform.position + car.velocity * (1 / 60)
    script.update(1 / 60, 1)
    local c = ac.Camera
    for _, v in ipairs{c.position.x, c.position.y, c.position.z, c.direction.x, c.direction.y, c.direction.z, c.fov} do assert(v == v and math.abs(v) < 1e6, 'not a number') end
    assert(c.fov > 40 and c.fov < 90, 'fov ' .. c.fov)
  end
  return #(ac.Camera.position - car.transform.position), ac.Camera.fov
end
local still, narrow = drive(3, 0)
local cruise = drive(4, 100) local pulled = drive(1.5, 100, 0.8) drive(4, 100) local braked = drive(1, 100, -1.2)
assert(pulled > cruise + 0.4, 'pulls away ' .. pulled .. ' ' .. cruise) assert(braked < cruise - 0.3, 'closes in ' .. braked .. ' ' .. cruise)
local _, wide = drive(6, 300) assert(wide > narrow + 12, 'opens up ' .. wide)
car.gear = 5 local a = drive(0.1, 200) assert(a > 3, 'never inside of the car')
car.transform.position = vec3(5000, 10, -3000) local far = drive(1 / 60, 200) assert(far < 9, 'follows a jump ' .. far)
LOOK = 1 drive(1, 50) LOOK = 0
drive(6, 0) local at = ac.Camera.position - car.transform.position
assert(math.abs(at.z + 5.6) < 0.02 and math.abs(at.y - 1.2) < 0.02 and math.abs(ac.Camera.fov - 60) < 0.05, 'stands where the game puts it ' .. at.z .. ' ' .. at.y)
car.aabbSize = vec3(2, 1.8, 4.9) drive(3, 0) assert(math.abs(ac.Camera.position.y - car.transform.position.y - 1.2) < 0.02, 'also on a tall car')
car.aabbSize = nil
STRENGTH = 0 local d1, f1 = drive(6, 80) local d2, f2 = drive(2, 280, 1) assert(math.abs(d1 - d2) < 0.02 and f1 == 60 and f2 == 60, 'fixed at 0: ' .. d1 .. ' ' .. d2 .. ' ' .. f2)
`
const L = lauxlib.luaL_newstate(); lualib.luaL_openlibs(L)
for (const [name, code] of [['mock', mock], ['camera', fs.readFileSync(process.argv[3], 'utf8')], ['test', test]])
  if (lauxlib.luaL_loadbuffer(L, to_luastring(code), null, to_luastring(name)) || lua.lua_pcall(L, 0, 0, 0)) { console.error(name + ': ' + lua.lua_tojsstring(L, -1)); process.exit(1) }

// The app that widens the view from the cockpit: wider with speed, the own field of view comes back, also after a session that ended wide
const app = `
SIM = {firstPersonCameraFOV = 56, cameraMode = 0, focusedCar = 0, rainIntensity = 0}
CAR = {speedKmh = 0, acceleration = {z = 0}, wiperModes = 3, wiperSelectedMode = 0}
STORE = {base = 0, wide = false}
require = function (n) if n == 'head' then return {update = function () end, release = function () end} end return function () end end
ui = {KeyIndex = {P = 80}} ac = {CameraMode = {Cockpit = 0, Drivable = 2}, DrivableCamera = {Dash = 4}, ControlButton = function () return {onPressed = function () end} end, getSim = function () return SIM end, getCar = function () return CAR end, storage = function (t) if t.base then return STORE end if t.widen == false then t.widen = true end return t end, log = function (m) error(m) end,
  load = function () return 1 end, setFirstPersonCameraFOV = function (v) assert(v == v and v > 30 and v < 90, 'fov ' .. v) SIM.firstPersonCameraFOV = v end, onRelease = function (f) RELEASE = f end, setWiperMode = function () end}
script = {}
ui = {KeyIndex = {P = 80}}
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
SIM.firstPersonCameraFOV, STORE.base, STORE.wide = 66, 56, true
`
for (const steps of [['', drive], [afterCrash, "CAR.speedKmh = 0 for i = 1, 300 do script.update(1 / 60) end assert(math.abs(SIM.firstPersonCameraFOV - 56) < 1e-6, 'left over width is undone ' .. SIM.firstPersonCameraFOV)"]]) {
  const A = lauxlib.luaL_newstate(); lualib.luaL_openlibs(A)
  for (const [name, code] of [['mock', app + steps[0]], ['app', fs.readFileSync(process.argv[4], 'utf8')], ['test', steps[1]]])
    if (lauxlib.luaL_loadbuffer(A, to_luastring(code), null, to_luastring(name)) || lua.lua_pcall(A, 0, 0, 0)) { console.error(name + ': ' + lua.lua_tojsstring(A, -1)); process.exit(1) }
}
