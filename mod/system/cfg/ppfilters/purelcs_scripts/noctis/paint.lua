-- Edit existing paint lobes in place. Keep the model's maps, skin, damage and rain shader.
local query = '{ transparent:no & ( material:?paint? | material:?Paint? | material:?PAINT? | material:?body? | material:?Body? | material:?BODY? | texture:metal_detail.dds ) }'
local bodies = { paint = true, body = true, carpaint = true, bodypaint = true, carbody = true, bodywork = true }
local function body(mesh, traffic)
  if mesh:isTransparent(1) then return false end
  local shader = mesh:shaderName(1)
  if shader ~= 'smCarPaint' and shader ~= 'smCarPaint_flakes' and shader ~= 'ksPerPixelReflection'
      and not shader:find('^ksPerPixelMultiMap') then return false end
  local name = mesh:materialName(1):lower():gsub('[%s_.%-]', ''):gsub('^ext', ''):gsub('%d+$', '')
  if bodies[name] then return true end
  -- Some traffic bodies have only a model name or a numbered default material.
  -- Require the detail texture AND the stock paint signature, never texture alone.
  if not traffic or shader ~= 'ksPerPixelMultiMap' or name:find('paint') or name:find('body') then return false end
  local detail = mesh:getTextureSlotFilename(1, 'txDetail') or ''
  return detail:lower():match('metal_detail%.dds$')
    and mesh:getMaterialPropertyValue(1, 'sunSpecularEXP') == 1500
    and mesh:getMaterialPropertyValue(1, 'ksSpecular') == 1
end

local function finish(mesh)
  local function read(k)
    local n = mesh:getMaterialPropertyValue(1, k)
    if type(n) == 'number' and n >= 0 and n < 1e6 then return n end
  end
  local base, edge, gloss = read('fresnelC'), read('fresnelMaxLevel'), read('ksSpecularEXP')
  -- Respect custom chrome, matte and unreflective finishes.
  if not base or base > 0.24 or not edge or edge < 0.3 or not gloss or gloss < 20 then return end
  local changes = {}
  local function aim(k, target)
    local n = read(k)
    if n and n > 0 and math.abs(target - n) > 0.00001 then
      changes[k] = { original = n, target = target }
    end
  end
  -- Keep colour on face-on panels. Concentrate the sky along the shoulders
  -- and narrow broad lamp highlights without dulling an already sharp finish.
  aim('fresnelC', math.min(base, 0.05))
  aim('fresnelEXP', 5)
  aim('fresnelMaxLevel', math.max(edge, 0.92))
  aim('ksSpecularEXP', math.max(gloss, 210))
  aim('ksSpecular', math.clampN(read('ksSpecular') or 0, 0.32, 0.68))
  aim('sunSpecularEXP', math.max(read('sunSpecularEXP') or 0, 3600))
  -- Preserve the distinction between solid and metallic CSP paints.
  aim('extClearCoatThickness', math.max(read('extClearCoatThickness') or 0, 0.085))
  aim('extFlakesReflection', math.max(read('extFlakesReflection') or 0, 0.065))
  if next(changes) then return changes end
end

local owned, edits, checked = ac.emptySceneReference(), {}, {}
local cursor, carIndex, time, strength, focus = 0, 0, 0, 0, -1
local serverCount = 0
local pending, at, owner
local function apply(edit, amount)
  local mesh = edit.mesh
  if #mesh == 0 then return end
  local changed = false
  for key, v in pairs(edit.changes) do
    -- Leave a later skin or server override alone, including on release.
    local now = mesh:getMaterialPropertyValue(1, key)
    if now == (v.last or v.original) then
      local value = v.original + (v.target - v.original) * amount
      mesh:setMaterialProperty(key, value)
      -- CSP stores floats. Save the actual rounded value for the next comparison.
      v.last = mesh:getMaterialPropertyValue(1, key)
      if type(v.last) == 'number' and v.last ~= now then changed = true end
    end
  end
  return changed
end

local function remove(i)
  local edit = edits[i]
  pcall(apply, edit, 0)
  owned:subtract(edit.mesh)
  if edit.owner == -1 then serverCount = serverCount - 1 end
  edits[i] = edits[#edits]
  edits[#edits] = nil
end

local function restore()
  for i = #edits, 1, -1 do remove(i) end
  table.clear(checked)
  pending, strength = nil, 0
end
ac.onRelease(restore)

local function selectRoot(sim, found)
  -- Stagger car slots and alternate with server models. Recheck for LOD
  -- changes even if the number of cars and their names stay the same.
  local best, score
  for i = 1, found and #found or 0 do
    local v = found[i]
    if v.vehicleRoot and v.distance < 110 and (v.paintAfter or 0) <= time then
      local priority = v.distance + (v.paintAfter and 110 or 0)
      if not best or priority < score then best, score = v, priority end
    end
  end
  if not best or sim.frame % 2 == 0 then
    for i = 1, math.min(4, sim.carsCount - 1) do
      carIndex = carIndex % (sim.carsCount - 1) + 1
      local car = ac.getCar(carIndex)
      if carIndex ~= focus and car and car.isActive and car.distanceToCamera < 110 and (checked[carIndex] or 0) <= time then
        checked[carIndex] = time + 0.65
        return ac.findNodes('carRoot:' .. carIndex), carIndex
      end
    end
  end
  if best then
    best.paintAfter = time + 0.65
    return best.ref, -1
  end
end

local function scan(sim, found)
  local untilTime = os.preciseClock() + 0.00015
  if not pending then
    local root, index = selectRoot(sim, found)
    if not root or #root == 0 or not root:isActive() then return end
    pending, at, owner = root:findMeshes(query), 1, index
    pending:subtract(owned)
  end
  for i = 1, 8 do
    if at > #pending then pending = nil break end
    local mesh = pending:at(at)
    if #mesh > 0 and body(mesh, owner == -1) then
      local changes = finish(mesh)
      if changes then
        -- Split a shared body material once for all its panels. Equal names
        -- can still be different materials, for example after a skin override.
        local name = mesh:materialName(1)
        if #pending > 1 and name:match('^[%w_.%-]+$') then
          local panels = pending:filterMeshes('material:' .. name)
          if #panels > 1 and panels:getMaterialsCount() == 1 then mesh = panels end
        end
        mesh:ensureUniqueMaterials()
        local edit = { mesh = mesh, changes = changes, owner = owner }
        edits[#edits + 1] = edit
        if owner == -1 then serverCount = serverCount + 1 end
        owned:append(mesh)
        if not apply(edit, strength) then remove(#edits) end
      end
    end
    if #mesh > 1 then pending:subtract(mesh) else at = at + 1 end
    if os.preciseClock() >= untilTime then break end
  end
end

return function (sim, found, amount)
  if amount <= 0 then
    if strength > 0 then restore() end
    return ''
  end
  time = time + math.max(0, sim.dt)
  if focus ~= sim.focusedCar or strength ~= amount then
    focus, strength, pending = sim.focusedCar, amount, nil
    for i = #edits, 1, -1 do
      if (focus > 0 and edits[i].owner == focus) or #edits[i].mesh == 0 then remove(i)
      else apply(edits[i], strength) end
    end
  end
  if #edits > 0 then
    cursor = cursor % #edits + 1
    if #edits[cursor].mesh == 0 then remove(cursor) end
  end
  scan(sim, found)
  return string.format(' | paint %d AC, %d traffic', #edits - serverCount, serverCount)
end
