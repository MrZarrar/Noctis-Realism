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
  budget = vec4(1, 1, 1, 0), -- secondary light, bounce, fine detail, dry daylight
  jumpSerial = 0, traffic = 'none found',
  folder = scripts .. 'noctis\\',
  active = false, light = false, dim = 0, red = 1, soft = 0,
  scale = 1,                      -- from raw scene values to values with middle grey around 0.18
  sheen = 0,                      -- strength of reflections on a road
  roughness = 0.07,
  wet = vec4(0, 0, 3.5, 0),       -- how wet the road looks, strength of its mirror image, distance where the world starts
  ripples = 0.02,
  shoulder = 0.5,                 -- brightness where highlights start to be compressed
  capture = false,                -- save the next frame for tuning
  white = vec4(1, 1, 1, 0),
  low = vec4(1, 1, 1, 0),         -- tint of shade
  high = vec4(1, 1, 1, 0),        -- tint of light, w: strength of the film shoulder
  tone = vec4(1, 0, 1, 0),        -- contrast, local contrast, saturation, cabin light
  look = vec4(0, 0, 0, 0),        -- foliage, calming of blue shade, night vision
  land = vec4(0, 0, 0, 0),        -- brightness of the world in stops, share of white shine taken off paint, white balance, kept share of real colour
  sky = vec4(0, 1, 1, 0),         -- brightness in stops, contrast, saturation
  skyLow = vec4(1, 1, 1, 0),      -- colours of the sky near the horizon, w: how much of them
  skyHigh = vec4(1, 1, 1, 0),     -- overhead
  skyLit = vec4(1, 1, 1, 0),      -- on lit sides of clouds
  skyShade = vec4(1, 1, 1, 0),    -- in their shade
  air = vec4(0, 0, 1, 0),         -- amount of haze, 1 / distance, its brightness, strength of glow
  cityLow = vec4(0, 0, 0, 0),     -- light of the city at the horizon and higher up
  cityHigh = vec4(0, 0, 0, 0),
  paint = vec4(0, 0, 0, 0),       -- own sky: amount, unused, stars, aurora
  material = vec4(0, 0, 0, 0),    -- grain and stains of asphalt and concrete, height of the camera, shade below cars, bounced light
  cabin = vec4(0, 0, 0, 0),       -- shape and shade, light of the windows, film on the windscreen, 1 in a cabin
  ambient = vec4(0, 0, 0, 1),     -- colour of ambient light in the cabin, w: side of the passenger
  mist = vec4(0, 1.6, 1.2, 0),    -- low mist: density, height, height of the camera over the ground, drift
  film = vec4(0, 0, 0, 0),        -- halation, grain, time
  drift = vec4(0, 0, 0, 0),       -- wind that moves clouds, light of the moon
  tintLow = vec4(1, 1, 1, 0),     -- mood of the evening, near the horizon and overhead
  tintHigh = vec4(1, 1, 1, 0),
  sky2 = vec4(0, 0, 0, 0),        -- stars, aurora, time, rays of a low sun
  snow = vec4(0, 1, 0, 0),        -- how much has settled, its strength, spray behind cars, rainbow
  city = vec4(0, 0, 0, 0),        -- lit rooms, breathing neon, light through leaves
  spray = 0,
  morning = false,
  skyMix = vec4(0, 0, 0, 0),      -- brightness of each photograph: gold and rose dusk, clear and cloudy night
  skyTurn = vec4(1, 0, 0, 0),     -- side and turn, by chance, so evenings differ
  skyHaze = vec4(0, 0, 0, 0),
  skyTime = 0,
  camera = vec4(0, 0.13, 1, 0),   -- strength, what counts as the middle, contrast, stars of lamps
  cockpitSpeed = 1,
  skyColour = 1,
  sun = 0,                        -- strength of light spread around the sun
  sunset = 0,                     -- 1 when it is orange
  glowFrom = 2,                   -- brightness where glow starts
}

NoctisScene.skyTurn:set(os.time() % 2 * 2 - 1, os.time() % 997 / 997, 0, 0)

local mood = { snow = 0, grey = 0, night = 0, twilight = 0, overcast = 0, wet = 0, rain = 0, haze = 0 }
local cspEngine = ac.INIConfig.cspModule(ac.CSPModuleID.WeatherFX):get('PP_ENGINE', 'ENGINE', 2) == 2
local mediumOffset = vec3()
local lastStatus, lastButton, lastHue, lastLight, running = nil, nil, nil, nil, 0

local lerp, saturate, invSat = math.lerp, math.saturateN, math.lerpInvSat

-- Picks a value by time of day. In a tunnel it is night at noon
local tunnel, moodJumpSerial = 0, -1
local lastX, lastY, lastZ, lastFocus
ac.onCarJumped(-1, function (index)
  if index == ac.getSim().focusedCar then NoctisScene.jumpSerial = NoctisScene.jumpSerial + 1 end
end)
local function byTime(day, twilight, night)
  return lerp(lerp(day, night, math.max(mood.night, tunnel)), twilight, mood.twilight * (1 - tunnel))
end

-- Under tunnel lamps strong sliders crush the ceiling to black and turn walls and lines neon. In there they are held at a limit
local function calm(value, limit)
  return value > limit and lerp(value, limit, tunnel) or value
end

local soaked -- how wet roads are, nil until the first frame
local function updateMood(dt)
  local car = ac.getCar(math.max(0, ac.getSim().focusedCar))
  local open = car and car.rawAmbientOcclusion or 1
  local focus = ac.getSim().focusedCar
  if car then
    local p = car.position
    if lastX and moodJumpSerial == NoctisScene.jumpSerial and (lastFocus ~= focus or car.justJumped
        or (p.x - lastX)^2 + (p.y - lastY)^2 + (p.z - lastZ)^2 > 400) then
      NoctisScene.jumpSerial = NoctisScene.jumpSerial + 1
    end
    lastX, lastY, lastZ, lastFocus = p.x, p.y, p.z, focus
  end
  local openness = invSat(open, 0.3, 0.08)
  if moodJumpSerial ~= NoctisScene.jumpSerial then
    moodJumpSerial, tunnel = NoctisScene.jumpSerial, openness
  else
    tunnel = tunnel + (openness - tunnel) * math.min(1, dt * 1.6)
  end
  local y = pure.stellar.getSunDirection().y
  local overcast = saturate(pure.world.getOvercast())
  local fog = saturate(pure.world.getFog())
  mood.night = invSat(y, 0.02, -0.14)
  mood.twilight = invSat(y, 0.24, 0.05) * invSat(y, -0.17, -0.05) * (1 - 0.7 * overcast) * (1 - fog)
  mood.overcast = overcast * (1 - mood.night)
  mood.rain = saturate(pure.world.getRainFX_Intensity() * 2)
  -- Roads get wet within half a minute of rain and need about four to dry, so it still looks like it has rained. A session that starts
  -- in rain starts wet
  local target = saturate(math.max(pure.world.getRainFX_Wetness(), pure.world.getRainFX_Water() * 2, mood.rain))
  soaked = soaked and math.max(soaked - dt / 240, math.min(target, soaked + dt / 30)) or target
  mood.wet = soaked
  mood.haze = saturate(math.max(fog * 1.5, pure.world.getMist(), pure.world.getSmog() * 0.7, mood.rain * 0.8))
end

-- Tints for day, overcast, twilight and night
local whites = { { 1, 1, 1 }, { 1, 1, 1.01 }, { 1.01, 1, 1 }, { 1, 0.99, 1.03 } }
local lows = { { 0.955, 1, 1.06 }, { 0.95, 1, 1.06 }, { 0.88, 0.99, 1.18 }, { 0.85, 0.99, 1.19 } }
local highs = { { 1.03, 1, 0.93 }, { 1.01, 1, 0.98 }, { 1.14, 0.98, 0.78 }, { 1.05, 0.985, 0.92 } }

-- Mixes a tint and keeps its luminance at 1, so tinting never changes exposure
local function setTint(out, tints, amount, warmth)
  local c = {}
  for i = 1, 3 do
    local v = lerp(tints[1][i], tints[2][i], mood.overcast)
    c[i] = 1 + (lerp(lerp(v, tints[4][i], mood.night), tints[3][i], mood.twilight) - 1) * amount
  end
  local r, g, b = c[1] * (1 + 0.22 * warmth), c[2], c[3] * (1 - 0.3 * warmth)
  local n = 1 / (0.2126 * r + 0.7152 * g + 0.0722 * b)
  out.x, out.y, out.z = r * n, g * n, b * n
end

-- A preset multiplies sliders, they keep working on top of it
local presets = {
  -- Clean: the light and colours of Pure as they are. Next to it the other looks have crushed shade and paint like plastic
  { ['Noctis look'] = 0, ['Camera look'] = 0, ['Local contrast'] = 0, ['Film look'] = 0, ['Paint colour'] = 0, ['Mood'] = 0.833, ['Contrast'] = 0.952, ['Colour'] = 0.97 },
  {},
  { ['Noctis look'] = 0.8, ['Dreamy sky'] = 0.75, ['Atmosphere'] = 0.75, ['Low mist'] = 0.5, ['Film look'] = 0.3, ['Lamp glow'] = 0.65, ['City glow'] = 0.6, ['Ambient light'] = 0.5, ['Moonlight'] = 0.8 },
  { ['Dreamy sky'] = 1.35, ['Atmosphere'] = 1.25, ['Low mist'] = 1.9, ['Film look'] = 1.4, ['Lamp glow'] = 1.35, ['Sun glow'] = 1.35, ['Light rays'] = 1.5, ['Moonlight'] = 1.5, ['Contrast'] = 0.95 },
  { ['City glow'] = 1.7, ['Lamp glow'] = 1.25, ['Bounced light'] = 1.5, ['Contrast'] = 1.06, ['Colour'] = 1.08, ['City windows'] = 1.5, ['Ambient light'] = 1.4, ['Road reflections'] = 1.25 },
  { ['Film look'] = 1.9, ['Contrast'] = 1.08, ['Mood'] = 1.12, ['Local contrast'] = 1.15, ['Atmosphere'] = 1.15, ['Light rays'] = 1.3, ['Colour'] = 0.94 },
}
local rawGet, preset, ownLight = pure.script.ui.getValue, presets[1], {}
local function get(name)
  local v = ownLight[name] or rawGet(name)
  local k = preset[name]
  return k and v * k or v
end
local cameraAt = vec3()
-- One discovery cache for both the HDR pass and the material controls in Clean.
local hasTraffic, discover = pcall(dofile, NoctisScene.folder .. 'traffic.lua')
if hasTraffic then NoctisScene.discover = discover end
local hasPaint, paint = pcall(dofile, NoctisScene.folder .. 'paint.lua')

local function updatePaint(s)
  local amount = rawGet('Other car paint')
  if s.light then
    if amount > 0 and s.discover then
      ac.getCameraPositionTo(cameraAt)
      s.found, s.traffic = s.discover(ac.getSim(), cameraAt, s.jumpSerial, nil, true)
    else
      s.found, s.traffic = nil, amount > 0 and 'disabled' or 'none found'
    end
  end
  s.paintStatus = paint(ac.getSim(), s.found, amount)
end

-- Colour of distant haze under each photograph of the sky: gold and rose dusk, clear and cloudy night
local hazes = { { 0.1045, 0.0290, 0.0045 }, { 0.1452, 0.0272, 0.0130 }, { 0.0205, 0.0118, 0.0133 }, { 0.0158, 0.0097, 0.0087 } }

-- Dusk and night have their own sky: photographs of clouds get dark and grey there. By day Pure's photographs stay
local weather = ac.getConditionsSet and ac.getConditionsSet()
local function isSnow(type) return type and type >= 9 and type <= 14 and 1 or 0 end

-- Moods of an evening, near the horizon and overhead: as photographed, pink haze, deep red, purple storm, amber, blue hour. Fourth number:
-- how much of the photographed colour goes
local evenings = {
  { { 1, 1, 1 }, { 1, 1, 1 } },
  { { 1.18, 0.86, 1.30 }, { 1.22, 0.86, 1.16 } },
  { { 1.24, 0.72, 0.68 }, { 1.28, 0.74, 0.84 } },
  { { 1.04, 0.78, 1.55 }, { 0.92, 0.80, 1.34 } },
  { { 1.12, 1.06, 0.58 }, { 1.04, 1.02, 0.88 } },
  { { 0.52, 0.98, 2.10, 0.82 }, { 0.28, 0.84, 2.75, 0.94 } },
}
local chance = os.time() % 7
local tonight = ({ 1, 2, 3, 6, 4, 5, 6 })[chance + 1]
local settled, flash, nextFlash, flashFor = nil, 0, 12, 0

local function updateWeather(dt, y)
  local s = NoctisScene
  -- Snow settles within five minutes and melts in about eight. A session that starts in snow starts white
  settled = settled and math.max(settled - (mood.snow > 0.1 and 0 or dt / 480), math.min(1, settled + mood.snow * dt / 300)) or mood.snow
  settled = math.max(0, settled)
  s.spray = get('Spray') * math.max(mood.wet * (0.35 + 0.65 * mood.rain), 0.55 * settled)
  -- A rainbow needs drops in the air and a sun that is out, not too high
  local bow = get('Rainbow') * mood.wet * (1 - mood.rain) * (1 - mood.snow) * (1 - settled) * (1 - mood.overcast) * invSat(y, 0.02, 0.12) * invSat(y, 0.68, 0.55)
  s.snow:set(settled * math.min(1, get('Settling snow')), math.min(1.2, get('Settling snow')), s.spray, 0.11 * bow)
  -- Lightning in thunderstorms: two short flashes, then at least twelve seconds of nothing
  local storm = weather and get('Lightning') * math.max(weather.currentType <= 2 and 1 - (weather.transition or 0) or 0, weather.upcomingType <= 2 and (weather.transition or 0) or 0) or 0
  nextFlash = nextFlash - dt
  if nextFlash < 0 then
    nextFlash, flashFor = 12 + math.random() * 26, storm > 0.05 and 0.7 or 0
    s.skyTurn.w = math.random() * 6.28
  end
  flashFor = math.max(0, flashFor - dt)
  local at = 0.7 - flashFor
  flash = flashFor > 0 and math.max(math.exp(-at * 9) * 0.7, at > 0.38 and math.exp(-(at - 0.38) * 7) or 0) or 0
  s.skyTurn.z = flash * storm
end

local function updateSky(dt)
  local s = NoctisScene
  local y = pure.stellar.getSunDirection().y
  if weather and ac.getConditionsSetTo then
    ac.getConditionsSetTo(weather)
    mood.snow = lerp(isSnow(weather.currentType), isSnow(weather.upcomingType), saturate(weather.transition or 0))
  end
  mood.grey = saturate(math.max(pure.world.getOvercast(), mood.rain, mood.haze)) * (1 - mood.snow)
  local dreamy, aurora = get('Dreamy sky'), get('Aurora')
  local dusk = invSat(y, -0.22, -0.06)
  s.skyTime = (s.skyTime + dt) % 36000
  -- Gold while the sun goes down, rose and violet after it, then night
  local rose, late, cloudy = invSat(y, -0.03, -0.12), invSat(y, -0.04, -0.2), lerp(mood.grey, 0.25, mood.snow)
  -- Clouds come and go on a clear night
  cloudy = math.max(cloudy, 0.46 + 0.2 * math.sin(s.skyTime / 210))
  s.morning = ac.getSim().timeHours < 12
  local wind = math.abs((s.skyTime / 1100 + 0.5) % 2 - 1) - 0.5
  s.drift:set(wind * 0.9, wind * 0.5, get('Moonlight') * (1 - dusk) * invSat(pure.stellar.getMoonDirection().y, -0.02, 0.12) * (0.25 + 0.75 * ac.getMoonFraction()) * (1 - 0.5 * mood.grey), get('Living clouds'))
  -- Mornings are cooler and clearer than evenings: more pink and blue, less orange
  local choice = math.floor(rawGet('Evening mood') + 0.5)
  local t = evenings[s.morning and 1 or choice == 0 and tonight or math.min(choice, #evenings)]
  local strong = math.min(1, dreamy)
  for i, out in ipairs({ s.tintLow, s.tintHigh }) do
    local a, m = t[i], s.morning and ({ { 0.92, 0.98, 1.55 }, { 0.62, 0.90, 1.45 } })[i] or { 1, 1, 1 }
    local red, green, blue = lerp(1, a[1], strong) * m[1], lerp(1, a[2], strong) * m[2], lerp(1, a[3], strong) * m[3]
    out:set(red, green, blue, (a[4] or 0) * strong)
  end
  local bright = 2 ^ (-0.7 * (get('Mood') - 1))
  local lit = dusk * bright * lerp(1, 0.4, late) * (1 - 0.45 * mood.grey)
  local dark = (1 - dusk) * bright
  s.skyMix:set(lit * (1 - rose), lit * rose, dark * (1 - cloudy), dark * cloudy)
  s.skyColour = ((0.45 + 0.55 * dreamy) * (1 - 0.35 * dusk * mood.grey)) * lerp(1, s.morning and 0.72 or 1, dusk)
  local everyNight = get('Aurora every night')
  -- Clean has the photographed sky while the sun goes down, and the dark sky of Pure at night
  local share = get('Noctis look') > 0 and math.min(1, get('Noctis look')) or invSat(y, -0.25, -0.15)
  s.paint:set(math.min(1, dreamy * 2) * share * invSat(y, 0.03, -0.035), 0, 0, 0)
  local low = invSat(y, -0.03, 0.03) * invSat(y, 0.5, 0.2) * (1 - mood.overcast) * (1 - 0.6 * mood.rain)
  s.sky2:set((1 - dusk) * (1 - 0.8 * mood.grey), aurora * (everyNight and 1 or mood.snow) * (1 - dusk) * (1 - (everyNight and 0.25 or 0.7) * mood.grey),
    s.skyTime, get('Light rays') * low * (0.35 + 0.65 * mood.twilight) * (0.7 + 0.6 * mood.haze))
  updateWeather(dt, y)
  local m, h = s.skyMix, {}
  -- Haze of dusk takes the mood of the evening like the sky does
  for i = 1, 3 do h[i] = hazes[1][i] * m.x + hazes[2][i] * m.y end
  local grey, low = 0.2126 * h[1] + 0.7152 * h[2] + 0.0722 * h[3], s.tintLow
  h[1], h[2], h[3] = lerp(h[1], grey, low.w) * low.x, lerp(h[2], grey, low.w) * low.y, lerp(h[3], grey, low.w) * low.z
  for i = 1, 3 do h[i] = h[i] + hazes[3][i] * m.z + hazes[4][i] * m.w end
  s.skyHaze:set(h[1], h[2], h[3], s.paint.x)
end

-- Colours of the sky by day, under clouds, at twilight and at night, and how much of them. Real skies get these colours at the best
-- hours of the year, here they come every day
local skyColours = {
  skyLow = { { 1.55, 0.90, 0.80 }, { 1.42, 0.90, 0.90 }, { 1.80, 0.76, 0.60 }, { 1.40, 0.80, 0.98 } },
  skyHigh = { { 0.62, 0.88, 1.75 }, { 0.88, 0.88, 1.42 }, { 1.05, 0.76, 1.50 }, { 0.70, 0.82, 1.62 } },
  skyLit = { { 1.45, 0.95, 0.74 }, { 1.42, 0.94, 0.80 }, { 1.40, 0.90, 0.78 }, { 1.42, 0.90, 0.88 } },
  skyShade = { { 0.72, 0.98, 1.36 }, { 0.76, 0.96, 1.34 }, { 0.80, 0.90, 1.38 }, { 0.80, 0.94, 1.26 } },
}
local skyAmounts = { 0.1, 0.18, 0.35, 0.4 }
local skyKept = { 0.9, 0.5, 0.35, 0 }

local function byMood(t, i)
  local v = lerp(i and t[1][i] or t[1], i and t[2][i] or t[2], mood.overcast)
  return lerp(lerp(v, i and t[4][i] or t[4], mood.night), i and t[3][i] or t[3], mood.twilight)
end

-- Pure 3.59 uses milliseconds for the second timer. Guard against idle
-- time at the limiter by requiring a drop in actual throughput as well.
local level, pressure, gpuMs, slow, recovery, warmup = 0, 0, nil, 0, 0, 3
local budgetJump, budgetFrame, capped = -1, -1, 0
local recording, record = pcall(dofile, NoctisScene.folder .. 'recorder.lua')
local recordErrors = 0
local function updateBudget()
  local sim, s = ac.getSim(), NoctisScene
  local enabled = rawGet('Hold 60 FPS') ~= 0 and get('Noctis look') > 0
  local jumped = budgetJump ~= s.jumpSerial
  if jumped or not enabled then
    budgetJump, level, slow, recovery, warmup, capped = s.jumpSerial, 0, 0, 0, 3, 0
    if jumped then pressure, gpuMs = 0, nil end
  end
  if budgetFrame ~= sim.frame then
    budgetFrame = sim.frame
    local dt, fps = sim.dt, sim.fps or 0
    local cpu, ms = ac.getPerformanceCPUAndGPUTime()
    if sim.isPaused or not (dt > 0 and dt < 0.08 and fps > 0 and ms and ms > 0 and ms < 65) then
      slow, recovery, warmup, gpuMs, capped = 0, 0, math.max(warmup, 1), nil, 0
    else
      gpuMs = lerp(gpuMs or ms, ms, math.min(1, dt * 3))
      if enabled then
        warmup = math.max(0, warmup - dt)
        if warmup == 0 then
          slow = gpuMs > 17.1 and fps < 58.5 and slow + dt or 0
          recovery = gpuMs < 15.4 and fps >= 59 and recovery + dt or 0
          -- Some limiters can leave the timer near 16.67 even at low
          -- load. Try a single step back after a longer stable interval.
          capped = fps >= 59.5 and gpuMs < 16.9 and capped + dt or 0
          if slow >= 1.5 and level < 3 then
            level, slow, warmup, capped = level + 1, 0, 1, 0
          elseif (recovery >= 8 or capped >= 30) and level > 0 then
            level, recovery, warmup, capped = level - 1, 0, 2, 0
          end
        end
      end
    end
    local step = math.clampN(dt, 0, 0.04) * 1.25
    pressure = pressure + math.clampN(level - pressure, -step, step)
    if recording and not pcall(record, sim, s, cpu, ms, level) then
      recordErrors = recordErrors + 1
      if recordErrors >= 3 then
        recording = false
        ac.log('Noctis Realism: frame recorder disabled for this session')
      end
    end
  end
  s.budget:set(saturate(1 - pressure), saturate(2 - pressure), saturate(3 - pressure),
    byTime(1, 0, 0) * (1 - mood.overcast) * (1 - saturate(math.max(mood.wet, mood.rain, s.snow.x) * 5)))
  pure.script.ui.setString('GPU', string.format('%s  %s', enabled and ('Level ' .. level) or 'Off',
    gpuMs and string.format('%.1f ms', gpuMs) or 'waiting'))
end

local function updateScene()
  local s = NoctisScene
  local amount = get('Noctis look')
  -- Without the look only the sky of dusk, red tail lights and a darker cabin are left to draw
  s.light, s.dim, s.red = amount <= 0, ac.isInteriorView() and math.min(0, get('Cabin light')) or 0, get('Red tail lights')
  -- Eyes on the road: from about 80 km/h on the cabin goes slowly out of focus
  local own = ac.getCar(math.max(0, ac.getSim().focusedCar))
  s.soft = ac.isInteriorView() and own and get('Cabin blur') * invSat(own.speedKmh, 80, 240) or 0
  s.active = amount > 0 or s.dim < 0 or s.red > 0 or s.paint.x > 0.01 or s.soft > 0.02

  -- Pure multiplies linear values by 45, applies the sRGB curve and then exposure. In linear light it is exposure ^ 2.4
  s.scale = 0.45 / 0.01 * math.clampN(pure.exposure.getValue(), 0.005, 2) ^ 2.4
  if s.light then return end

  -- Dry asphalt is matte: only a trace of strong lamps, near the horizon. On a wet road SSLR of CSP does most of the work
  s.sheen = get('Road reflections') * byTime(0, 0.1, 0.24) * lerp(0.18, 1.8, math.min(1, mood.wet * 2)) * (1 - invSat(mood.wet, 0.5, 0.95))
  -- In full rain wet.fx already mirrors the same lamps, sharper, so this pass is skipped
  if s.sheen < 0.02 then s.sheen = 0 end
  s.sheen = s.sheen * s.budget.x
  s.sky2.w = s.sky2.w * s.budget.x
  s.roughness = lerp(0.07, 0.03, mood.wet)

  setTint(s.white, whites, amount, get('Warmth'))
  setTint(s.low, lows, amount, 0)
  setTint(s.high, highs, amount, 0)
  s.high.w = math.min(1, 1.3 * get('Soft highlights'))
  -- By day sunlit surfaces need the room. At night lamps have to be the brightest thing in the picture, or everything looks flat
  s.shoulder = byTime(0.5, 0.55, 0.5)
  s.tone:set(
    calm(get('Contrast') + amount * byTime(0.06, 0.16, 0.16), 1.02),
    calm(byTime(0.3, 0.45, 0.6) * get('Local contrast'), 0.35), -- too much of this by day makes a game look like a filter
    calm(get('Colour') * (1 + amount * byTime(0.06, 0.18, 0.08)), 0.92),
    get('Cabin light') < 0 and get('Cabin light') or get('Cabin light') * byTime(2.7, 2.7, 0.5))
  s.look:set(get('Natural foliage') * (1 - 0.7 * mood.night), math.min(1, amount) * byTime(0.15, 0.3, 0.1), 0.35 * amount * math.max(mood.night, tunnel), get('Car shine') * math.min(1, amount) * byTime(0, 0.5, 1))

  -- These were tuned on frames captured in the game with tools/preview_frame.py. Pure leaves dusk and rain very dark, so the world
  -- needs light there. Mood above 1 takes it away again
  local darker = 1.3 * (get('Mood') - 1)
  s.land:set(amount * (byTime(-0.1, -0.02, 0.2) + 1.32 * mood.overcast + 0.5 * mood.rain * (1 - mood.night)) - darker + 0.55 * amount * tunnel, math.min(0.95, 0.85 * get('Paint colour') * lerp(byTime(0.45, 0.1, 0.35), 0.75, mood.wet * mood.night)),
    0.5 * get('White balance') * math.min(1, amount) * lerp(mood.night + 0.6 * (1 - mood.night) * (1 - mood.twilight), 1.25, tunnel),
    math.min(1, 0.45 * get('Paint colour')))
  s.sky:set(amount * (byTime(-0.12, 0.18, 0) - 0.1 * mood.overcast) - 0.5 * darker, 1 + amount * byTime(0.28, 0.4, 0.2),
    get('Colour') * (1 + amount * byTime(0.1, 0.45, 0.1)), byTime(1.03, 1.05, 1.08))

  for key, t in pairs(skyColours) do s[key]:set(byMood(t, 1), byMood(t, 2), byMood(t, 3), 0) end
  s.skyHigh.w = byMood(skyKept)
  s.skyLow.w = (1 - s.paint.x) * math.min(0.95, byMood(skyAmounts) * get('Dreamy sky') * math.min(1, amount))

  -- Wet look: puddles and damp asphalt while it rains and until the road has dried, on top of the water RainFX draws. Otherwise dry
  -- Wipers are missing in the depth of the game: from the seat reflections would be painted over them while it rains
  local wish = ac.isInteriorView() and mood.rain > 0.02 and 0 or get('Wet look')
  s.wet:set(wish > 0 and saturate(0.85 * mood.wet * wish) or 0, math.min(1.4, 0.7 * wish),
    ac.isInteriorView() and 3.5 or 1.2, 0)
  ac.getCameraPositionTo(cameraAt)
  s.material:set(get('Surface detail') * math.min(1, amount) * s.budget.z, cameraAt.y % 900, get('Shade under cars') * byTime(0.45, 0.6, 0.55), get('Bounced light') * s.budget.y * byTime(1, 1.2, 1.4))
  -- Mist comes with cool air: at dawn, dusk and night, and most of all on a road that has just been rained on
  s.mist:set(get('Low mist') * math.min(1, amount) * byTime(0, 0.012, 0.010) * (1 + 1.6 * mood.wet * (1 - mood.rain)) * (1 - 0.7 * mood.rain) + get('Low mist') * 0.006 * mood.wet * (1 - mood.rain),
    1.7, 1.25, s.skyTime * 0.0011 % 96)
  local film = calm(get('Film look'), 0.5)
  s.film:set(film * 1.5, film * 0.045, s.skyTime * 24 % 97 - s.skyTime * 24 % 1, s.skyTime)
  s.city:set(get('City windows') * mood.night, 0.8 * math.min(1, get('City windows')) * math.max(mood.night, mood.twilight), 0.5 * math.min(1, amount) * (1 - mood.night) * (1 - mood.twilight) * (1 - mood.overcast), math.min(1, amount) * math.max(0.9 * mood.twilight, 0.62 * mood.overcast, 0.2 * (1 - mood.night)))
  local look = calm(get('Camera look') * math.min(1, amount), 0.35)
  s.camera:set(look, byTime(0.13, 0.095, 0.06), byTime(1.40, 1.45, 1.62), 2.2 * get('Lamp stars') * math.min(1, amount) * math.max(mood.night, 0.7 * mood.twilight))
  local cabin, inside = get('Cabin realism') * math.min(1, amount), ac.isInteriorView()
  s.cabin:set(cabin * byTime(0.85, 0.95, 0.8), cabin * byTime(0.25, 1.9, 2.6), get('Windscreen film') * math.min(1, amount), inside and 1 or 0)
  local glow, hue = get('Ambient light') * byTime(0, 0.012, 0.075), get('Ambient colour') * 6
  local function channel(at) return (0.04 + 0.96 * saturate(math.abs((hue + at) % 6 - 3) - 1)) ^ 1.6 * glow end
  s.ambient.x, s.ambient.y, s.ambient.z = channel(0), channel(4), channel(2)
  s.ripples = 0.012 + 0.03 * mood.rain

  -- Haze thickens with weather. By day it carries the blue of the sky, at night the light of the city and traffic
  local haze = get('Atmosphere') * math.min(1, amount)
  s.air:set(math.min(0.9, haze * (byTime(0.34, 0.34, 0.26) + 0.05 * mood.overcast + 0.25 * mood.haze)),
    1 / lerp(byTime(1500, 1200, 700), 350, mood.haze), byTime(0.95, 1.05, 1.1), get('Lamp glow') ^ 1.5 * byTime(0.008, 0.011, 0.012))
  s.glowFrom = byTime(14, 10, 10)
  s.sun = get('Sun glow') * amount * invSat(pure.stellar.getSunDirection().y, -0.06, 0.02) * (1 - mood.overcast) * (1 - 0.8 * mood.haze) * byTime(0.55, 1, 0)
  s.sunset = mood.twilight
  local city = 1.05 * get('City glow') * amount * mood.night * (0.75 + 0.5 * math.max(mood.haze, saturate(pure.world.getOvercast())))
  s.cityLow:set(0.054 * city, 0.033 * city, 0.0165 * city, 0)
  s.cityHigh:set(0.0072 * city, 0.0078 * city, 0.0135 * city, 0)
end

-- Relative values: sliders in Pure Config keep working on top of these. Pure's base look sets other keys, those are left to it
local function updatePure()
  local amount = math.min(get('Noctis look'), 1)
  local function set(key, value)
    pure.config.set(key, 1 + (value - 1) * amount, true)
  end
  local clear = 1 - mood.overcast
  -- Reduce uniform fill on clear days.
  set('light.ambient_radiosity.level', 1 - 0.10 * NoctisScene.budget.w)
  set('light.sun.saturation', byTime(1.02, 0.75, 1))
  set('light.sky.saturation', byTime(1.08, 1.15, 0.9))
  set('light.directional_ambient.saturation', byTime(1, 1.2, 1))
  set('clouds_render.shadows_strength', lerp(1, 1.15, clear))
  -- Photographs of skies: Pure's base look calms them down, here they get their full depth back
  set('clouds2D.contrast', byTime(1.18, 1.22, 1.1))
  set('clouds2D.brightness', byTime(1.0, 1.1, 1.15))
  set('cloudsRM.contrast', byTime(1.12, 1.15, 1.05))
  set('cloudsRM.backlit', byTime(1.1, 1.4, 1))
  set('cloudsRM.saturation', byTime(1, 1.12, 0.85))
  set('reflections.level', lerp(byTime(1.0, 1.05, 1.12), 1.35, mood.wet))
  set('reflections.saturation', byTime(1, 1.06, 1.08))
  -- Even light from everywhere takes the shade from under cars and makes them float, so there is no general lift of the night here
  set('nlp.level', byTime(1, 1, 1.15))
  set('vao.amount', 1.15)
  set('csp_lights.emissive', byTime(1, 1, 0.92))
  -- Screens turn themselves down a little in the dark, the way they do in real cars
  local screens = get('Screen brightness')
  pure.config.set('csp_lights.displays', lerp(1, byTime(1, 0.9, 0.7), amount) * screens, true)
  pure.config.set('csp_lights.range', get('Headlight reach') * (0.92 + 0.08 * NoctisScene.budget.z), true)

  -- Glowing parts light what is next to them. In a cabin those are the screens and the ambient strips of the car, a few centimetres from
  -- the doors: at the strength that suits tail lights they flood pillars, wheel and gauges with blue. The sun drowns them
  local glow = ac.isInteriorView() and get('Strip glow') ^ 3 * byTime(1, 1.5, 2) or byTime(0.05, 0.4, 0.8)
  pure.config.set('csp_lights.true_emissive', lerp(1, glow, ac.isInteriorView() and 1 or amount), true)
end

-- Without the CSP engine (YEBIS chosen, triple screens or VR) CSP reports volumetrics as unavailable, and Pure's own rays remain
local function updateAir(dt)
  local budget = NoctisScene.budget
  local sun = cspEngine and ac.isNativeVolumetricSunAvailable and ac.isNativeVolumetricSunAvailable()
  local lights = cspEngine and ac.isNativeVolumetricLightsAvailable and ac.isNativeVolumetricLightsAvailable()
  if sun or lights then
    -- Air drifts slowly, so shafts and beams are alive without looking like smoke
    mediumOffset.x, mediumOffset.y, mediumOffset.z = mediumOffset.x + dt * 0.9, mediumOffset.y - dt * 4 * mood.rain, mediumOffset.z + dt * 0.5
    ac.setVolumetricMediumOffset(mediumOffset)
    ac.setVolumetricMedium(3, byTime(0.0005, 0.0007, 0.0012) * lerp(0.6, 1.2, saturate(pure.world.getHumidity())), 0.35 + 0.5 * mood.rain, 0)
  end
  if sun then
    local open = 1 - saturate(pure.world.getCloudShadow())
    ac.setVolumetricSun(get('Sun shafts') * budget.z * open * lerp(0.6, 3, mood.haze) * byTime(0.8, 0.45, 0), lerp(0.7, 0.4, mood.haze), 500)
  end
  if lights then
    -- Stay above CSP's 0.5 high-beam cutoff throughout the fade.
    local range = lerp(0.7, 1, mood.haze)
    range = lerp(0.51, range, 0.3 * budget.x + 0.4 * budget.y + 0.3 * budget.z)
    ac.setVolumetricLights(get('Headlight beams') * lerp(2.4, 3, mood.haze), 1, 0.35, range)
  end
  pure.pp.set('pp.godrays', sun and 0.5 or 1, true)

  if cspEngine and ac.setFogBlurMult then
    -- No blur in rain: it would smear drops in front of the fog
    ac.setFogBlurMult(lerp(0.4, 1.3, mood.haze) * (1 - mood.rain))
  end
  if ac.setHeatShimmerMult then ac.setHeatShimmerMult(budget.x * byTime(0.8, 0.3, 0.2) * (1 - mood.wet)) end

  local status = (cspEngine and 'CSP engine' or 'YEBIS or minimal engine')
    .. (sun and ', sun shafts' or '') .. (lights and ', headlight beams' or '')
  -- Every frame: Pure resets it to the initial text once its settings are loaded
  pure.script.ui.setString('Running', status)
  pure.script.ui.setString('Traffic', NoctisScene.traffic .. (NoctisScene.paintStatus or ''))
  if status ~= lastStatus then
    lastStatus = status
    ac.log('Noctis Realism 3.8.0-beta: ' .. status)
  end
end

function init_pure_script()
  pure.script.setVersion(3.7) -- settings schema only, keep saved sliders
  pure.script.setAuthor('MrZarrar')
  pure.script.resetSettingsWithNewVersion()
  if pure.system.isHDR() then pure.pp.forceYEBISBypass() end

  local add = pure.script.ui
  add.addPage('Noctis')
  add.addStateString('GPU', 'Level 0  waiting')
  add.addSliderInteger('Hold 60 FPS', 1, 0, 1, '1 fades costly effects during sustained GPU slowdowns. 0 keeps full detail')
  add.addStateString('Traffic', 'none found')
  add.addStateString('Running', 'CSP engine, sun shafts, headlight beams')
  if not hasBaseLook then add.addText('Pure base look was not found, install Pure 3.59 again') end
  add.addRadioButtons('Style', 1, 'Clean,As set,Natural,Dreamy,Tokyo Night,Cinematic')
  add.addSliderFloat('Noctis look', 1.15, 0, 2, 'Colour and depth of Noctis over Pure. 0 turns these off for comparison')
  add.addSliderFloat('Camera look', 0.71, 0, 1.6, 'As if filmed: black shade, lamps and sunlight that burn out, strong colours. 0 is how eyes see it')
  add.addSliderFloat('Chase camera', 1.59, 0, 2, 'Camera behind the car: how much it feels acceleration, braking, corners and speed. 0 is a fixed one')
  add.addSliderFloat('Cockpit speed', 2, 0, 2, 'Speed felt from the cockpit: the view widens and the world streaks past. 0 is off')
  add.addSliderFloat('Head camera', 1, 0, 2.5, 'From the cockpit: how much your head drifts, nods and leans. 0 is off')
  add.addSliderFloat('Speed shake', 1, 0, 2.5, 'From the cockpit: vibration that grows with speed, and harder hits over bumps. 0 is off')
  add.addSliderFloat('Phone lens', 0.5, 0.4, 2, 'Passenger view: zoom of the phone. 0.5 is the wide lens, 1 the normal one')
  add.addSliderFloat('Phone height', 0, -15, 20, 'Passenger view: higher or lower, in centimetres')
  add.addSliderFloat('Phone forward', 0, -30, 20, 'Passenger view: closer to the dashboard or back, in centimetres')
  add.addSliderFloat('Phone turn', 0, -40, 40, 'Passenger view: higher turns to the driver, lower to the road')
  add.addSliderFloat('Phone tilt', 0, -15, 15, 'Passenger view: up shows more road, down more of the dashboard')
  add.addSliderFloat('Lamp stars', 0, 0, 3, 'Small stars around lamps, as a lens draws them')
  add.addSliderFloat('Wet look', 0.5, 0, 2, 'Puddles and damp asphalt in rain and until the road has dried. Only looks, grip does not change. 0 leaves it to the game')
  add.addSliderFloat('Surface detail', 0.58, 0, 2, 'Grain, relief and stains of asphalt and concrete on any map')
  add.addSliderFloat('Bounced light', 0.54, 0, 2.5, 'Lit walls, tail lights and signs light what is next to them')
  add.addSliderFloat('Car shine', 1.3, 0, 2.5, 'Lamps slide over the paint of all cars, yours too')
  add.addSliderFloat('Other car paint', 1, 0, 1, 'Sharper highlights and stronger reflections at panel edges on other cars and traffic. Works in Clean. 0 restores original materials')
  add.addSliderFloat('Shade under cars', 1, 0, 1.6, 'Traffic stands on the road in place of floating')
  add.addSliderFloat('Mood', 1.2, 0, 2, 'Higher is darker and more dramatic, lower shows more')
  add.addSliderFloat('Atmosphere', 1.34, 0, 2.6, 'Haze that separates near from far and carries light')
  add.addSliderFloat('Dreamy sky', 1.26, 0, 1.8, 'Photographed skies at dusk and at night, higher is more colourful. 0 is the plain sky')
  add.addSliderFloat('Living clouds', 1.57, 0, 2, 'Clouds of dusk and night move, form and dissolve. 0 holds them still')
  add.addSliderInteger('Evening mood', 3, 0, 6, 'Colour of sunsets. 0 by chance, 1 as photographed, 2 pink haze, 3 deep red, 4 purple storm, 5 amber, 6 blue hour')
  add.addSliderFloat('Moonlight', 1.32, 0, 3, 'Light and a faint ring around the moon, and clouds that it lights')
  add.addSliderFloat('Light rays', 1, 0, 3, 'Rays of a low sun between buildings and trees')
  add.addSliderFloat('Aurora', 1.06, 0, 2, 'Northern lights at night while it snows')
  add.addCheckbox('Aurora every night', false, 'Also without snow')
  add.addSliderFloat('City glow', 1.18, 0, 5, 'Amber horizon and violet night sky. 0 for tracks in the wild')
  add.addSliderFloat('City windows', 0.36, 0, 2, 'Lit rooms in distant dark buildings, and neon signs that breathe')
  add.addSliderFloat('Spray', 1, 0, 2.5, 'Water that cars throw up behind them, lit by their lamps')
  add.addSliderFloat('Settling snow', 1, 0, 1.2, 'Snow stays on roads, barriers and roofs. Only looks, grip does not change')
  add.addSliderFloat('Lightning', 1, 0, 2, 'Flashes in thunderstorms. 0 for none')
  add.addSliderFloat('Rainbow', 1, 0, 3, 'After rain, when the sun comes out')
  add.addSliderFloat('Low mist', 1, 0, 3, 'Drifting mist on the ground at dawn, dusk and night, and after rain. Lamps light it')
  add.addSliderFloat('Film look', 0.8, 0, 2, 'Red halation around lamps, fine grain and slightly darker corners')
  add.addSliderFloat('Lamp glow', 0.32, 0, 6, 'Halos around street lamps, headlights and tail lights')
  add.addSliderFloat('Contrast', 1.05, 0.6, 1.6, 'Contrast around middle grey')
  add.addSliderFloat('Local contrast', 1.3, 0, 3, 'Depth of asphalt, concrete and clouds')
  add.addSliderFloat('Colour', 1.03, 0, 2, 'Vivid colours are changed less')
  add.addSliderFloat('Paint colour', 1.02, 0, 1.4, 'Takes white shine off car paint under lamps, so yellow stays yellow. 0 is how the game draws it')
  add.addSliderFloat('White balance', 0.79, 0, 1.8, 'How far eyes get used to orange street light. 0 leaves everything orange')
  add.addSliderFloat('Warmth', 0.11, -1, 1, 'White balance')
  add.addSliderFloat('Natural foliage', 0.5, 0, 1, 'Moves emerald greens towards olive and keeps plants from turning lime when Colour is high')
  add.addSliderFloat('Cabin realism', 1.27, 0, 2, 'Light of the windows shapes the cabin: passing lamps, sunsets, shade in seams and footwells')
  add.addSliderFloat('Ambient light', 0, 0, 3, 'Coloured light strips in dashboard, doors and footwells at dusk and night. 0 for cars without')
  add.addSliderFloat('Ambient colour', 0.75, 0, 1, 'Red 0, amber 0.08, green 0.33, ice blue 0.55, blue 0.66, violet 0.75, pink 0.9')
  add.addSliderFloat('Windscreen film', 1.23, 0, 3, 'Traces of dust and wipers that catch lamps and the sun')
  add.addSliderFloat('Cabin light', 0, -4, 2, 'Above 0 lifts the dark parts of the cabin. Below 0 darkens all of it, for white leather at night')
  add.addSliderFloat('Cabin blur', 0.07, 0, 2, 'At speed the cabin goes slightly out of focus, as if your eyes are on the road. 0 is off')
  add.addSliderFloat('Red tail lights', 1, 0, 1, 'Keeps bright tail lights red in the style Clean. Pure turns them orange and yellow')
  add.addSliderFloat('Screen brightness', 1, 0.2, 4, 'Digital dashboards and screens of the car')
  add.addSliderFloat('Strip glow', 0.1, 0, 1, 'Glow of the light strips a car has in its dashboard and doors')
  add.addSliderFloat('Soft highlights', 0.7, 0, 1.5, 'Calms lamps, sun and their glare')
  add.addSeparator()
  add.addSliderFloat('Road reflections', 1.17, 0, 2, 'Lamps and tail lights on dry and damp roads at night. 0 also saves GPU time')
  add.addSliderFloat('Headlight reach', 1.01, 0.5, 1.5, 'Range of dynamic lights')
  add.addSliderFloat('Headlight beams', 1.48, 0, 2, 'Light in the air in front of lamps, needs the CSP engine')
  add.addSliderFloat('Sun glow', 0.63, 0, 3, 'Light spread around the sun, orange when it is low')
  add.addSliderFloat('Sun shafts', 0.81, 0, 2, 'Sunlight in the air, needs the CSP engine')
  add.addCheckbox('Capture frame for tuning', false, 'Each click saves the current picture with real light and depth on this PC, about 15 MB')
  add.addCheckbox('Clouds in clear weather', true, 'Photographed clouds in place of an empty or flat grey sky, also in rain. Takes effect after a restart of the session')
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

-- Offsets for the film curve of Pure's base look, which it offers to filter scripts. Its toe turns shade under bridges into black, and
-- its AgX part takes colour from paint
local curve = { custom_tonemapping = { values = { c = 0, gain = 0, agx_mix = 0 } } }

-- Pure's sky for Clear is nearly empty, and overcast, rain and snow share a flat grey one. They get photographs of scattered and of storm
-- clouds, which have their own sunset, twilight and night versions. Only the sky changes, weather stays as the server wants it
local skiesReady = false
local betterSkies = {
  Clear = 'ScatteredClouds', OvercastClouds = 'Squalls', Drizzle = 'Squalls', HeavyDrizzle = 'Squalls', Rain = 'Squalls', HeavyRain = 'Squalls',
  Thunderstorm = 'Squalls', HeavyThunderstorm = 'Squalls', Snow = 'Squalls', HeavySnow = 'Squalls', Sleet = 'Squalls', HeavySleet = 'Squalls'
}
local function assignSkies()
  if skiesReady or not PURE__2DCLOUDS_get_weather or not PURE__2DCLOUDS_duplicate_weather then return end
  for _, name in ipairs({ 'ScatteredClouds', 'Squalls', 'Clear' }) do
    local w = PURE__2DCLOUDS_get_weather(name)
    if not w or not w.sections or #w.sections == 0 then return end
  end
  skiesReady = true
  if not get('Clouds in clear weather') then return end
  for name, from in pairs(betterSkies) do
    local to = PURE__2DCLOUDS_get_weather(name)
    if to and to.sections then
      table.clear(to.sections)
      PURE__2DCLOUDS_duplicate_weather(from, name)
    end
  end
  if PURE__2DCLOUDS_doInstantFade then PURE__2DCLOUDS_doInstantFade() end
  ac.log('Noctis Realism: photographed clouds in all weather')
end

-- Each car keeps its own ambient light. Sliders cannot be moved from here without locking them, so the kept values take their place until
-- somebody moves one. Pure loads its settings some seconds after the start, changes count from 20 seconds on
local kept
local function rememberAmbient(dt)
  running = running + math.min(dt, 0.1)
  local hue, light = rawGet('Ambient colour'), rawGet('Ambient light')
  if not kept then
    kept = ac.storage({ hue = -1, light = -1 }, 'noctis_' .. (ac.getCarID(0) or '') .. '_')
    if kept.hue >= 0 then ownLight['Ambient colour'], ownLight['Ambient light'] = kept.hue, kept.light end
  end
  if running > 20 then
    if lastHue and math.abs(hue - lastHue) > 1e-3 then kept.hue, ownLight['Ambient colour'] = hue, hue end
    if lastLight and math.abs(light - lastLight) > 1e-3 then kept.light, ownLight['Ambient light'] = light, light end
    -- Both are kept as soon as one was changed
    if kept.hue >= 0 and kept.light < 0 then kept.light, ownLight['Ambient light'] = light, light end
    if kept.light >= 0 and kept.hue < 0 then kept.hue, ownLight['Ambient colour'] = hue, hue end
    lastHue, lastLight = hue, light
  end
end

function update_pure_script(dt)
  updateMood(dt)
  local ok, err = pcall(assignSkies)
  if not ok then
    skiesReady = true
    ac.log('Noctis Realism: skies were not assigned, ' .. tostring(err))
  end
  if hasBaseLook then
    local v, amount = curve.custom_tonemapping.values, math.min(get('Noctis look'), 1)
    v.c = lerp(byTime(-0.45, -0.42, -0.25), -0.45, tunnel) * (ac.isInteriorView() and 0.55 or 1) * amount
    v.gain = 0.05 * amount
    v.agx_mix = byTime(-0.25, -0.25, -0.35) * amount
    pureLCS__update(dt, curve)
  end
  -- Reflected sky by day is far too dim for linear light otherwise
  local day = pure.mod.twilight(0)
  pure.config.set('reflections.sky.luminance', 1 + lerp(1.5, 3.5, mood.wet) * day ^ 4, true)
  pure.config.set('reflections.sky.gamma', 1 + 0.4 * day ^ 2, true)

  preset = presets[math.floor(rawGet('Style') + 0.5)] or presets[1]
  -- Read by extension/lua/chaser-camera/noctis
  -- and by apps/lua/NoctisWipers, which widens the view from the cockpit
  NoctisScene.cockpitSpeed = rawGet('Cockpit speed')
  if ac.store then
    ac.store('noctis.chase', rawGet('Chase camera'))
    ac.store('noctis.head', rawGet('Head camera'))
    ac.store('noctis.shake', rawGet('Speed shake'))
    ac.store('noctis.phoneLens', rawGet('Phone lens'))
    ac.store('noctis.phoneForward', rawGet('Phone forward'))
    ac.store('noctis.phoneTurn', rawGet('Phone turn'))
    ac.store('noctis.phoneHeight', rawGet('Phone height'))
    ac.store('noctis.phoneTilt', rawGet('Phone tilt'))
    ac.store('noctis.cockpit', NoctisScene.cockpitSpeed)
    ac.store('noctis.sky', NoctisScene.paint.x) -- above 0 the sky is painted over, see glassVeil in scene_pass.lua
    -- Stops between land and sky by day. At night only what is dark is lifted, which light on a windscreen is not
    ac.store('noctis.lift', NoctisScene.light and 0 or (NoctisScene.land.x - NoctisScene.sky.x) * (1 - mood.night))
    ac.store('noctis.cabin', NoctisScene.dim) -- stops, so mirrors drawn by other apps can take the darker cabin out again
  end
  local remembered, why = pcall(rememberAmbient, dt)
  if not remembered and running < 1e6 then
    running = 1e6
    ac.log('Noctis Realism: ambient light is not kept per car, ' .. tostring(why))
  end
  NoctisScene.mood = mood
  local button = get('Capture frame for tuning')
  if lastButton ~= nil and button ~= lastButton then NoctisScene.capture = true end
  lastButton = button
  updateSky(dt)
  updateBudget()
  updateScene()
  if not hasPaint or not pcall(updatePaint, NoctisScene) then
    if hasPaint then pcall(paint, ac.getSim(), nil, 0) end
    hasPaint, NoctisScene.paintStatus = false, ' | paint unavailable'
  end
  updatePure()
  updateAir(dt)
  pure.pp.useInternalVirtualMirrorShader(not (cspEngine and get('Match virtual mirror')))
end
