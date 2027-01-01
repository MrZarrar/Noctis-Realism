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
const traffic = fs.readFileSync(path.join(root, 'noctis/traffic.lua'), 'utf8')
const paint = fs.readFileSync(path.join(root, 'noctis/paint.lua'), 'utf8')
const recorder = fs.readFileSync(path.join(root, 'noctis/recorder.lua'), 'utf8')
const probe = fs.readFileSync(path.join(__dirname, 'traffic_probe/traffic_probe.lua'), 'utf8')
for (const code of [main, pass, traffic, paint, recorder, probe]) parser.parse(code, { luaVersion: 'LuaJIT' })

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
ac = {getCar = function () return CAR end, store = function (k, v) assert((k == 'noctis.chase' or k == 'noctis.cockpit' or k == 'noctis.head' or k == 'noctis.shake' or k == 'noctis.cabin' or k == 'noctis.sky' or k == 'noctis.lift' or k:find('^noctis%.phone')) and type(v) == 'number') end, getMoonFraction = function () return 0.6 end, storage = function (t) STORED = STORED or t return STORED end, getConditionsSet = function () return {currentType = 15, upcomingType = 15, transition = 0} end, getConditionsSetTo = function (w) w.currentType = world.weather or 15 w.upcomingType = w.currentType end, getCarID = function () return 'nohesi_traffic_audi_a6' end, log = function (t) assert(not t:find('no map'), t) end, findNodes = function () return {} end, GeometryShot = function () CALLS.roof = 0 return {setShadersType = NOP, setOrthogonalParams = NOP, setClippingPlanes = NOP, setGrass = NOP, setSky = NOP, setParticles = NOP, update = function () CALLS.roof = CALLS.roof + 1 end, viewMatrix = mat4x4, projectionMatrix = mat4x4, depth = function () return 'depth' end} end, FolderID = {}, getFolder = function () return 'X:' end, getPpTonemapGamma = function () return 1.4 end, CSPModuleID = {WeatherFX = 1}, INIConfig = {cspModule = function () return {get = function () return world.engine end} end},
  isInteriorView = function () return false end, isNativeVolumetricSunAvailable = function () return world.native end, isNativeVolumetricLightsAvailable = function () return world.native end,
  setVolumetricMedium = record 'medium', setVolumetricMediumOffset = record 'offset', setVolumetricSun = record 'sun', setVolumetricLights = record 'lights',
  setFogBlurMult = record 'fogBlur', setHeatShimmerMult = record 'shimmer',
  getCameraUpTo = function (v) v:set(0, 1, 0) end, getCameraSideTo = function (v) v:set(1, 0, 0) end, getCameraForwardTo = function (v) v:set(0, 0, 1) end,
  getCameraPositionTo = function (v) v:set(-5000, 10, 9000) end}
function NOP() end
local sim = {carsCount = 1, focusedCar = 0, dt = 0.016, frame = 0, timeHours = 18}
ac.getPerformanceCPUAndGPUTime = function () return world.cpu or 5, world.gpu or 13 end
sim.cameraMode, sim.driveableCameraMode, sim.carCameraIndex = 2, 1, 3
sim.fps = 60
ac.getSim = function () sim.timeHours = world.hours or 18 return sim end
ac.onCarJumped = function (i, f) assert(i == -1) JUMP = f end
ac.onRelease = function (f) RELEASE = f end
ac.isVisibleInMainCamera = function (p, r) return p.x < 20 or r >= 45 end
ac.ObjectClass = {NodeBoundingSphere = 4}
os.preciseClock = function () return (OFFSET or 0) + sim.frame * sim.dt end
ac.getCameraPositionTo = function (v) v:set(0, 1, 0) end
PASSES, DRAWS, TARGETS, ALLOCATIONS = {}, {}, {}, 0

local fmt = setmetatable({}, {__index = function () return {Float = 1} end})
render = {TextureFormat = fmt, AntialiasingMode = {None = 0}, ShadersType = {}, on = function (event) assert(not event:find('^mirror%.'), 'mirror targets are owned by CSP') end}
rgbm = function () return {} end
ui = {ExtraCanvas = function (size)
  ALLOCATIONS = ALLOCATIONS + 1
  return {size = size, updateWithShader = function (target, p) assert(p.shader:find('X:', 1, true) == 1 or p.values.gNear) local name = p.shader:match('([%w_]+%.fx)$')
    if name then
      for k, resource in pairs(p.textures) do assert(resource ~= target, name .. ' reads its output ' .. k) end
      TARGETS[name] = target
      if name == 'scene.fx' or name == 'wet.fx' or name == 'spray.fx' then assert(p.values.gBudget == NoctisScene.budget) end
      if name == 'car_mask.fx' then assert(p.textures.txSurface and p.values.gTexel and p.values.gView and p.values.gUp and p.values.gWet) end
      PASSES[name], DRAWS[name] = p, (DRAWS[name] or 0) + 1
      if name == 'scene.fx' or name == 'spray.fx' or name == 'car_mask.fx' then
        assert(p.values.gCarCount and p.values.gTrailCount)
        for i = 0, 15 do for _, a in ipairs{'A','B','C','E'} do assert(p.values['gCar' .. a .. i]) end end
        if name == 'scene.fx' then
          for _, k in ipairs{'txCarMask','txWet','txWetSoft','txStar','txBounce','txWhite','txRoof.1'} do assert(p.textures[k], k) end
        end
      elseif name == 'white.fx' then
        assert(p.textures['txDepth.1'] and p.values.gSun and p.values.gView)
      end
    end
    return COMPILED and name ~= FAIL end, clear = function () end, encode = function () return 'data' end, dispose = function () end, gaussianBlurFrom = function (target, source, k)
    assert(target ~= source and target.size.x == source.size.x and target.size.y == source.size.y)
    assert(({[7] = 1, [15] = 1, [23] = 1, [35] = 1, [63] = 1})[k]) end} end}
SAVED = {}
io = {fileExists = function () return HASBASE end, createDir = function () end, save = function (n, data) SAVED[#SAVED + 1] = n REPORT = data return true end}
JSON = {stringify = function () return '' end}
local framePath = 'X:\\\\noctis_realism\\\\frames.txt'
FRAME_READS, FRAME_WRITES = 0, 0
local exists, save = io.fileExists, io.save
function io.fileExists(file)
  if file ~= framePath then return exists(file) end
  FRAME_READS = FRAME_READS + 1
  return FRAME_LOG ~= nil
end
function io.fileSize(file) assert(file == framePath) return #FRAME_LOG end
function io.load(file) assert(file == framePath) return FRAME_LOG end
function io.save(file, data, ensure)
  if file ~= framePath then return save(file, data) end
  assert(ensure == true and #data < 32768)
  FRAME_WRITES = FRAME_WRITES + 1
  if FAIL_SAVE then return false end
  FRAME_LOG = data
  return true
end
dofile = function (file)
  if file:find('paint.lua', 1, true) then return PAINT() end
  if file:find('traffic.lua', 1, true) then return TRAFFIC() end
  if file:find('recorder.lua', 1, true) then return RECORDER() end
  pureLCS__init = function () CALLS.base = true end
  pureLCS__set = function () end
  pureLCS__update = function () CALLS.update = true end
end
SPICE_HDR__addFilter = function (_, draw, init, update) DRAW, UPDATE = draw, update init() end
`
// One-based scene references with independent native object identity.
const graph = `
local R = {}
R.__index = R
local function ref(...) return setmetatable({...}, R) end
function R:append(b) for _, v in ipairs(b) do self[#self+1] = v end return self end
function R:subtract(b)
  for i=#self,1,-1 do if b:countIntersection(ref(self[i])) > 0 then table.remove(self,i) end end
end
function R:countIntersection(b)
  for _, v in ipairs(self) do for _, w in ipairs(b) do if v == w then return 1 end end end
  return 0
end
function R:getChildren() return self[1] and self[1].children or ref() end
function R:getChildrenCount() return #self:getChildren() end
function R:at(i) return ref(self[i]) end
function R:getChild(i) return self:getChildren():at(i) end
function R:contains(b)
  for _, node in ipairs(self) do
    if node.children:countIntersection(b) > 0 or node.children:contains(b) then return true end
  end
  return false
end
function R:name(i) return self[i or 1] and self[i or 1].name or '' end
function R:class() return self[1].class end
function R:isActive() return self[1].active end
function R:isVisible(i) return self[i or 1].class == 15 and self[i or 1].active end
function R:materialName(i) return self[i or 1].material or 'paint' end
function R:shaderName(i) return self[i].shader or 'ksPerPixelMultiMap' end
function R:isTransparent(i) return self[i].transparent end
function R:getTextureSlotFilename(i, slot) if slot == 'txDetail' then return self[i].detail end end
function R:getMaterialPropertyValue(i, key) return self[i].props and self[i].props[key] end
function R:filterMeshes(filter)
  local result = ref()
  for i,v in ipairs(self) do
    if 'material:' .. self:materialName(i) == filter then result:append(ref(v)) end
  end
  return result
end
function R:getMaterialsCount()
  for i=2,#self do if self[i].props ~= self[1].props then return 2 end end
  return 1
end
function R:ensureUniqueMaterials()
  local t = {}
  for k,v in pairs(self[1].props) do t[k] = v end
  for _,v in ipairs(self) do v.props, v.unique = t, true end
end
function R:setMaterialProperty(k,v)
  assert(self[1].unique and type(self[1].props[k]) == 'number')
  self[1].props[k], WRITES = v, WRITES + 1
end
function R:boundingSphere(i) if self[i].class == 15 then return vec3(), 2.4 end end
function R:findByClass(id)
  local out = ref()
  for _, v in ipairs(self:getChildren()) do
    if v.class == id then out:append(ref(v)) end
    out:append(ref(v):findByClass(id))
  end
  return out
end
function R:findNodes() return ref() end
function R:findMeshes(filter)
  if filter ~= '?' then
    assert(filter:find('material:?Paint?',1,true) and filter:find('texture:metal_detail.dds',1,true))
    QUERIES = (QUERIES or 0) + 1
  end
  return self:findByClass(15)
end
function R:getWorldTransformationRaw() return self[1] and self[1].matrix end
function R:getParent() return ref({matrix = self[1].matrix, children = ref()}) end
function R:getLocalAABB(transform)
  assert(not transform, 'turns parts the wrong way')
  assert(LAST_MEASURE ~= ac.getSim().frame, 'one model per frame')
  LAST_MEASURE, MEASURED = ac.getSim().frame, (MEASURED or 0) + 1
  return vec3(-1, 0, -2), vec3(1, 1.6, 2), 1
end
local function node(name, class, z, ...)
  local matrix = {position = vec3(0,0,z), side = vec3(1,0,0), up = vec3(0,1,0), look = vec3(0,0,1)}
  function matrix:inverse() return self end
  function matrix:transformPoint(v) return v end
  function matrix:mul() return self end
  function matrix:transformPointTo(p,v) p:set(self.position.x+v.x,v.y,self.position.z+v.z) end
  return {name=name, class=class, active=true, matrix=matrix, children=ref(...)}
end
local function body(name,z) return node(name,1,z,node('paint',15,0)) end
FULL, LOD, GENERIC = body('nohesi_traffic_probe',4), body('nohesi_traffic_probe_lod_d',4.1), body('anonymous',25)
local player = node('PrivateDriver',1,0,node('traffic',4,0,body('traffic',32)))
local cars = node('cars',1,0,player,node('traffic',4,0,FULL),node('traffic',4,0,LOD))
local dynamic = node('dynamic',1,0,GENERIC,body('example.net',12))
function denseTraffic()
  cars.children, dynamic.children = ref(player), ref()
  for i = 1, 155 do
    local vehicle = body('nohesi_traffic_probe_' .. i, 2 + i * 5)
    cars.children:append(ref(node('traffic', 4, 0, vehicle)))
  end
end
ac.emptySceneReference = ref
OTHER = body('other', 14)
ac.findNodes = function (filter)
  if filter == 'carRoot:0' then return ref(player) end
  if filter == 'carRoot:1' then return ref(OTHER) end
  if filter == 'carsRoot:yes' then return ref(cars) end
  if filter == 'dynamicRoot:yes' then return ref(dynamic) end
  return ref()
end
`
const test = `
init_pure_script() set_pure_script()
assert(UI.Style == 1, 'Clean is the default') UI.Style = 2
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
check('day', {y = 0.7}) assert(NoctisScene.sheen < 0.05 and not CALLS.mirror and NoctisScene.wet.x == 0, 'dry by day')
assert(UI['Hold 60 FPS'] == 1 and NoctisScene.budget.w == 1 and CONFIG['light.ambient_radiosity.level'] == 0.9)
assert(#SKY.Clear.sections == 3 and #SKY.Rain.sections == 2, 'skies have clouds')
check('overcast', {overcast = 1, shadow = 1}) assert(CALLS.sun[1] == 0, 'no shafts under clouds')
check('sunset', {y = 0.05, overcast = 0, shadow = 0, exposure = 0.08})
assert(NoctisScene.budget.w == 0 and CONFIG['light.ambient_radiosity.level'] == 1)
check('night', {y = -0.5, exposure = 0.3}) assert(NoctisScene.wet.x == 0 and NoctisScene.sheen > 0.05 and NoctisScene.sheen < 0.5 and CALLS.sun[1] == 0)
assert(CONFIG['csp_lights.true_emissive'] > 0.5, 'tail lights glow') ac.isInteriorView = function () return true end check('cabin', {}) assert(CONFIG['csp_lights.true_emissive'] < 0.3, 'ambient strips do not flood the cabin') ac.isInteriorView = function () return false end
do
  local inside, light, style = ac.isInteriorView, UI['Cabin light'], UI.Style
  UI.Style = 1 update_pure_script(0.016) assert(NoctisScene.light, 'Clean leaves the picture to Pure')
  ac.isInteriorView = function () return true end UI['Cabin light'] = -1 update_pure_script(0.016)
  assert(NoctisScene.active and NoctisScene.light and NoctisScene.dim == -1, 'only the cabin gets darker')
  ac.isInteriorView, UI['Cabin light'], UI.Style = inside, light, style update_pure_script(0.016)
end
check('wet night', {rain = 0.6, wet = 1}) assert(NoctisScene.sheen < 0.6 and CALLS.fogBlur[1] < 0.01)
assert(NoctisScene.wet.x < 0.05, 'soaks slowly')
UI['Wet look'] = 1 for i = 1, 40 do update_pure_script(1) end assert(NoctisScene.wet.x > 0.7, 'wet in rain')
world.rain, world.wet = 0, 0 for i = 1, 60 do update_pure_script(1) end assert(NoctisScene.wet.x > 0.4, 'still wet a minute later')
for i = 1, 240 do update_pure_script(1) end assert(NoctisScene.wet.x == 0, 'dries')
UI['Noctis look'] = 0 check('off', {}) assert(NoctisScene.light and CONFIG['cloudsRM.contrast'] == 1, 'off means plain Pure')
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
local sim, s = ac.getSim(), NoctisScene
local function draw()
  sim.frame = sim.frame + 1
  DRAW(params, 0.3, true, true, size, 'in')
  assert(s.traffic ~= 'disabled' and s.traffic ~= 'retrying', s.traffic)
  return PASSES['scene.fx'].values
end
assert(not DRAWS['star.fx'] and not DRAWS['wet.fx'])
local before = DRAWS['bounce.fx']
s.material.w, s.camera.w = 0, 0.059
draw()
assert(DRAWS['bounce.fx'] == before and not DRAWS['star.fx'])
s.camera.w, s.wet.x, s.spray = 0.06, 0.6, 0.6
draw()
assert(DRAWS['star.fx'] == 1 and DRAWS['wet.fx'] == 1)
local function dimensions(name, w, h)
  local size = TARGETS[name].size
  assert(size.x == w and size.y == h, name)
end
dimensions('car_mask.fx', 1280, 720)
dimensions('wet.fx', 960, 540)
dimensions('sheen.fx', 480, 270)
assert(TARGETS['source.fx'] == TARGETS['sheen_blur.fx'])
assert(TARGETS['surface.fx'] == TARGETS['car_mask.fx'])
assert(PASSES['scene.fx'].textures.txCarMask == TARGETS['car_mask.fx'])
assert(PASSES['wet.fx'].values.gTexel.x == 1 / 2560 and PASSES['sheen.fx'].values.gTexel.z == 1 / 2560)
s.camera.w = 0
for i = 1, 170 do
  FULL.matrix.position.z = 4 + i * 0.3
  LOD.matrix.position.z = FULL.matrix.position.z + 0.1
  GENERIC.matrix.position.z = 25 + i * 0.25
  draw()
end
local v = draw()
assert(s.traffic == 'server 2 near, 2 known', s.traffic)
assert(MEASURED == 3, 'model cache ' .. tostring(MEASURED))
assert(v.gCarCount == 3 and v.gCarE0.z == 0 and v.gCarE1.z == 1 and v.gCarE2.z == 1)
local mask = PASSES['car_mask.fx'].values
assert(mask.gCarCount == 3 and mask.gCarE1.z == 1 and mask.gCarA1 == v.gCarA1 and mask.gTrailCount == v.gTrailCount)
assert(v.gCarE1.x > 0 and math.abs(v.gCarA1.z - FULL.matrix.position.z) < 0.01 and v.gCarA1.w == 1)
GENERIC.matrix.position.x = 30
v = draw()
assert(v.gTrailCount == 2 and v.gCarCount == 2 and v.gCarE2.x == 0, 'generic teleport reset')
for i = 1, 20 do GENERIC.matrix.position.z = GENERIC.matrix.position.z + 0.3 v = draw() end
assert(v.gTrailCount == 3 and v.gCarCount == 2, 'off-screen trails')
FULL.active = false
v = draw()
assert(math.abs(v.gCarA1.z - LOD.matrix.position.z) < 0.01, 'LOD handover')
OFFSET = 21
draw()
assert(#SAVED == 3 and SAVED[3]:find('traffic.txt',1,true))
assert(REPORT:find('carsRoot') and REPORT:find('class=4') and REPORT:find('CPU') and not REPORT:find('PrivateDriver') and not REPORT:find('example.net',1,true), REPORT)
update_pure_script(0.016)
assert(STRINGS.Traffic:find('server'))
local old = s.jumpSerial
JUMP(1) assert(s.jumpSerial == old)
JUMP(0) assert(s.jumpSerial == old + 1)
s.wet.x, s.cabin.w, s.material.w = 0.6, 1, 0
local roof = CALLS.roof
FAIL = 'white.fx' draw()
FAIL = 'cabin_light.fx' draw()
assert(PASSES['white.fx'].values.gParams.x == 1)
FAIL = nil draw()
assert(PASSES['cabin_light.fx'].values.gParams.x == 1 and PASSES['white.fx'].values.gParams.x < 1)
assert(CALLS.roof == roof and v.gRoofAt.w == 0)
draw()
assert(CALLS.roof == roof + 1 and v.gRoofAt.w > 0 and PASSES['cabin_light.fx'].values.gParams.x < 1)
if HASBASE then
  denseTraffic()
  s.cabin.w, s.spray, s.wet.x = 0, 0, 0
  CAR.distanceToCamera = 175
  for i = 1, 400 do v = draw() end
  assert(s.traffic == 'server 31 near, 155 known', s.traffic)
  assert(v.gCarCount == 16 and v.gCarE0.z == 0 and v.gCarE15.z == 1, 'focus and 15 traffic boxes')
  assert(MEASURED == 3, 'reuse bounds across the pool')
  assert(#SAVED == 3, 'diagnostics rate limit')
  OFFSET = 320 draw()
  assert(#SAVED == 4 and REPORT:find('155 known'), 'diagnostic refresh')
  OFFSET = 640 draw()
  assert(#SAVED == 4, 'stable pool needs no more reports')
end
if HASBASE then
  local function frames(count, ms, fps, dt)
    sim.dt, sim.fps, world.gpu = dt or 1 / fps, fps, ms
    for i=1,count do
      sim.frame = sim.frame + 1
      update_pure_script(sim.dt)
    end
  end
  local function level(n)
    assert(STRINGS.GPU:find('Level ' .. n) and STRINGS.GPU:find('ms'), STRINGS.GPU)
  end
  local b = s.budget
  ac.isInteriorView = function () return true end
  UI['Lamp stars'] = 1
  JUMP(0)
  frames(115, 25, 40) level(0) -- startup
  frames(240, 17.4, 60) level(0) -- idle at the limiter
  frames(1, 110, 9, 0.11)
  frames(180, 12, 40) level(0) -- CPU slowdown
  frames(8, 25, 40)
  frames(100, 13, 60) level(0) -- short burst
  draw()
  local allocations, stars, bounce = ALLOCATIONS, DRAWS['star.fx'], DRAWS['bounce.fx']
  frames(72, 25, 40) level(1)
  assert(b.x > 0 and b.x < 1 and b.y == 1 and b.z == 1)
  frames(35, 25, 40) level(1)
  draw()
  assert(s.sheen == 0 and DRAWS['star.fx'] == stars and DRAWS['bounce.fx'] > bounce)
  frames(100, 25, 40) level(2)
  bounce = DRAWS['bounce.fx']
  draw()
  s.wet.x, s.spray, s.snow.z = 0.8, 0.8, 0.8
  local spray = DRAWS['spray.fx']
  ac.isInteriorView = function () return false end
  draw()
  assert(DRAWS['spray.fx'] == spray + 1 and PASSES['spray.fx'].values.gBudget.y == 0 and PASSES['wet.fx'].values.gBudget.y == 0)
  ac.isInteriorView = function () return true end
  assert(b.y == 0 and DRAWS['bounce.fx'] == bounce and DRAWS['cabin_shadow.fx'] > 0)
  frames(100, 25, 40) level(3)
  draw()
  assert(b.z == 0 and s.material.x == 0 and CALLS.lights[4] >= 0.5 and CALLS.lights[4] < 0.6)
  assert(CONFIG['csp_lights.true_emissive'] < 0.05 and CONFIG['csp_lights.range'] < UI['Headlight reach'])
  frames(300, 14, 60) level(3)
  frames(240, 14, 60) level(2)
  frames(1950, 16.67, 60) level(1) -- limiter plateau
  UI['Hold 60 FPS'] = 0
  frames(180, 25, 40)
  draw()
  assert(STRINGS.GPU:find('Off') and b.x == 1 and b.y == 1 and b.z == 1 and ALLOCATIONS == allocations)
  UI['Hold 60 FPS'] = 1
  frames(215, 25, 40) level(1)
  JUMP(0)
  frames(1, 25, 40) level(0)
  assert(b.x == 1)
  frames(2, 0, 60) assert(STRINGS.GPU:find('waiting'))
  LOG[#LOG + 1] = '      GPU levels, cap, hitches, recovery, jump, shared targets and server mask passed'
end
local broken = TRAFFIC()
ac.findNodes = function () error('unavailable') end
local state
for i=1,4 do sim.frame = sim.frame + 1 local _, result = broken(sim,vec3(),0) state = result end
assert(state == 'disabled', state)
`
const testRecorder = String.raw`
local sim, scene = ac.getSim(), NoctisScene
if HASBASE then
  -- Raw GPU time crosses 17 ms at the cap while the controller stays at level zero.
  assert(FRAME_LOG and FRAME_LOG:find('over=GPU') and FRAME_LOG:find('level=0'), FRAME_LOG or 'budget integration')
else
  -- A failed atomic replace must stay throttled, then disable only the recorder.
  FAIL_SAVE, world.cpu, world.gpu, sim.dt = true, 22, 10, 0.25
  UI['Hold 60 FPS'] = 0
  for i=1,260 do
    sim.frame = sim.frame + 1
    update_pure_script(sim.dt)
  end
  assert(FRAME_WRITES == 3 and FRAME_READS == 3 and not FRAME_LOG and scene.active)
  return
end
FRAME_LOG, FRAME_READS, FRAME_WRITES = nil, 0, 0
local sample = RECORDER()
local function frames(n, cpu, gpu)
  for i=1,n do sample(sim, scene, cpu, gpu, 2) end
end
sim.dt, sim.carsCount = 1/60, 4
world.rain, world.wet, scene.mood.night = 0.4, 0.7, 1
scene.traffic = 'server 12 near, 155 known'
ac.isInteriorView = function () return true end
ac.getCar = function (i)
  return {isActive = i ~= 3, distanceToCamera = i * 60, speedKmh = 72, name = 'PrivateDriver'}
end
frames(179, 18, 8)
scene.jumpSerial = scene.jumpSerial + 1
frames(179, 8, 18)
sim.isPaused = true
frames(1, 22, 22)
sim.isPaused = false
frames(179, 22, 22)
scene.jumpSerial = scene.jumpSerial + 1
frames(179, 22, 22)
scene.jumpSerial = scene.jumpSerial + 1
frames(100, 20, 10)
frames(1, 10, 10) -- a single fast frame does not restart the count
frames(61, 20, 10)
frames(17, 30, 15)
assert(FRAME_READS == 0 and FRAME_WRITES == 0, 'no file work before trigger')
frames(1, 30, 15)
assert(FRAME_WRITES == 1)
for _, expected in ipairs{'over=CPU cpu_ms=20.94 cpu_p95=30.00 gpu_ms=10.50 gpu_p95=15.00 fps=60.0',
    'level=2 cars=4 within60m=2 traffic="server 12 near, 155 known"', 'rain=0.40 wet=0.70 night=1.00',
    'interior=1 kmh=72.0 camera=2 drivable=1 carCameraIndex=3'} do
  assert(FRAME_LOG:find(expected, 1, true), expected)
end
scene.traffic = 'PrivateDriver example.net'
frames(1199, 22, 23)
assert(FRAME_WRITES == 1 and FRAME_READS == 1)
frames(1, 22, 23)
assert(FRAME_WRITES == 2 and FRAME_LOG:find('over=CPU+GPU',1,true))
assert(not FRAME_LOG:find('PrivateDriver') and not FRAME_LOG:find('example.net'))
-- A new session retains the file, with exactly one comparison per five minutes.
sample = RECORDER()
sim.dt = 0.25
frames(1199, 12, 13)
assert(FRAME_WRITES == 2)
frames(1, 12, 13)
assert(FRAME_WRITES == 3 and FRAME_LOG:find('over=none'))
frames(1200, 12, 13)
assert(FRAME_WRITES == 4)
for i=1,41 do frames(80, 11, 25) end
local _, lines = FRAME_LOG:gsub('\n', '')
assert(lines == 40 and not FRAME_LOG:find('over=none') and FRAME_LOG:find('over=GPU'))
FRAME_LOG = nil
frames(80, 20, 10)
assert(FRAME_LOG:find('over=CPU') and not FRAME_LOG:find('over=GPU'))
LOG[#LOG + 1] = '      Recorder thresholds, p95, cooldown, comparisons, privacy, rollover and deletion passed'
`
const testPaint = `
init_pure_script()
local sim = ac.getSim()
local key = 'Other car paint'
assert(UI.Style == 1 and UI[key] == 1)
local stock = {fresnelC=0.07, fresnelEXP=3.5, fresnelMaxLevel=0.6, ksSpecular=1,
  ksSpecularEXP=50, sunSpecularEXP=1500, ksDiffuse=0.45, ksEmissive=vec3()}
local remote, server = OTHER.children[1], FULL.children[1]
remote.props, remote.material, remote.shader = stock, 'ext_Body_Paint', 'smCarPaint'
server.props, server.material, server.detail = stock, 'anonymous', 'metal_detail.dds'
local door = {class=15, material=remote.material, shader=remote.shader, props=stock, children=ac.emptySceneReference()}
OTHER.children:append(ac.emptySceneReference(door))
for _, name in ipairs{'EXT_GLASS', 'EXT_Wheel_Paint', 'INT_Carpaint', 'body_light', 'EXT_PLASTIC', 'Tyre', 'EXT_UNDERBODY'} do
  OTHER.children:append(ac.emptySceneReference({material=name, props=stock, class=15, children=ac.emptySceneReference()}))
end
sim.carsCount, WRITES = 2, 0
local function frames(n)
  for i=1,n do
    sim.frame = sim.frame + 1
    update_pure_script(sim.dt)
    assert(NoctisScene.light and not STRINGS.Traffic:find('unavailable'), STRINGS.Traffic)
  end
end
frames(75)
assert(ALLOCATIONS == 0 and STRINGS.Traffic:find('paint 1 AC, 1 traffic'), STRINGS.Traffic)
assert(door.props == remote.props and server.props ~= remote.props)
assert(remote.props.fresnelC < stock.fresnelC and server.props.fresnelMaxLevel > stock.fresnelMaxLevel)
assert(remote.props.ksSpecularEXP > 150 and server.props.ksSpecular < 1 and server.props.ksDiffuse == stock.ksDiffuse)
for i=3,#OTHER.children do assert(OTHER.children[i].props == stock) end
local writes = WRITES
frames(100)
assert(writes == WRITES, 'stable meshes are written once')
local replacement = LOD.children[1]
replacement.props, replacement.material, FULL.active = stock, 'EXT_CARPAINT', false
frames(50)
assert(replacement.props.ksSpecularEXP == 210 and STRINGS.Traffic:find('2 traffic'), 'LOD handover')
UI[key] = 0.5 frames(1)
assert(remote.props.ksSpecularEXP == 130)
sim.focusedCar = 1 frames(1)
assert(remote.props.ksSpecularEXP == 50)
sim.focusedCar = 0 frames(55)
assert(remote.props.ksSpecularEXP == 130)
server.props.ksSpecular = 0.12
UI[key] = 0 frames(1)
assert(server.props.ksSpecular == 0.12 and server.props.fresnelC == 0.07 and remote.props.ksSpecularEXP == 50)
local scans = QUERIES
frames(60)
assert(scans == QUERIES, 'off skips material work')
UI[key] = 1 frames(50)
assert(replacement.props.ksSpecularEXP == 210)
RELEASE()
assert(remote.props.ksSpecularEXP == 50 and replacement.props.ksSpecularEXP == 50)
`
function run(hasBase, paintOnly) {
  const L = lauxlib.luaL_newstate()
  lualib.luaL_openlibs(L)
  for (const [name, code] of [['mock', mock + `HASBASE = ${hasBase}`], ['graph', graph], ['traffic', 'function TRAFFIC()\n' + traffic + '\nend'],
    ['paint', 'function PAINT()\n' + paint + '\nend'], ['recorder', 'function RECORDER()\n' + recorder + '\nend'], ['Noctis_Realism', main],
    ...(paintOnly ? [['paint test', testPaint]] : [['test', test], ['scene_pass', pass], ['pass test', testPass], ['recorder test', testRecorder]])]) {
    if (lauxlib.luaL_loadbuffer(L, to_luastring(code), null, to_luastring(name)) || lua.lua_pcall(L, 0, 0, 0)) {
      console.error(name + ': ' + lua.lua_tojsstring(L, -1)); process.exit(1)
    }
  }
  if (paintOnly) return console.log('      Clean paint, traffic, exclusions and restoration passed')
  lua.lua_getglobal(L, to_luastring('LOG'))
  for (let i = 1; hasBase && i <= lua.lua_rawlen(L, -1); ++i) { lua.lua_rawgeti(L, -1, i); console.log(lua.lua_tojsstring(L, -1)); lua.lua_pop(L, 1) }
}
run(true, true); run(true); run(false)

// Exercise the optional app through its window, including the online guard and cleanup.
const probeMock = `
script = {}
local online, wrapper, loaded = true, {}, {}
local V = {}
V.__index = V
local function point(z) return setmetatable({z=z},V) end
function V:clone() return point(self.z) end
function V.__add(a,b) return point(a.z+b.z) end
function V.__mul(a,b) return point(a.z*b) end
ac = {getSim=function () return {isOnlineRace=online} end,
  getFolder=function () return 'cars' end, FolderID={ContentCars=1},
  getCar=function () return {position=point(3),look=point(1),up=point(0)} end,
  onRelease=function (f) RELEASE=f end, findNodes=function (root) assert(root=='carsRoot:yes') return wrapper end}
function wrapper:createBoundingSphereNode(name,r) assert(not online and r>2) return self end
function wrapper:setOrientation() return self end
function wrapper:setPosition(pos) Z=pos.z return self end
function wrapper:loadKN5Async(file,cb) assert(file:find('van_lod_b.kn5',1,true)) cb(nil,loaded) end
function wrapper:dispose() REMOVED=true end
function loaded:dispose() UNLOADED=true end
io={fileExists=function () return true end}
ui={button=function () return true end,text=function () end}
function offlineSession() online=false end
`
const probeTest = `
script.windowMain() assert(not Z)
offlineSession()
script.windowMain() assert(Z == 13)
script.update(0.5) assert(Z == 19)
RELEASE() assert(REMOVED and UNLOADED)
`
const probeVM = lauxlib.luaL_newstate()
lualib.luaL_openlibs(probeVM)
for (const code of [probeMock, probe, probeTest]) {
  if (lauxlib.luaL_loadbuffer(probeVM, to_luastring(code), null, to_luastring('probe')) || lua.lua_pcall(probeVM, 0, 0, 0)) {
    console.error(lua.lua_tojsstring(probeVM, -1)); process.exit(1)
  }
}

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
