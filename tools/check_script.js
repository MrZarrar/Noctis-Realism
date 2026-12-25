// Parses the Lua files, then runs Noctis_Realism.lua and scene_pass.lua in a real Lua VM with mocked CSP and Pure through day, dusk,
// night and rain. Also repeats the colour maths of scene.fx on neutral tones to prove that brightness order is kept.
// Usage: node tools/check_script.js <folder with node_modules/fengari and luaparse>
const path = require('path'), fs = require('fs')
const modules = path.join(process.argv[2], 'node_modules')
const { lua, lauxlib, lualib, to_luastring } = require(path.join(modules, 'fengari'))
const parser = require(path.join(modules, 'luaparse'))
const root = path.join(__dirname, '..', 'mod/system/cfg/ppfilters/purelcs_scripts')
const main = fs.readFileSync(path.join(root, 'Noctis_Realism.lua'), 'utf8')
const pass = fs.readFileSync(path.join(root, 'noctis/scene_pass.lua'), 'utf8')
for (const code of [main, pass]) parser.parse(code, { luaVersion: 'LuaJIT' })

const mock = `
function math.clampN(v, a, b) return math.max(a, math.min(b, v)) end
function math.saturateN(v) return math.clampN(v, 0, 1) end
function math.lerp(a, b, t) return a + (b - a) * t end
function math.lerpInvSat(v, a, b) return math.saturateN((v - a) / (b - a)) end
local function vec(...)
  local v = {x = 0, y = 0, z = 0, w = 0}
  v.set = function (s, x, y, z, w) for k, c in pairs{x = x, y = y, z = z, w = w} do assert(c == c and math.abs(c) < 1e9, 'bad value in ' .. k) s[k] = c end end
  v:set(...)
  return v
end
vec2, vec3, vec4 = vec, vec, vec
mat4x4 = function () return {set = function () end, mul = function (s) return s end} end
rgb = function () return {set = function (s, r, g, b) assert(r >= 0 and r == r) s.r = r return s end} end
world = {y = 0.7, overcast = 0, fog = 0, rain = 0, wet = 0, exposure = 0.03, native = true, engine = 2}
SKY = {ScatteredClouds = {sections = {1, 2, 3}}, Clear = {sections = {9}}, Squalls = {sections = {{sunangle = -10}, 2}}, Rain = {sections = {8}}}
function table.clear(t) for k in pairs(t) do t[k] = nil end end
function PURE__2DCLOUDS_get_weather(n) return SKY[n] end
function PURE__2DCLOUDS_duplicate_weather(a, b) for i, v in ipairs(SKY[a].sections) do SKY[b].sections[i] = v end end
UI, CONFIG, CALLS, STRINGS = {}, {}, {}, {}
local function getter(k) return function () return world[k] or 0 end end
local function slider(name, value, min, max) assert(UI[name] == nil, 'duplicate ' .. name) assert(value >= min and value <= max, name) UI[name] = value end
pure = {
  script = {getFolder = function () return 'X:\\\\scripts' end, setVersion = function () end, setAuthor = function () end, resetSettingsWithNewVersion = function () end,
    tools = {handleExposure = function () CALLS.exposure = true end},
    ui = {addPage = function () end, addText = function () end, addSeparator = function () end, addStateString = function (n, v) STRINGS[n] = v end,
      setString = function (n, v) assert(STRINGS[n]) STRINGS[n] = v end, addSliderFloat = slider, addCheckbox = function (n, v) UI[n] = v end, addSliderInteger = slider, addRadioButtons = function (n, v) UI[n] = v end, setValue = function (n, v) assert(UI[n] ~= nil) UI[n] = v end,
      getValue = function (n) assert(UI[n] ~= nil, 'no setting ' .. n) return UI[n] end}},
  system = {isHDR = function () return false end, isVR = function () return false end},
  stellar = {getSunDirection = function () return {x = 0, y = world.y, z = 0.5} end, getMoonDirection = function () return {x = 0, y = 0.5, z = 0.5} end},
  exposure = {getValue = getter 'exposure'},
  mod = {twilight = function (v) return math.lerp(v, 1, math.lerpInvSat(world.y, -0.15, 0.15)) end},
  world = {getOvercast = getter 'overcast', getFog = getter 'fog', getRainFX_Intensity = getter 'rain', getRainFX_Wetness = getter 'wet', getRainFX_Water = getter 'water',
    getMist = getter 'mist', getSmog = getter 'smog', getHumidity = getter 'humidity', getCloudShadow = getter 'shadow'},
  config = {set = function (k, v, r) assert(v == v and v >= 0 and v < 20 and r == true, k) CONFIG[k] = v end},
  pp = {set = function (k, v) CONFIG[k] = v end, useInternalVirtualMirrorShader = function (b) CALLS.mirror = b end,
    spice = {addHDRFilter = function (name, file) CALLS.filter = file end}},
}

local function record(name) return function (...) CALLS[name] = {...} for _, v in ipairs{...} do assert(type(v) == 'table' or v == v and v >= 0, name) end end end
WHEEL = {position = vec(1, 0.3, 9), tyreRadius = 0.33}
CAR = {wheels = {[0] = WHEEL, WHEEL, WHEEL, WHEEL}, index = 0, isActive = true, distanceToCamera = 9, position = vec(1, 0, 9), up = vec(0, 1, 0), look = vec(0, 0, 1), side = vec(1, 0, 0), driverEyesPosition = vec(0.4, 1.1, 0), angularVelocity = vec(0, 0.3, 0), speedMs = 30, speedKmh = 108, acceleration = vec(0, 0, 0.3), velocity = vec(0, 0, 30), aabbCenter = vec(0, 0.6, 0), aabbSize = vec(1.9, 1.2, 4.5)}
ac = {getSim = function () return {carsCount = 12, focusedCar = 0, dt = 0.016, timeHours = world.hours or 18} end, getCar = function () return CAR end, store = function (k, v) assert((k == 'noctis.chase' or k == 'noctis.cockpit') and type(v) == 'number') end, getMoonFraction = function () return 0.6 end, storage = function (t) STORED = STORED or t return STORED end, getConditionsSet = function () return {currentType = 15, upcomingType = 15, transition = 0} end, getConditionsSetTo = function (w) w.currentType = world.weather or 15 w.upcomingType = w.currentType end, getCarID = function () return 'nohesi_traffic_audi_a6' end, log = function (t) assert(not t:find('no map'), t) end, findNodes = function () return {} end, GeometryShot = function () CALLS.roof = 0 return {setShadersType = NOP, setOrthogonalParams = NOP, setClippingPlanes = NOP, setGrass = NOP, setSky = NOP, setParticles = NOP, update = function () CALLS.roof = CALLS.roof + 1 end, viewMatrix = mat4x4, projectionMatrix = mat4x4, depth = NOP} end, FolderID = {}, getFolder = function () return 'X:' end, getPpTonemapGamma = function () return 1.4 end, CSPModuleID = {WeatherFX = 1}, INIConfig = {cspModule = function () return {get = function () return world.engine end} end},
  isInteriorView = function () return false end, isNativeVolumetricSunAvailable = function () return world.native end, isNativeVolumetricLightsAvailable = function () return world.native end,
  setVolumetricMedium = record 'medium', setVolumetricMediumOffset = record 'offset', setVolumetricSun = record 'sun', setVolumetricLights = record 'lights',
  setWeatherBouncedLightMultiplier = function (c) CALLS.spill = c.r end, setFogBlurMult = record 'fogBlur', setHeatShimmerMult = record 'shimmer',
  getCameraUpTo = function (v) v:set(0, 1, 0) end, getCameraSideTo = function (v) v:set(1, 0, 0) end, getCameraForwardTo = function (v) v:set(0, 0, 1) end,
  getCameraPositionTo = function (v) v:set(-5000, 10, 9000) end}
function NOP() end
local fmt = setmetatable({}, {__index = function () return {Float = 1} end})
render = {TextureFormat = fmt, AntialiasingMode = {None = 0}, BlendMode = {AlphaBlend = 1}, DepthMode = {ReadOnly = 1}, ShadersType = {}, on = function (e, f) MIRROR = f end, fullscreenPass = function (p) assert(p.values.gScale > 0 and p.textures.txDuskGold:find('.dds', 1, true)) CALLS.mirrorSky = true end}
rgbm = function () return {} end
ui = {ExtraCanvas = function () return {updateWithShader = function (_, p) assert(p.shader:find('X:', 1, true) == 1 or p.values.gNear) return COMPILED end, clear = function () end, encode = function () return 'data' end, dispose = function () end, gaussianBlurFrom = function (_, _, k) assert(({[7] = 1, [15] = 1, [23] = 1, [35] = 1, [63] = 1})[k]) end} end}
SAVED = {}
io = {fileExists = function () return HASBASE end, createDir = function () end, save = function (n) SAVED[#SAVED + 1] = n end}
JSON = {stringify = function () return '' end}
dofile = function () pureLCS__init = function () CALLS.base = true end pureLCS__set = function () end pureLCS__update = function () CALLS.update = true end end
SPICE_HDR__addFilter = function (_, draw, init, update) DRAW, UPDATE = draw, update init() end
`
const test = `
init_pure_script() set_pure_script()
assert(CALLS.filter == 'X:\\\\scripts\\\\noctis\\\\scene_pass.lua', CALLS.filter)
assert(HASBASE and CALLS.base or CALLS.exposure, 'exposure is always handled')
LOG = {}
function check(name, w)
  for k, v in pairs(w) do world[k] = v end
  update_pure_script(0.016)
  local s = NoctisScene
  for _, k in ipairs{'white', 'low', 'high'} do
    assert(math.abs(0.2126 * s[k].x + 0.7152 * s[k].y + 0.0722 * s[k].z - 1) < 1e-6, name .. ': ' .. k .. ' keeps exposure')
  end
  LOG[#LOG + 1] = string.format('      %-10s scale %.4f sheen %.2f contrast %.3f colour %.2f land %.2f  sun %.2f lights %.2f fog blur %.2f', name, s.scale, s.sheen,
    s.tone.x, s.tone.z, s.land.x, CALLS.sun and CALLS.sun[1] or -1, CALLS.lights and CALLS.lights[1] or -1, CALLS.fogBlur and CALLS.fogBlur[1] or -1)
  TONES = {s.tone.x, s.tone.y, s.tone.w, s.low.w, s.high.w}
end
check('day', {y = 0.7}) assert(CALLS.spill < 0.02 and NoctisScene.sheen < 0.05 and not CALLS.mirror and NoctisScene.wet.x == 0, 'dry by day')
assert(#SKY.Clear.sections == 3 and #SKY.Rain.sections == 2, 'skies have clouds')
check('overcast', {overcast = 1, shadow = 1}) assert(CALLS.sun[1] == 0, 'no shafts under clouds')
check('sunset', {y = 0.05, overcast = 0, shadow = 0, exposure = 0.08})
check('night', {y = -0.5, exposure = 0.3}) assert(NoctisScene.wet.x == 0 and NoctisScene.sheen > 0.05 and NoctisScene.sheen < 0.5 and CALLS.sun[1] == 0)
check('wet night', {rain = 0.6, wet = 1}) assert(NoctisScene.sheen < 0.6 and CALLS.fogBlur[1] < 0.01)
assert(NoctisScene.wet.x < 0.05, 'soaks slowly')
for i = 1, 40 do update_pure_script(1) end assert(NoctisScene.wet.x > 0.7, 'wet in rain')
world.rain, world.wet = 0, 0 for i = 1, 60 do update_pure_script(1) end assert(NoctisScene.wet.x > 0.4, 'still wet a minute later')
for i = 1, 240 do update_pure_script(1) end assert(NoctisScene.wet.x == 0, 'dries')
UI['Noctis look'] = 0 check('off', {}) assert(not NoctisScene.active and CONFIG['cloudsRM.contrast'] == 1, 'off means plain Pure')
UI['Noctis look'] = 1 world.native = false check('no native', {}) assert(CONFIG['pp.godrays'] == 1)
world.native = true check('night', {rain = 0, wet = 0})
for i = 1, 250 do update_pure_script(0.1) end assert(STORED.hue == -1, 'nothing kept before a change')
UI['Ambient colour'] = 0.08 update_pure_script(0.1) update_pure_script(0.1) assert(STORED.hue == 0.08 and STORED.light == UI['Ambient light'], 'light kept for the car')
`
const testPass = `
local size, params = {x = 2560, y = 1440}, {cameraNearPlane = 0.1, cameraFarPlane = 20000, cameraVerticalFOVRad = 0.9}
assert(UPDATE() == true)
COMPILED = false assert(DRAW(params, 0.3, true, true, size, 'in') == 'in', 'Pure picture while compiling')
COMPILED = true assert(DRAW(params, 0.3, true, true, size, 'in') ~= 'in', 'own picture after')
UI['Capture frame for tuning'] = true update_pure_script(0.016) assert(NoctisScene.capture, 'capture asked')
DRAW(params, 0.3, true, true, size, 'in') assert(#SAVED == 2 and not NoctisScene.capture, 'one frame saved')
assert(DRAW(params, 0.3, false, true, size, 'in') == 'in', 'secondary views are left alone')
`
function run(hasBase) {
  const L = lauxlib.luaL_newstate()
  lualib.luaL_openlibs(L)
  for (const [name, code] of [['mock', mock + `HASBASE = ${hasBase}`], ['Noctis_Realism', main], ['test', test], ['scene_pass', pass], ['pass test', testPass]]) {
    if (lauxlib.luaL_loadbuffer(L, to_luastring(code), null, to_luastring(name)) || lua.lua_pcall(L, 0, 0, 0)) {
      console.error(name + ': ' + lua.lua_tojsstring(L, -1)); process.exit(1)
    }
  }
  lua.lua_getglobal(L, to_luastring('LOG'))
  for (let i = 1; hasBase && i <= lua.lua_rawlen(L, -1); ++i) { lua.lua_rawgeti(L, -1, i); console.log(lua.lua_tojsstring(L, -1)); lua.lua_pop(L, 1) }
}
run(true); run(false)

// Tones of scene.fx for grey input: mood, contrast, cabin light and shoulder have to keep the order of brightness
for (const contrast of [0.8, 1, 1.25, 1.6, 1.9]) for (const cabin of [0, 0.7, 2.8]) for (const pivot of [0.18, 0.3]) for (const stops of [0, -1.6]) {
  let last = 0
  for (let ev = -16; ev < 12; ev += 1 / 16) {
    let v = 0.18 * 2 ** (ev * 0.61 + stops)
    v *= (Math.min(Math.max(v, 0.04), 1.5) / pivot) ** (contrast - 1)
    v *= 1 + cabin * 0.012 / (0.012 + v)
    if (v > 0.45) v = 0.1 * v + 0.9 * (1.03 - 0.58 * Math.exp((0.45 - v) / 0.58))
    if (!(v > last)) { console.error(`tones out of order: contrast ${contrast} cabin ${cabin} ev ${ev}`); process.exit(1) }
    last = v
  }
}
