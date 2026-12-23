--------
-- Noctis Realism for Pure LCS. Pure loads this file together with the Noctis_Realism PP filter.
--
-- Pure does the sky, clouds, weather, light, exposure and film curve. Its own LCS base look is called from the owner's Pure
-- installation, nothing of it is copied here. On top of that this script
--   moves Pure's light and colour settings with time of day and weather,
--   drives volumetric light, fog blur and heat shimmer of the CSP post-processing engine, which Pure 3.59 does not use yet,
--   adds the scene pass from noctis/scene_pass.lua.
-- Settings are in the Pure PP app, page Noctis.
--------

local scripts = pure.script.getFolder() .. '\\'
local baseLook = scripts .. 'pure\\' .. (pure.system.isHDR() and 'pureLCS_hdr.lua' or pure.system.isVR() and 'pureLCS_vr.lua' or 'pureLCS_screen.lua')
local hasBaseLook = io.fileExists(baseLook)
if hasBaseLook then dofile(baseLook) end

-- Shared with the scene pass. Colours are gains with neutral luminance
NoctisScene = {
  folder = scripts .. 'noctis\\',
  active = false,
  scale = 1,                      -- from raw scene values to values with middle grey around 0.18
  sheen = 0,                      -- strength of reflections on a road
  roughness = 0.07,
  white = vec4(1, 1, 1, 0),
  low = vec4(1, 1, 1, 0),         -- tint of shade, w: strength of the shoulder for lamps
  high = vec4(1, 1, 1, 0),        -- tint of light, w: strength of the shoulder for lit surfaces
  tone = vec4(1, 0, 1, 0),        -- contrast, local contrast, saturation, cabin light
  look = vec4(0, 0, 0, 0),        -- foliage, calming of blue shade, night vision
  land = vec4(0, 0, 0, 0),        -- brightness of the world in stops, extra colour for paint, unused, kept share of real colour
  sky = vec4(0, 1, 1, 0),         -- brightness in stops, contrast, saturation
}

local mood = { night = 0, twilight = 0, overcast = 0, wet = 0, rain = 0, haze = 0 }
local cspEngine = ac.INIConfig.cspModule(ac.CSPModuleID.WeatherFX):get('PP_ENGINE', 'ENGINE', 2) == 2
local mediumOffset = vec3()

local lerp, saturate, invSat = math.lerp, math.saturateN, math.lerpInvSat

-- Picks a value by time of day
local function byTime(day, twilight, night)
  return lerp(lerp(day, night, mood.night), twilight, mood.twilight)
end

local function updateMood()
  local y = pure.stellar.getSunDirection().y
  local overcast = saturate(pure.world.getOvercast())
  local fog = saturate(pure.world.getFog())
  mood.night = invSat(y, 0.02, -0.14)
  mood.twilight = invSat(y, 0.24, 0.05) * invSat(y, -0.17, -0.05) * (1 - 0.7 * overcast) * (1 - fog)
  mood.overcast = overcast * (1 - mood.night)
  mood.rain = saturate(pure.world.getRainFX_Intensity() * 2)
  mood.wet = saturate(math.max(pure.world.getRainFX_Wetness(), pure.world.getRainFX_Water() * 2, mood.rain))
  mood.haze = saturate(math.max(fog * 1.5, pure.world.getMist(), pure.world.getSmog() * 0.7, mood.rain * 0.8))
end

-- Tints for day, overcast, twilight and night
local whites = { { 1.01, 1, 0.985 }, { 1, 1, 1.01 }, { 1.01, 1, 1 }, { 0.99, 0.985, 1.06 } }
local lows = { { 0.99, 1, 1.02 }, { 0.99, 1, 1.02 }, { 0.99, 1, 1.02 }, { 0.95, 0.985, 1.12 } }
local highs = { { 1.03, 1, 0.95 }, { 1.015, 1, 0.98 }, { 1.10, 0.985, 0.85 }, { 1.06, 0.98, 0.97 } }

-- Mixes a tint and keeps its luminance at 1, so tinting never changes exposure
local function setTint(out, tints, amount, warmth)
  local c = {}
  for i = 1, 3 do
    local v = lerp(tints[1][i], tints[2][i], mood.overcast)
    c[i] = 1 + (lerp(lerp(v, tints[4][i], mood.night), tints[3][i], mood.twilight) - 1) * amount
  end
  local r, g, b = c[1] * (1 + 0.1 * warmth), c[2], c[3] * (1 - 0.14 * warmth)
  local n = 1 / (0.2126 * r + 0.7152 * g + 0.0722 * b)
  out.x, out.y, out.z = r * n, g * n, b * n
end

local get = pure.script.ui.getValue

local function updateScene()
  local s = NoctisScene
  local amount = get('Noctis look')
  s.active = amount > 0
  if not s.active then return end

  -- Pure multiplies linear values by 45, applies the sRGB curve and then exposure. In linear light it is exposure ^ 2.4
  s.scale = 0.45 / 0.01 * math.clampN(pure.exposure.getValue(), 0.005, 2) ^ 2.4

  -- By day a lamp's streak would be lost under the sky anyway. On a wet road SSLR of CSP takes over
  s.sheen = get('Road reflections') * byTime(0, 0.2, 0.55) * (1 - 0.5 * mood.wet)
  if s.sheen < 0.02 then s.sheen = 0 end -- not worth the time
  s.roughness = lerp(0.07, 0.03, mood.wet)

  setTint(s.white, whites, amount, get('Warmth'))
  setTint(s.low, lows, amount, 0)
  setTint(s.high, highs, amount, 0)
  s.low.w = 0.4 * get('Soft highlights')
  s.high.w = 0.45 * amount
  s.tone:set(
    get('Contrast') + amount * (byTime(0.16, 0.20, 0.04) + 0.05 * mood.overcast),
    0.35 * get('Local contrast'),
    get('Colour') * (1 + amount * byTime(0.14, 0.16, 0.06)),
    get('Cabin light') * byTime(1.2, 1.4, 0.5))
  s.look:set(get('Natural foliage') * (1 - 0.7 * mood.night), math.min(1, amount) * byTime(0.55, 0.85, 0.3), 0.45 * amount * mood.night, 0)

  -- Dark world under a dramatic sky, like the hour after sunset in photographs. Rain and overcast get part of it, clear noon hardly any
  local depth = get('Mood') * amount
  s.land:set(-depth * (byTime(0.15, 0.85, 0.1) + 0.45 * mood.overcast + 0.2 * mood.wet * (1 - mood.night)), 0.3 * get('Paint colour'), 0,
    math.min(1, 0.7 * get('Paint colour')))
  s.sky:set(-depth * (byTime(0.05, 0.15, 0.3) + 0.2 * mood.overcast), 1 + depth * (byTime(0.2, 0.45, 0.15) + 0.2 * mood.overcast),
    get('Colour') * (1 + amount * byTime(0.25, 0.55, 0.1)))
end

-- Relative values: sliders in Pure Config keep working on top of these. Pure's base look sets other keys, those are left to it
local function updatePure()
  local amount = math.min(get('Noctis look'), 1)
  local function set(key, value)
    pure.config.set(key, 1 + (value - 1) * amount, true)
  end
  local clear = 1 - mood.overcast
  set('light.sun.saturation', byTime(0.95, 1.12, 1))
  set('light.sky.saturation', byTime(1.06, 1.15, 0.8))
  set('light.directional_ambient.saturation', byTime(1, 1.2, 1))
  set('clouds_render.shadows_strength', lerp(1, 1.15, clear))
  set('cloudsRM.contrast', byTime(1.12, 1.15, 1.05))
  set('cloudsRM.backlit', byTime(1.1, 1.4, 1))
  set('cloudsRM.saturation', byTime(1, 1.12, 0.85))
  set('reflections.level', lerp(byTime(1, 1.05, 1.12), 1.15, mood.wet))
  set('reflections.saturation', byTime(1, 1.06, 1.08))
  -- A city never lets the night go black: more light from its sky, on roads and on the dark side of cars
  set('nlp.level', byTime(1, 1.1, 1.6))
  set('nlp.density', byTime(1, 1, 1.3))
  set('nlp.lowest_ambient', byTime(1, 1.2, 2.5))
  set('light.ambient.minimum', byTime(1, 1.2, 2.5))
  set('csp_lights.emissive', byTime(1, 1, 0.92))
  set('csp_lights.displays', byTime(1, 1, 0.8))
  pure.config.set('csp_lights.range', get('Headlight reach'), true)
end

-- Without the CSP engine (YEBIS chosen, triple screens or VR) CSP reports volumetrics as unavailable, and Pure's own rays remain
local function updateAir(dt)
  local sun = cspEngine and ac.isNativeVolumetricSunAvailable and ac.isNativeVolumetricSunAvailable()
  local lights = cspEngine and ac.isNativeVolumetricLightsAvailable and ac.isNativeVolumetricLightsAvailable()
  if sun or lights then
    -- Air drifts slowly, so shafts and beams are alive without looking like smoke
    mediumOffset.x, mediumOffset.y, mediumOffset.z = mediumOffset.x + dt * 0.9, mediumOffset.y - dt * 4 * mood.rain, mediumOffset.z + dt * 0.5
    ac.setVolumetricMediumOffset(mediumOffset)
    ac.setVolumetricMedium(3, 0.0004 * lerp(0.4, 1.2, saturate(pure.world.getHumidity())), 0.35 + 0.5 * mood.rain, 0)
  end
  if sun then
    local open = 1 - saturate(pure.world.getCloudShadow())
    ac.setVolumetricSun(get('Sun shafts') * open * lerp(0.6, 3, mood.haze) * byTime(1, 1.5, 0), lerp(0.7, 0.4, mood.haze), 500)
  end
  if lights then
    ac.setVolumetricLights(get('Headlight beams') * lerp(1.6, 3, mood.haze), 1, 0.3, lerp(0.3, 1, mood.haze))
  end
  pure.pp.set('pp.godrays', sun and 0.5 or 1, true)

  if cspEngine and ac.setFogBlurMult then
    -- No blur in rain: it would smear drops in front of the fog
    ac.setFogBlurMult(lerp(0.4, 1.3, mood.haze) * (1 - mood.rain))
  end
  if ac.setHeatShimmerMult then ac.setHeatShimmerMult(byTime(0.8, 0.3, 0.2) * (1 - mood.wet)) end

  local status = (cspEngine and 'CSP engine' or 'YEBIS or minimal engine')
    .. (sun and ', sun shafts' or '') .. (lights and ', headlight beams' or '')
  -- Every frame: Pure resets it to the initial text once its settings are loaded
  pure.script.ui.setString('Running', status)
end

function init_pure_script()
  pure.script.setVersion(0.52)
  pure.script.setAuthor('MrZarrar')
  pure.script.resetSettingsWithNewVersion()
  if pure.system.isHDR() then pure.pp.forceYEBISBypass() end

  local add = pure.script.ui
  add.addPage('Noctis')
  add.addStateString('Running', cspEngine and 'CSP engine' or 'YEBIS or minimal engine')
  if not hasBaseLook then add.addText('Pure base look was not found, install Pure 3.59 again') end
  add.addSliderFloat('Noctis look', 1, 0, 1.5, 'Colour and depth of Noctis over Pure. 0 turns these off for comparison')
  add.addSliderFloat('Mood', 1, 0, 1.6, 'Dark road and cars under a dramatic sky, strongest at sunset. Lower it to see more')
  add.addSliderFloat('Contrast', 1, 0.8, 1.2, 'Contrast around middle grey')
  add.addSliderFloat('Local contrast', 0.6, 0, 1.5, 'Depth of asphalt, concrete and clouds')
  add.addSliderFloat('Colour', 1, 0.6, 1.4, 'Vivid colours are changed less')
  add.addSliderFloat('Paint colour', 1, 0, 1.4, 'Keeps car paint, signs and lamps true to their colour. 0 is pastel, as Pure draws it')
  add.addSliderFloat('Warmth', 0, -1, 1, 'White balance')
  add.addSliderFloat('Natural foliage', 0.5, 0, 1, 'Moves emerald greens towards olive')
  add.addSliderFloat('Cabin light', 0.6, 0, 2, 'Lifts dark parts of the cabin only')
  add.addSliderFloat('Soft highlights', 0.7, 0, 1.5, 'Calms lamps, sun and their glare')
  add.addSeparator()
  add.addSliderFloat('Road reflections', 1, 0, 2, 'Lamps and tail lights on dry and damp roads at night. 0 also saves GPU time')
  add.addSliderFloat('Headlight reach', 1.1, 0.5, 1.5, 'Range of dynamic lights')
  add.addSliderFloat('Headlight beams', 1, 0, 2, 'Light in the air in front of lamps, needs the CSP engine')
  add.addSliderFloat('Sun shafts', 1, 0, 2, 'Sunlight in the air, needs the CSP engine')
  add.addCheckbox('Match virtual mirror', true, 'Virtual mirror goes through the same processing as the road. Off: separate mirror shader of Pure')

  if hasBaseLook then
    pureLCS__init({ style = 1, photorealistic = 0.55, softlook = 0.2, sunblinding = 0.35 })
  else
    pure.script.tools.handleExposure(2, { method = 5, target = 1.25, mix = 1, fixedexposure = 0.3, superexposure = 0.3, minimumexposure = 0.027 })
  end

  pure.pp.spice.addHDRFilter('NoctisScene', NoctisScene.folder .. 'scene_pass.lua')
end

function set_pure_script()
  if hasBaseLook then pureLCS__set() end
end

function update_pure_script(dt)
  if hasBaseLook then pureLCS__update(dt) end
  -- Reflected sky by day is far too dim for linear light otherwise
  local day = pure.mod.twilight(0)
  pure.config.set('reflections.sky.luminance', 1 + 3.5 * day ^ 4, true)
  pure.config.set('reflections.sky.gamma', 1 + 0.4 * day ^ 2, true)

  updateMood()
  updateScene()
  updatePure()
  updateAir(dt)
  pure.pp.useInternalVirtualMirrorShader(not (cspEngine and get('Match virtual mirror')))
end
