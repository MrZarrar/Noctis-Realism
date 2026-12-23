--------
-- Noctis Realism: volumetric clouds. Raymarched into a panorama slice by slice, then drawn as a sky layer in every pass, so
-- reflections on cars and mirrors show the same clouds. Two finished panoramas are blended while the third is being made,
-- which keeps motion of clouds and sun smooth. Replaces stock cloud sprites and flat upper layers.
--------

local size = vec2(3072, 768)
local sunDir = vec3()
local offset = vec2(math.random() * 38000, math.random() * 38000)
local evolution = math.random()

local panoramas = {}
local slice, slices, finished = 0, 96, 0
local opacity = 0

local texel = vec4(1 / size.x, 1 / size.y, 0, 0)
local march = {
  async = true, cacheKey = 1,
  p1 = vec2(), p2 = vec2(), uv1 = vec2(), uv2 = vec2(),
  textures = { txNoise3D = 'clouds/noctis3D.dds' },
  values = {
    gSunDir = vec3(0, 1, 0), gSunColor = rgb(), gAmbientTop = rgb(), gAmbientBottom = rgb(),
    gGlow = vec4(), gOffset = vec4(), gCover = 0.5,
    gDuskLow = rgb(), gDuskAway = rgb(), gDuskMid = rgb(), gDuskTop = rgb(), gDusk = vec4(0, 1, 0, 0),
  },
  shader = 'shaders/noctis_clouds.fx'
}
local apply = {
  async = true, cacheKey = 1,
  blendMode = render.BlendMode.AlphaBlend,
  depthMode = render.DepthMode.ReadOnly,
  depth = 1e4,
  textures = { txPrevious = 'color::#00000000', txCurrent = 'color::#00000000' },
  values = { gMix = 0, gTexel = texel, gOpacity = 0, gBrightness = 0 },
  shader = 'shaders/noctis_clouds_apply.fx'
}

---Share of stock cloud sprites to keep: they stay until the first panorama is ready.
function NoctisSpriteOpacity()
  return UseGammaFix and 1 - opacity or 1
end

-- All of the parameters are fixed for one panorama, otherwise slices would not match each other
local function startPanorama()
  local cc, look, v = CurrentConditions, NoctisLook, march.values
  local day = 1 - NightK

  -- At dusk sun lights clouds from below the horizon, while light for the ground stops at it
  local dusk = NoctisDusk
  sunDir:set(dusk.weight > 0.02 and SunDir or CloudsLightDirection)
  ac.fixHeadingSelf(sunDir)
  v.gSunDir:set(sunDir)

  v.gSunColor:set(CloudsLightColor)
  -- Main.ambientColor is triple the colour of sky above
  local sky = CloudMaterials.Main.ambientColor
  v.gAmbientTop:set(sky):scale(0.4)
  v.gAmbientBottom:set(sky):adjustSaturation(0.35):scale(0.33)
  v.gSunColor:setLerp(v.gSunColor, dusk.sun, dusk.weight)
  v.gAmbientTop:setLerp(v.gAmbientTop, dusk.ambient, dusk.weight)
  v.gAmbientBottom:setLerp(v.gAmbientBottom, dusk.ambient, dusk.weight)
  v.gDuskLow:set(dusk.low)
  v.gDuskAway:set(dusk.away)
  v.gDuskMid:set(dusk.mid)
  v.gDuskTop:set(dusk.top)
  v.gDusk:set(0.96 * dusk.weight, 1 + 1.1 * dusk.weight, 0, 0)

  -- Clouds above a city glow from below at night
  local city = NightK * math.min(1, 0.15 + LightPollutionValue * 3)
  v.gAmbientBottom:add(rgb.tmp():set(0.0058, 0.0046, 0.0039):scale(city))
  v.gAmbientTop:add(rgb.tmp():set(0.0006, 0.0005, 0.0005):scale(city))
  v.gGlow:set(0.0023, 0.00185, 0.0016, 0.85 * city * (1 - 0.5 * FinalFog) * (1 - dusk.weight))

  -- A clear day still gets some fair weather clouds. The amount follows weather type of the game or the server
  local cover = math.lerp(0.40, 0.70, cc.clouds) + 0.1 * cc.cloudsDensity + 0.06 * (1 - cc.clear)
  v.gCover = math.clampN(cover + (look.clouds - 1) * 0.16, 0, 0.95)
  v.gOffset:set(offset.x, offset.y, evolution, 0)

  -- Nights have less GPU time to spare, and clouds are barely lit
  slices = finished < 2 and 24 or day > 0.5 and 96 or 192
  slice = 0
end

local function finishPanorama()
  panoramas[1], panoramas[2], panoramas[3] = panoramas[2], panoramas[3], panoramas[1]
  finished = finished + 1
  apply.textures.txPrevious = tostring(finished > 1 and panoramas[1] or panoramas[2])
  apply.textures.txCurrent = tostring(panoramas[2])
end

---Computes the next slice. Called once per frame from post-processing, when it is safe to draw into textures.
function NoctisUpdateCloudPanorama(dt)
  if not UseGammaFix then return end
  if #panoramas == 0 then
    for i = 1, 3 do
      panoramas[i] = ui.ExtraCanvas(size, 1, render.AntialiasingMode.None, render.TextureFormat.R16G16B16A16.Float)
    end
    startPanorama()
  end

  local width = size.x / slices
  march.p1:set(slice * width, 0)
  march.p2:set((slice + 1) * width, size.y)
  march.uv1:set(slice / slices, 0)
  march.uv2:set((slice + 1) / slices, 1)
  if not panoramas[3]:updateWithShader(march) then return end

  slice = slice + 1
  if slice >= slices then
    finishPanorama()
    startPanorama()
  end
  apply.values.gMix = finished > 1 and slice / slices or 1
  if finished > 0 then
    opacity = math.min(1, opacity + dt)
  end
end

local subscribed ---@type fun()?

function UpdateCloudLayers(dt)
  offset:addScaled(CurrentConditions.windDir, -(CurrentConditions.windSpeed * 1.5 + 4) * dt)
  evolution = evolution + dt * 0.0004
  apply.values.gOpacity = opacity * CloudsMult * (1 - 0.9 * FinalFog ^ 2)
  local needed = UseGammaFix and finished > 0
  if needed and not subscribed then
    subscribed = RenderSkySubscribe(render.PassID.All, function ()
      if BrightnessMultApplied > 0 then
        apply.values.gBrightness = BrightnessMultApplied * GammaFixBrightnessOffset
      end
      render.fullscreenPass(apply)
    end, 0)
  elseif not needed and subscribed then
    subscribed()
    subscribed = nil
  end
end
