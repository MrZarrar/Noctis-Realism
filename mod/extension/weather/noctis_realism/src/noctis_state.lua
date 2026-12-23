--------
-- Noctis Realism: live look settings, the channel to the in-game app, and the per-scene grading mood.
-- The renderer owns the values and saves them; the app only edits the shared structure.
-- See docs/CONTRACT.md in the project for the layout. Both sides have to match exactly.
--------

-- Adjustable values: default, minimum, maximum. Anything outside of the range (or not a number) is not accepted.
local fields = {
  exposure = {0, -1.5, 1.5},
  contrast = {1, 0.8, 1.25},
  saturation = {1, 0.5, 1.4},
  warmth = {0, -1, 1},
  shadows = {0, -1, 1},
  grade = {1, 0, 1.25},
  foliage = {0.6, 0, 1},
  twilight = {1, 0, 1.5},
  glare = {1, 0, 2},
  haze = {1, 0, 2},
  clouds = {1, 0, 2},
  reflections = {1, 0.5, 1.5},
  wetRoad = {1, 0, 2},
  nightLights = {1, 0.5, 1.6},
}

local defaults = {}
for k, v in pairs(fields) do defaults[k] = v[1] end

-- Current validated values, safe to read from anywhere
NoctisLook = table.clone(defaults)

-- Scene mood, refreshed with lighting
NoctisMood = {
  twilight = 0,   -- 1 with sun around the horizon, fades with overcast and fog
  night = 0,
  overcast = 0,
  wet = 0,
}

-- Values for the grading shader. All are vec4 to keep constant buffer packing trivial.
NoctisUniforms = {
  gNrWhite = vec4(1, 1, 1, 1),          -- rgb: white balance gain, w: linear exposure
  gNrCurve = vec4(1, 1, 1, 1),          -- film curve: a, a * d, b, c
  gNrTone = vec4(1, 1, 0, 0),           -- contrast, saturation, shadow gain in cabin, hue preservation
  gNrLook = vec4(0, 0, 0, 0),           -- foliage, sky, night vision, material response
  gNrResponse = vec4(1, 1, 1, 1),       -- material response and gain: outside, then for sky
  gNrResponse2 = vec4(0.25, 0, 0, 0),   -- how much of colour is kept through material response
  gNrShadowTint = vec4(1, 1, 1, 0),     -- w: shadow gain outside
  gNrHighlightTint = vec4(1, 1, 1, 0),  -- w: calming of blue shade outside
}

local stored = ac.storage(table.clone(defaults), 'look.')

local shared = ac.connect({
  ac.StructItem.key('noctisRealism.v3'),
  ready = ac.StructItem.int32(),
  revision = ac.StructItem.int32(),
  reset = ac.StructItem.int32(),
  bypass = ac.StructItem.int32(),
  exposure = ac.StructItem.float(),
  contrast = ac.StructItem.float(),
  saturation = ac.StructItem.float(),
  warmth = ac.StructItem.float(),
  shadows = ac.StructItem.float(),
  grade = ac.StructItem.float(),
  foliage = ac.StructItem.float(),
  twilight = ac.StructItem.float(),
  glare = ac.StructItem.float(),
  haze = ac.StructItem.float(),
  clouds = ac.StructItem.float(),
  reflections = ac.StructItem.float(),
  wetRoad = ac.StructItem.float(),
  nightLights = ac.StructItem.float(),
  sceneEV = ac.StructItem.float(),
  nightK = ac.StructItem.float(),
}, true, ac.SharedNamespace.Shared)

local function accept(key, value)
  local f = fields[key]
  if type(value) ~= 'number' or not math.isfinite(value) then return f[1] end
  return math.clampN(value, f[2], f[3])
end

local function publish()
  for k in pairs(fields) do shared[k] = NoctisLook[k] end
end

for k in pairs(fields) do NoctisLook[k] = accept(k, stored[k]) end
publish()
shared.bypass = 0
shared.ready = 1
local lastRevision, lastReset = shared.revision, shared.reset
ac.onRelease(function () shared.ready = 0 end)

-- Film curve: x^a / (x^(a * d) * b + c). Solved so that middle grey stays in place and `hdrMax` turns into display white.
local function solveCurve(a, d, hdrMax, midIn, midOut)
  local ad = a * d
  local den = (hdrMax ^ ad - midIn ^ ad) * midOut
  NoctisUniforms.gNrCurve:set(a, ad,
    (hdrMax ^ a * midOut - midIn ^ a) / den,
    (hdrMax ^ ad * midIn ^ a - hdrMax ^ a * midIn ^ ad * midOut) / den)
end
solveCurve(1.2, 0.96, 9, 0.18, 0.18)

function NoctisBypassed()
  return shared.bypass ~= 0
end

---Called once per frame. Cheap: reads two integers unless something has changed.
---@return boolean @True if lighting has to be refreshed.
function NoctisSync()
  shared.nightK = NightK
  shared.sceneEV = BrightnessMultApplied > 0 and math.log(BrightnessMultApplied / 5) / math.log(2) or 0
  if shared.reset ~= lastReset then
    lastReset, lastRevision = shared.reset, shared.revision
    for k, v in pairs(defaults) do NoctisLook[k], stored[k] = v, v end
    publish()
    return true
  end
  if shared.revision ~= lastRevision then
    lastRevision = shared.revision
    for k in pairs(fields) do
      local v = accept(k, shared[k])
      if v ~= NoctisLook[k] then NoctisLook[k], stored[k] = v, v end
    end
    return true
  end
  return false
end

---How clear the sky is. Rainy weather types, which No Hesi servers run without any rain, come with a grey veil and dim sun.
---Without actual rain most of that is lifted.
function NoctisClearSky()
  local clear = CurrentConditions.clear
  return math.lerp(clear, 1, 0.65 * math.lerpInvSat(clear, 0.3, 0.7) * (1 - math.saturateN(CurrentConditions.rain * 20)))
end

---Scene mood out of sun height and weather. Uses only conditions the game or the server gives, changes none of them.
function NoctisUpdateMood()
  local cc, y = CurrentConditions, SunDir.y
  local visibility = NoctisClearSky() * (1 - FinalFog)
  NoctisMood.twilight = math.lerpInvSat(y, 0.24, 0.05) * math.lerpInvSat(y, -0.17, -0.05)
    * (0.15 + 0.85 * visibility) * (1 - SpaceLook)
  NoctisMood.night = NightK
  NoctisMood.overcast = math.saturateN((1 - cc.clear) * cc.clouds) * (1 - NightK)
  NoctisMood.wet = math.saturateN(math.max(cc.wetness, cc.water * 2, cc.rain * 4))
end

---Mixes values for day, twilight and night
function NoctisByTime(day, twilight, night)
  return math.lerp(math.lerp(day, night, NoctisMood.night ^ 2), twilight, NoctisMood.twilight)
end

-- Mixes a tint for day, overcast, twilight and night, then keeps its luminance neutral so tinting never changes exposure
local function mixTint(out, amount, day, overcast, twilight, night)
  local m = NoctisMood
  local r, g, b = day[1], day[2], day[3]
  r, g, b = math.lerp(r, overcast[1], m.overcast), math.lerp(g, overcast[2], m.overcast), math.lerp(b, overcast[3], m.overcast)
  r, g, b = math.lerp(r, night[1], m.night), math.lerp(g, night[2], m.night), math.lerp(b, night[3], m.night)
  r, g, b = math.lerp(r, twilight[1], m.twilight), math.lerp(g, twilight[2], m.twilight), math.lerp(b, twilight[3], m.twilight)
  r, g, b = 1 + (r - 1) * amount, 1 + (g - 1) * amount, 1 + (b - 1) * amount
  local n = 1 / (0.2126 * r + 0.7152 * g + 0.0722 * b)
  out.x, out.y, out.z = r * n, g * n, b * n
end

-- See `__nr_process()` in the shader. With 1, scene contrast is used as is.
local materialResponse = 0.56

local whiteDay, whiteOvercast, whiteTwilight, whiteNight = {1.012, 1, 0.98}, {1, 1, 1.01}, {1.01, 1, 1}, {0.955, 1, 1.09}
local lowDay, lowOvercast, lowTwilight, lowNight = {0.99, 1, 1.02}, {0.99, 1, 1.02}, {0.975, 1, 1.045}, {0.90, 1, 1.10}
local highDay, highOvercast, highTwilight, highNight = {1.03, 1, 0.955}, {1.015, 1, 0.985}, {1.07, 0.995, 0.91}, {1.035, 1, 0.95}

---Prepares shader values for the frame.
---@param filterExposure number @Exposure of PP filter or auto-exposure, in the usual gamma-space units.
function NoctisUpdateGrade(filterExposure)
  local look, mood, u = NoctisLook, NoctisMood, NoctisUniforms
  local grade = look.grade

  mixTint(u.gNrWhite, grade, whiteDay, whiteOvercast, whiteTwilight, whiteNight)
  local warmth = look.warmth
  local r, g, b = u.gNrWhite.x * (1 + 0.10 * warmth), u.gNrWhite.y, u.gNrWhite.z * (1 - 0.14 * warmth)
  local n = 1 / (0.2126 * r + 0.7152 * g + 0.0722 * b)

  local moodEV = 0.15 * mood.twilight - 0.1 * mood.night + 0.1 * mood.overcast
  u.gNrWhite:set(r * n, g * n, b * n, math.max(filterExposure, 1e-3) ^ 2.2 * 2 ^ (look.exposure + moodEV * math.min(grade, 1)))

  -- Shadow gain. Cabins are 10 to 13 stops below the sky by day and get nearly no light at dusk, while at night street
  -- lights already fill them. Calibrated on HDR samples from No Hesi 110, see tools/probe_hdr.py and tools/preview_grade.py
  local inside = Sim.isFocusedOnInterior
  local world = math.lerp(0.35, 1.2, math.min(1, mood.night * 2))
  local lift = inside and math.lerp(math.lerp(4, 1.3, mood.night), 5.5, mood.twilight) or world
  u.gNrTone:set(
    look.contrast * (1 + (0.26 - 0.02 * mood.night + 0.03 * mood.overcast + 0.02 * mood.wet) * grade),
    1.16 * look.saturation * (1 + (0.05 * mood.twilight + 0.04 * mood.overcast) * grade),
    lift * (1 + look.shadows),
    0.35)

  -- Contrast grows by day around a pivot: sun against shade is what makes daylight. Gains keep the pivot in place
  local outside, sky = NoctisByTime(0.68, 0.62, 0.57), NoctisByTime(0.95, 1.10, 0.6)
  u.gNrResponse:set(outside, 0.45 ^ (materialResponse - outside), sky, (2 ^ NoctisByTime(3.3, 1.6, -5)) ^ (materialResponse - sky))
  u.gNrResponse2.x = NoctisByTime(0.5, 0.5, 0.3)

  u.gNrLook:set(
    look.foliage * grade * (1 - mood.night),
    0.5 * grade * (1 - mood.night) * (1 - mood.twilight),
    0.45 * grade * mood.night,
    materialResponse)

  mixTint(u.gNrShadowTint, grade, lowDay, lowOvercast, lowTwilight, lowNight)
  mixTint(u.gNrHighlightTint, grade, highDay, highOvercast, highTwilight, highNight)
  u.gNrShadowTint.w = world * (1 + look.shadows)
  u.gNrHighlightTint.w = 0.55 * math.min(grade, 1) * (1 - mood.night)
end
