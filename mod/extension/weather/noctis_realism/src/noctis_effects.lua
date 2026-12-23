--------
-- Noctis Realism: scene effects done with depth and HDR colour before the film grade. Road sheen, light scattered in the air
-- and a base for local contrast. Halos around lights use the bloom chain of `render_postprocessing.lua` with a threshold.
-- All of it was developed on frames captured in the game: tools/capture_frame.py and tools/preview_scene.py in the project.
--------

-- Scene values in shaders are raw. Constants below were found on values multiplied by 45, same as in the tools.
local toRaw = 1 / 45

NoctisEffectUniforms = {
  gNrAir = vec4(0, 1, 0, 0),      -- amount, 1 / distance, brightness of scattered light, local contrast
  gNrSheen = vec4(0, 0, 0, 0),    -- road sheen, share of halos reaching the cabin, sheen texture size
  gNrView = vec4(1, 1, 1, 1),     -- tan of half FOV by X and Y, near * far, far - near
  gNrUp = vec4(0, 1, 0, 1),       -- world up in view space, far plane
}

local mood = NoctisByTime

---Luminance above which things count as light sources, raw scene units.
function NoctisHaloThreshold()
  return 2 ^ mood(4.6, 2.6, 0.58) * toRaw
end

---Brightness of halos, per level of bloom chain. Grows with moisture in the air.
function NoctisGlareAmount()
  return NoctisLook.glare * mood(0.0008, 0.003, 0.0045) * (1 + 0.6 * NoctisMood.wet + 2 * FinalFog)
end

---@param size vec2
function NoctisCreateEffects(size)
  local quarter = vec2(math.ceil(size.x / 4), math.ceil(size.y / 4))
  local small = vec2(math.ceil(size.x / 16), math.ceil(size.y / 16))
  local hdr = render.TextureFormat.R16G16B16A16.Float
  local none = render.AntialiasingMode.None
  local e = {
    source = ui.ExtraCanvas(quarter, 1, none, hdr),
    sheenRaw = ui.ExtraCanvas(quarter, 1, none, hdr),
    sheen = ui.ExtraCanvas(quarter, 1, none, hdr),
    airRaw = ui.ExtraCanvas(small, 1, none, hdr),
    air = ui.ExtraCanvas(small, 1, none, hdr),
    baseRaw = ui.ExtraCanvas(small, 1, none, render.TextureFormat.R16.Float),
    base = ui.ExtraCanvas(small, 1, none, render.TextureFormat.R16.Float),
  }
  e.view, e.up, e.sheenParams, e.airParams = NoctisEffectUniforms.gNrView, NoctisEffectUniforms.gNrUp, vec4(), vec4()
  local quarterTexel = vec4(1 / quarter.x, 1 / quarter.y, 0, 0)
  e.quarter = quarter
  e.toWorldX, e.toWorldZ = vec4(), vec4()
  local smallTexel = vec4(1 / small.x, 1 / small.y, 0, 0)
  e.passSource = {
    async = true, cacheKey = 1,
    textures = { txInput = 'dynamic::pp::hdr', ['txDepth.1'] = 'dynamic::pp::depth' },
    values = { gView = e.view, gUp = e.up, gParams = e.sheenParams, gTexel = quarterTexel },
    shader = 'shaders/noctis_source.fx'
  }
  e.passSheen = {
    async = true, cacheKey = 2,
    textures = { txInput = tostring(e.source), ['txDepth.1'] = 'dynamic::pp::depth', txNoise3D = 'clouds/noctis3D.dds' },
    values = { gView = e.view, gUp = e.up, gParams = e.sheenParams, gTexel = quarterTexel, gToWorldX = e.toWorldX, gToWorldZ = e.toWorldZ },
    shader = 'shaders/noctis_sheen.fx'
  }
  e.passBlur = {
    async = true, cacheKey = 1,
    textures = { txInput = tostring(e.sheenRaw) },
    shader = 'shaders/noctis_sheen_blur.fx'
  }
  e.passAir = {
    async = true, cacheKey = 1, defines = { MODE = 0 },
    textures = { txInput = 'dynamic::pp::hdr', ['txDepth.1'] = 'dynamic::pp::depth' },
    values = { gView = e.view, gUp = e.up, gParams = e.airParams, gTexel = smallTexel },
    shader = 'shaders/noctis_wide.fx'
  }
  e.passBase = {
    async = true, cacheKey = 2, defines = { MODE = 1 },
    textures = { txInput = 'dynamic::pp::hdr' },
    values = { gParams = e.airParams, gTexel = smallTexel },
    shader = 'shaders/noctis_wide.fx'
  }
  e.sheenKey, e.airKey, e.baseKey = tostring(e.sheen), tostring(e.air), tostring(e.base)
  return e
end

local camUp, camSide, camLook, camPos = vec3(), vec3(), vec3(), vec3()

---@param e table @Created by `NoctisCreateEffects()`.
---@param params ac.PostProcessingParameters
---@param size vec2
---@return boolean @False while shaders are still compiling.
function NoctisUpdateEffects(e, params, size)
  local u, look = NoctisEffectUniforms, NoctisLook
  local tanY = math.tan(params.cameraVerticalFOVRad / 2)
  local near, far = params.cameraNearPlane, params.cameraFarPlane
  ac.getCameraUpTo(camUp)
  ac.getCameraSideTo(camSide)
  ac.getCameraForwardTo(camLook)
  u.gNrView:set(tanY * size.x / size.y, tanY, near * far, far - near)
  u.gNrUp:set(camSide.y, camUp.y, camLook.y, far)

  -- Rows turning a view space position into world X and Z. Wrapped, so there is enough precision far from origin
  ac.getCameraPositionTo(camPos)
  e.toWorldX:set(camSide.x, camUp.x, camLook.x, camPos.x % 414)
  e.toWorldZ:set(camSide.z, camUp.z, camLook.z, camPos.z % 414)

  local wet = NoctisMood.wet
  -- Day values are low because sky is about a thousand times brighter than what lamps put on a road at night
  u.gNrSheen:set(look.wetRoad * mood(0.02, 0.13, 1) * (1 + 0.6 * wet), 0.12, e.quarter.x, e.quarter.y)
  u.gNrAir:set(math.min(0.95, look.haze * mood(0.25, 0.38, 0.42)), 1 / mood(3000, 1300, 600), mood(1, 0.85, 0.6), mood(0.28, 0.26, 0.22))
  e.sheenParams:set(math.lerp(0.042, 0.019, wet), 30 * toRaw, 0, 0)
  e.airParams:set(45, mood(30, 16, 12) * toRaw, 0, 0)

  local ready = e.source:updateWithShader(e.passSource)
  ready = e.sheenRaw:updateWithShader(e.passSheen) and ready
  ready = e.sheen:updateWithShader(e.passBlur) and ready
  ready = e.airRaw:updateWithShader(e.passAir) and ready
  ready = e.baseRaw:updateWithShader(e.passBase) and ready
  if not ready then return false end
  e.air:gaussianBlurFrom(e.airRaw, 35)
  e.base:gaussianBlurFrom(e.baseRaw, 23)
  return true
end
