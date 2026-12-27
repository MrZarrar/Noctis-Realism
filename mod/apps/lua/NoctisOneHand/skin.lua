-- Only the civilian modular base. See tools/onehand/skin.py for the maps.
local skin = {
  variant = 'A', -- A: CSP skinned PBR. B: stock shader only.
  softRed = false, -- true uses 40% of the knuckle and fingertip flush
  ambient = 0.30, diffuse = 0.50, -- this shader is lit by diffuse alone. ambient only counts for variant B
  handScale = 5, wristScale = 6, armScale = 7, normalBlend = 0.55,
  A = { reflectance = 0.018, low = 0.72, high = 1.25, smoothMin = 0.10, smoothMax = 0.30, cubeBlur = 6 },
  B = { specular = 0.038, exponent = 66, fresnel = 0.024, limit = 0.052, power = 5 },
}

local stock, pbr = 'ksSkinnedMesh_NMDetaill', 'nePBR_MultiMap_NMDetail_skinned'
local folder = ac.getFolder(ac.FolderID.ScriptOrigin) .. '/textures/'
local parts = { [5]='arm', [6]='hand', [7]='wrist', [11]='arm', [12]='hand', [13]='wrist' }
local function near(a, b) return a and math.abs(a - b) < 0.00001 end
local function filename(mesh, slot)
  return (mesh:getTextureSlotFilename(1, slot) or ''):lower()
end
local function has(mesh, slot, name)
  local file = filename(mesh, slot)
  file = file:match('^(.-)::') or file -- the game adds the original name: new.dds::old.dds
  return file:sub(-#name - 5) == '/' .. name .. '.dds'
end

-- The first 13 skinned meshes must be the unbroken head/body group. Modules
-- (including tattoo shells) are separate. Never guess from an index alone.
local function bodyGroup(meshes)
  if #meshes < 13 or not (meshes:materialName(1) or ''):match('^MOD_SKIN_.+__MOD_HEAD$') then return false end
  local name = meshes:materialName(2) or ''
  if not name:match('^MOD_SKIN_.+__MOD_BODY$') or meshes:shaderName(2) ~= stock then return false end
  for i = 3, 13 do
    local shader = meshes:shaderName(i)
    if meshes:materialName(i) ~= name or (shader ~= stock and shader ~= pbr) then return false end
  end
  return true
end

-- Real Driver changes tone on every base mesh together. The untouched neck
-- carries the live original body material, including embedded KN5 textures
-- which cannot be restored by loading a loose file with the same name.
-- Copying a material back keeps the new shader and draws old values, so shader, textures and values are set one by one.
local function restore(mesh, donor)
  mesh:assignMaterialFrom(donor, 1):ensureUniqueMaterials()
  if mesh:shaderName(1) ~= stock then mesh:applyShaderReplacements('SHADER = ' .. stock) end
  for _, slot in ipairs { 'txDiffuse', 'txNormal' } do
    local file = (donor:getTextureSlotFilename(1, slot) or ''):match('^(.-)::') or donor:getTextureSlotFilename(1, slot)
    if file and file:lower():match('%.dds$') then mesh:setMaterialTexture(slot, file) end
  end
  mesh:setMaterialTexture('txMaps', rgbm(0, 0, 0, 1))
  for _, k in ipairs { 'ksAmbient', 'ksDiffuse', 'ksSpecular', 'ksSpecularEXP', 'fresnelC', 'fresnelEXP', 'fresnelMaxLevel', 'useDetail', 'detailUVMultiplier', 'detailNormalBlend' } do
    local v = donor:getMaterialPropertyValue(1, k)
    if v then mesh:setMaterialProperty(k, v) end
  end
end

local function light(mesh, ambient, diffuse)
  local a, d = mesh:getMaterialPropertyValue(1, 'ksAmbient'), mesh:getMaterialPropertyValue(1, 'ksDiffuse')
  if a and not near(a, ambient) then mesh:setMaterialProperty('ksAmbient', ambient) end
  if d and not near(d, diffuse) then mesh:setMaterialProperty('ksDiffuse', diffuse) end
end

-- Equivalent to materials_interior.ini, DIFFUSE + ForceDetailEverywhere.
-- The stock shader gates both detail layers by 1 - txDiffuse.a (zero here).
-- smHumanSurface has face-specific controls and no documented detail path.
local function replace(mesh)
  local a = skin.A
  mesh:applyShaderReplacements(string.format([[
SHADER = %s
TAGS = PBR
FILL_MISSING_TEXTURES = 1
PROP_0 = pbColorSource, -0.1
PROP_1 = pbMetalness, 0, 0
PROP_2 = pbSmoothness, %f, %f
PROP_3 = pbReflectionBlurEnv, %f
PROP_4 = pbOcclusionSource, 0
PROP_5 = pbOcclusion, 0, 1
PROP_6 = pbOcclusionMult, 1
PROP_7 = pbNormalDetailInPBRFormat, 0
PROP_8 = pbRoughnessEXP, 1
PROP_9 = pbReflectance, %f, %f
PROP_10 = useDetail, 1
]], pbr, a.smoothMin, a.smoothMax, a.cubeBlur, a.reflectance, a.reflectance))
  assert(mesh:shaderName(1) == pbr and mesh:getMaterialPropertyValue(1, 'pbReflectance'), 'PBR unavailable')
end

local function texture(mesh, slot, name)
  mesh:setMaterialTexture(slot, folder .. name .. '.dds')
  assert(has(mesh, slot, name), 'Failed to bind ' .. name)
end

local function apply(mesh, part, normal, detail, variant, tone)
  mesh:ensureUniqueMaterials()
  if variant == 'A' then replace(mesh) end
  texture(mesh, 'txMaps', 'response')
  texture(mesh, 'txNormal', normal)
  if variant == 'A' then
    texture(mesh, 'txDetail', detail)
    texture(mesh, 'txNormalDetail', 'pores')
    mesh:setMaterialProperty('useDetail', 1)
    mesh:setMaterialProperty('detailUVMultiplier', skin[part .. 'Scale'])
    mesh:setMaterialProperty('detailNormalBlend', skin.normalBlend)
    assert(near(mesh:getMaterialPropertyValue(1, 'pbColorSource'), -0.1)
      and mesh:getMaterialPropertyValue(1, 'useDetail') == 1, 'PBR detail unavailable')
  else
    mesh:setMaterialProperty('ksSpecularEXP', skin.B.exponent)
    mesh:setMaterialProperty('fresnelEXP', skin.B.power)
  end
  assert(filename(mesh, 'txDiffuse') == tone, 'Skin tone changed during shader swap')
end

local function sheen(mesh, variant, amount)
  if variant == 'A' then
    local f = skin.A.reflectance * amount
    mesh:setMaterialProperty('pbReflectance', vec2(f * skin.A.low, f * skin.A.high))
  else
    mesh:setMaterialProperty('ksSpecular', skin.B.specular * amount)
    mesh:setMaterialProperty('fresnelC', skin.B.fresnel * amount)
    mesh:setMaterialProperty('fresnelMaxLevel', skin.B.limit * amount)
  end
end

local lastTone, lastSheen, fallback
local function update(meshes, enabled, amount, brightness)
  local donor = meshes:at(2)
  local tone = filename(donor, 'txDiffuse')
  local variant = fallback or skin.variant
  for i, part in pairs(parts) do
    local mesh = meshes:at(i)
    -- A partial reload can briefly expose two tones. Leave it alone until ready.
    if tone ~= '' and filename(mesh, 'txDiffuse') == tone then
      local ours = has(mesh, 'txMaps', 'response') or mesh:shaderName(1) == pbr
      if not enabled then
        if ours then restore(mesh, donor) end
      else
        local normal = i < 8 and 'relief-r' or 'relief-l'
        local detail = part == 'hand' and skin.softRed and 'hand-soft' or part
        local dirty = lastTone ~= tone or not has(mesh, 'txMaps', 'response') or not has(mesh, 'txNormal', normal)
        if variant == 'A' then
          dirty = dirty or mesh:shaderName(1) ~= pbr or not has(mesh, 'txDetail', detail)
            or not has(mesh, 'txNormalDetail', 'pores') or mesh:getMaterialPropertyValue(1, 'useDetail') ~= 1
        else
          dirty = dirty or mesh:shaderName(1) ~= stock or not near(mesh:getMaterialPropertyValue(1, 'ksSpecularEXP'), skin.B.exponent)
        end
        if dirty then
          if ours then restore(mesh, donor) end
          local ok, err = pcall(apply, mesh, part, normal, detail, variant, tone)
          if not ok then restore(mesh, donor) error(err) end
        end
        if dirty or lastSheen ~= amount then sheen(mesh, variant, amount) end
        light(mesh, skin.ambient * brightness, skin.diffuse * brightness)
      end
    end
  end
  lastTone, lastSheen = tone, amount
end

function skin.sync(driver, enabled, amount, brightness)
  local meshes = driver:findSkinnedMeshes('?')
  local base = bodyGroup(meshes)
  skin.bare = base
  -- The helmet of a race driver is in view from the seat, Real Driver only hides the head of its own model
  local sim = ac.getSim()
  local seen = base or sim.cameraMode ~= ac.CameraMode.Cockpit
  if not base or skin.hidden then driver:findMeshes('?'):setVisible(seen, false) skin.hidden = not seen end
  if not base then return end -- gloves and race suits keep their own light
  -- Retain the existing app brightness for other parts, including new modules.
  for _, group in ipairs({driver:findMeshes('?'), meshes}) do
    for i = 1, #group do
      if group ~= meshes or not base or not parts[i] then
        light(group:at(i), 0.30 * brightness, 0.20 * brightness)
      end
    end
  end
  if not enabled then fallback, skin.status = nil, nil end
  if fallback == 'off' then return end
  local ok, err = pcall(update, meshes, enabled, amount, brightness)
  if not ok and enabled and skin.variant == 'A' and not fallback then
    ac.log('Noctis skin: using B. ' .. tostring(err))
    fallback, skin.status = 'B', 'Skin uses the stock shader'
    ok, err = pcall(update, meshes, true, amount, brightness)
  end
  if not ok then
    ac.log('Noctis skin: ' .. tostring(err))
    fallback, skin.status = 'off', 'Skin unavailable. Check the app textures'
    update(meshes, false, amount, brightness)
  end
  if not enabled then
    for i in pairs(parts) do light(meshes:at(i), 0.30 * brightness, 0.20 * brightness) end
  end
end

return skin
