// Runs src/noctis_state.lua in a real Lua VM with a mocked CSP and checks editing, clamping, reset and scene moods.
// Usage: node tools/check_state.js <folder with node_modules/fengari>
const path = require('path'), fs = require('fs')
const { lua, lauxlib, lualib, to_luastring } = require(path.join(process.argv[2], 'node_modules', 'fengari'))
const file = path.join(__dirname, '..', 'mod/extension/weather/noctis_realism/src/noctis_state.lua')
const mock = `
function math.isfinite(x) return x == x and x ~= math.huge and x ~= -math.huge end
function math.clampN(v, a, b) return math.max(a, math.min(b, v)) end
function math.saturateN(v) return math.clampN(v, 0, 1) end
function math.lerp(a, b, t) return a + (b - a) * t end
function math.lerpInvSat(v, a, b) return math.saturateN((v - a) / (b - a)) end
function table.clone(t) local r = {} for k, v in pairs(t) do r[k] = v end return r end
function vec4(x, y, z, w) return {x = x, y = y, z = z, w = w, set = function (s, a, b, c, d) s.x, s.y, s.z, s.w = a, b, c, d end} end
local item = setmetatable({}, {__index = function () return function () return 0 end end})
local release
ac = {StructItem = item, SharedNamespace = {Shared = 'shared', Global = ''},
  storage = function (t) t.contrast = 99 STORED = t return t end, -- corrupted value on purpose
  connect = function (t) SHARED = t return t end, onRelease = function (f) release = f end}
NightK, FinalFog, SpaceLook, BrightnessMultApplied, SunDir = 0, 0, 0, 5, {y = 0.7}
CurrentConditions = {clear = 1, clouds = 0.2, wetness = 0, water = 0, rain = 0}
Sim = {isFocusedOnInterior = true}
`
const test = `
assert(SHARED.ready == 1 and SHARED.contrast == 1.25, 'stored values are clamped and published')
SHARED.exposure, SHARED.warmth, SHARED.revision = 0.5, 0/0, 1
assert(NoctisSync() and NoctisLook.exposure == 0.5 and NoctisLook.warmth == 0 and STORED.exposure == 0.5, 'edit, NaN refused')
assert(not NoctisSync(), 'nothing to do without changes')
SHARED.reset = 1
assert(NoctisSync() and NoctisLook.exposure == 0 and SHARED.contrast == 1 and not NoctisSync(), 'reset')
local function scene(name, y, night, clear, clouds, wet)
  SunDir.y, NightK = y, night
  CurrentConditions = {clear = clear, clouds = clouds, wetness = wet, water = 0, rain = 0}
  NoctisUpdateMood() NoctisUpdateGrade(0.62)
  local u = NoctisUniforms
  for k, v in pairs(u) do for _, c in ipairs{'x', 'y', 'z', 'w'} do assert(math.isfinite(v[c]), name .. k) end end
  for _, k in ipairs{'gNrWhite', 'gNrShadowTint', 'gNrHighlightTint'} do
    assert(math.abs(0.2126 * u[k].x + 0.7152 * u[k].y + 0.0722 * u[k].z - 1) < 1e-6, k .. ' keeps exposure')
  end
  assert(u.gNrTone.z >= 0)
  print(string.format('%-9s exposure %.3f  lift %.2f  contrast %.2f  twilight %.2f  glare %.5f  shade rgb %.2f %.2f %.2f  light rgb %.2f %.2f %.2f',
    name, u.gNrWhite.w, u.gNrTone.z, u.gNrTone.x, NoctisMood.twilight, NoctisGlareAmount(), u.gNrShadowTint.x, u.gNrShadowTint.y, u.gNrShadowTint.z,
    u.gNrHighlightTint.x, u.gNrHighlightTint.y, u.gNrHighlightTint.z))
end
scene('day', 0.7, 0, 1, 0.2, 0) scene('overcast', 0.7, 0, 0, 1, 0) scene('sunset', 0.03, 0.08, 1, 0.5, 0)
scene('dusk', -0.07, 0.48, 1, 0.5, 0) scene('night', -0.5, 1, 1, 0.2, 0) scene('wet night', -0.5, 1, 0.1, 0.7, 1)
`
const L = lauxlib.luaL_newstate()
lualib.luaL_openlibs(L)
for (const [name, code] of [['mock', mock], ['noctis_state', fs.readFileSync(file, 'utf8')], ['test', test]]) {
  if (lauxlib.luaL_loadbuffer(L, to_luastring(code), null, to_luastring(name)) || lua.lua_pcall(L, 0, 0, 0)) {
    console.error(lua.lua_tojsstring(L, -1)); process.exit(1)
  }
}
