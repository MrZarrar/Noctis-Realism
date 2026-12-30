-- Scene-only vehicles. Never move server nodes or assume their order is stable.
-- The own root of this script is the track. Tracks are only listed: measuring one as if it was a car took 78 ms
local roots = { 'carsRoot', 'dynamicRoot', 'sceneRoot', 'trackRoot', 'staticRoot' }
local clock, yield = os.preciseClock, coroutine.yield
local budget, uploadReserve = 0.0004, 0.0001
local buckets = {}
local models, entries, near, slots = {}, {}, {}, {}
local scan, nextScan, epoch = nil, 0, 0
local time, frame, serial, failures = 0, -1, -1, 0
local status, report, dirty, nextSave = 'none found', {}, true, 20
local elapsed, peak, samples = 0, 0, 0
local shift = vec3()
local cursor, seenNear, seenKnown = 0, 0, 0

local function length(v) return math.sqrt(v.x*v.x + v.y*v.y + v.z*v.z) end
local function distance2(a, b)
  local x, y, z = a.x-b.x, a.y-b.y, a.z-b.z
  return x*x + y*y + z*z
end

-- Keep arbitrary scene text (including driver labels and addresses) out of the file.
local function label(name)
  local s = name:lower():gsub('%.kn5$', '')
  if #s <= 64 and s:match('^[%w_%-]+$') and (s:match('^nohesi_traffic_') or s:match('^traffic[_%d]*$')
      or s:match('^car[_%d]*$') or s:match('^node[_%d]*$') or s:match('^root[_%d]*$')
      or s:match('^lod_[abcd]$') or s == 'bodytr' or s == 'cars' or s == 'dynamic' or s == 'static'
      or s == 'scene' or s == 'track' or s == 'lua' or s == 'ac_root') then return s end
  return '<private>'
end

-- A wrapper has no native sphere getter. Sample a mesh for a cheap size hint until measured.
local function sizeHint(ref)
  for depth = 1, 4 do
    if #ref == 0 then break end
    local _, radius = ref:boundingSphere(1)
    if radius then return string.format('mesh %.2fm diameter', radius * 2) end
    ref = ref:getChild(1)
  end
  return 'unknown'
end

local function describe(v)
  local a = v.shape
  return string.format('  model %s hint=%s moving=%s speed=%.1f invalid=%s size=%s mesh=%s known=%s', label(v.name), tostring(v.hint and true or false), tostring(v.moving), v.speed,
    tostring(v.invalid or false), a and string.format('%.2fx%.2fx%.2f', a.w, a.h, a.l) or 'none', v.mesh and tostring(v.mesh:isVisible()) or 'none', tostring(v.known or false))
end

local function save()
  local lines = { status, string.format('CPU mean %.3f ms, peak %.3f ms (%d frames)', elapsed * 1000 / math.max(1, samples), peak * 1000, samples) }
  for i = 1, math.min(#entries, 12) do lines[#lines + 1] = describe(entries[i]) end
  for _, line in ipairs(report) do lines[#lines + 1] = line end
  local dir = ac.getFolder(ac.FolderID.ExtCfgState) .. '\\noctis_realism'
  io.createDir(dir)
  return io.save(dir .. '\\traffic.txt', table.concat(lines, '\n'))
end

local function plausible(w, h, l)
  return w >= 1.35 and w <= 2.65 and h >= 1 and h <= 2.8 and l >= 2.8 and l <= 6.8
end

-- Bounds from the few largest meshes, each brought into the space of the moving node on its own. A box around the whole tree gets far
-- too large, because every rotated node in it adds air: an A6 of 1.46 m came out 3.6 m tall
local function measure(ref)
  local meshes, large = ref:findMeshes('?'), {}
  for i = 1, #meshes do
    local _, r = meshes:boundingSphere(i)
    -- Parts are modelled in all scales, a wheel bolt can be a hundred times larger than a door before its node shrinks it
    local at = r and meshes:at(i):getParent():getWorldTransformationRaw()
    r = at and r * length(at.side) or nil
    if i % 12 == 0 then yield() end
    local name = (meshes:name(i) or ''):lower()
    if r and r > 0.4 and r < 5 and not name:find('shadow', 1, true) and not name:find('flame', 1, true) then large[#large + 1] = { i = i, r = r } end
  end
  table.sort(large, function (a, b) return a.r > b.r end)
  local lx, ly, lz, hx, hy, hz = 1e9, 1e9, 1e9, -1e9, -1e9, -1e9
  for k = 1, math.min(#large, 6) do
    if k > 1 then yield(true) end
    if #ref == 0 then return nil end
    local mesh = meshes:at(large[k].i)
    local parent, own = mesh:getParent():getWorldTransformationRaw(), ref:getWorldTransformationRaw()
    if parent and own then
      local lo, hi = mesh:getLocalAABB()
      if lo and hi and lo.x <= hi.x then
        -- getLocalAABB takes a transform, but turns parts the wrong way with it. Corners are moved here instead
        local m, corner = parent:mul(own:inverse()), vec3()
        for c = 0, 7 do
          corner:set(c % 2 == 0 and lo.x or hi.x, c % 4 < 2 and lo.y or hi.y, c < 4 and lo.z or hi.z)
          local q = m:transformPoint(corner)
          lx, ly, lz = math.min(lx, q.x), math.min(ly, q.y), math.min(lz, q.z)
          hx, hy, hz = math.max(hx, q.x), math.max(hy, q.y), math.max(hz, q.z)
        end
      end
    end
  end
  if lx > hx then return false end
  return { centre = vec3((hx+lx)/2, (hy+ly)/2, (hz+lz)/2), w = hx-lx, h = hy-ly, l = hz-lz }
end

local function bind(v)
  local meshes = v.ref:findMeshes('?')
  if #meshes == 0 then return end
  if #meshes > 600 then v.invalid = true return end -- a whole fleet or a building
  -- Model signature includes the LOD and mesh layout. A pool ID identifies an instance only.
  local _, radius = meshes:boundingSphere(1)
  local key = table.concat({ v.name:gsub('[_%-]?%d+$', ''), #meshes, math.floor((radius or 0) * 100), meshes:name(1) or '',
    meshes:materialName(1) or '', meshes:name(#meshes) or '', meshes:materialName(#meshes) or '' }, '/')
  local shape = models[key]
  if shape == nil then
    yield(true) -- start the expensive call in a fresh frame
    if #v.ref == 0 or not v.ref:isActive() then return end
    shape = measure(v.ref)
    models[key] = shape
    yield(true)
  end
  if not shape then v.invalid = true return end
  -- Subsequent samples use the measured centre instead of the node origin.
  v.shape, v.last, v.sample = shape, nil, nil
  local best, radius = nil, 0
  for i = 1, math.min(#meshes, 24) do
    if meshes:isVisible(i) then
      local _, r = meshes:boundingSphere(i)
      if (r or 0.01) > radius then best, radius = i, r or 0.01 end
    end
  end
  v.mesh = meshes:at(best or 1)
end

local function reset(v)
  v.sample, v.last, v.dx, v.speed, v.bend, v.moving = nil, nil, nil, 0, 0, false
end

local function refresh(sim)
  epoch = epoch + 1
  local seen, real = ac.emptySceneReference(), ac.emptySceneReference()
  local lines, existing, visitedRoots = {}, {}, ac.emptySceneReference()
  for i = 0, sim.carsCount - 1 do
    local root = ac.findNodes('carRoot:' .. i)
    real:append(root)
    if i == sim.focusedCar then
      local o = sim.originShift
      local body = o and length(o) > 1 and root:findNodes('BODYTR'):getWorldTransformationRaw()
      local car = ac.getCar(i)
      shift:set(0, 0, 0)
      if body and car and o and length(o) > 1 then
        local p, q = body.position, car.position
        for sign = -1, 1, 2 do
          if (q.x-p.x-sign*o.x)^2 + (q.y-p.y-sign*o.y)^2 + (q.z-p.z-sign*o.z)^2 < 4 then
            shift:set(sign*o.x, sign*o.y, sign*o.z)
          end
        end
      end
    end
    yield()
  end
  local function inspect(ref, path, depth, hint, logIndex, parent)
    if #ref == 0 then return end
    local count, class = ref:getChildrenCount(), ref:class()
    local sphere = class == ac.ObjectClass.NodeBoundingSphere
    local acCar = real:countIntersection(ref) > 0 or real:contains(ref) or (sphere and ref:contains(real))
    local name = not acCar and ref:name() or ''
    if logIndex then
      lines[logIndex] = string.format('  %s class=%d children=%d size=%s', acCar and '<AC>' or label(name),
        class, count, acCar and 'AC' or sizeHint(ref))
    end
    if acCar or count == 0 or seen:countIntersection(ref) > 0 or visitedRoots:countIntersection(ref) > 0 then return end
    if not ref:isActive() then return end
    seen:append(ref)
    local lower = name:lower()
    hint = hint or lower:find('traffic', 1, true) or lower:find('nohesi', 1, true) or lower:find('_lod_', 1, true)
    -- A sphere can stay fixed while its KN5 moves. Prefer model children to a box around the whole pool.
    local child = ref:getChild(1)
    local nested = #child > 0 and child:getChildrenCount() > 0
    if nested and (sphere or depth > 0) then
      for i = 1, count do
        yield()
        inspect(ref:getChild(i), path .. '/' .. i, depth - 1, hint, nil, ref)
      end
      -- A container can have a traffic name, but measuring a whole fleet would stall rendering.
      if sphere or count > 64 then return end
      if count > 1 and not lower:find('%.kn5$') then hint = false end
    end
    if not ref:getWorldTransformationRaw() then return end
    local v = slots[path]
    -- Validate native identity even when the number of children did not change.
    if not v or v.ref:countIntersection(ref) == 0 or v.name ~= name or v.count ~= count
        or v.child:countIntersection(child) == 0 then
      v = { ref = ref, child = child, name = name, count = count, position = vec3(), look = vec3(), up = vec3() }
      -- Never let the broader scene/track search supply material targets.
      v.vehicleRoot = (path:find('^carsRoot/') or path:find('^dynamicRoot/')) and not ref:contains(real)
      reset(v)
      entries[#entries + 1] = v
    end
    existing[path], v.epoch = v, epoch
    v.hint, v.parent = hint, parent
    if v.mesh and (#v.mesh == 0 or not v.mesh:isVisible()) then v.shape, v.mesh = nil, nil end
    -- Unknown nodes must move before paying for geometry. Hinted models can also be waiting in a queue.
    if not v.shape and not v.invalid and (hint or v.moving) then bind(v) end
    if logIndex and v.shape then
      local a = v.shape
      lines[logIndex] = lines[logIndex]:gsub('size=.*$', 'size=' .. string.format('%.2fx%.2fx%.2fm', a.w, a.h, a.l))
    end
  end

  for i, name in ipairs(roots) do
    yield()
    local root = ac.findNodes(name .. ':yes')
    local count = #root > 0 and root:getChildrenCount() or 0
    lines[#lines + 1] = string.format('%s %s children=%d', name, #root > 0 and label(root:name() or '') or '<missing>', count)
    if #root > 0 then
      visitedRoots:append(root)
      if i <= 2 then
        local wrappers = root:findByClass(ac.ObjectClass.NodeBoundingSphere, '?')
        for j = 1, #wrappers do
          yield()
          inspect(wrappers:at(j), name .. '/sphere/' .. j, 0, false)
        end
      end
      -- Never walk the entire static track hierarchy looking for moving objects.
      for j = 1, (i > 3 and math.min(count, 12) or count) do
        yield()
        local ref = root:getChild(j)
        if i > 3 then
          lines[#lines + 1] = string.format('  %s class=%d children=%d', label(ref:name() or ''), ref:class(), ref:getChildrenCount())
        else
          inspect(ref, name .. '/' .. j, 1, false, j <= 40 and #lines + 1 or nil)
        end
      end
    end
  end
  local keep = {}
  for _, v in ipairs(entries) do if v.epoch == epoch then keep[#keep + 1] = v end end
  entries, slots, report = keep, existing, lines
end

local function motion(v, p)
  if v.last then
    local dt = time - v.last
    if dt <= 0 then return end
    local d2 = (p.x-v.x)^2 + (p.y-v.y)^2 + (p.z-v.z)^2
    if not (d2 < (dt*140)^2) or dt > 0.5 then reset(v) end
  end
  v.last, v.x, v.y, v.z = time, p.x, p.y, p.z
  if v.sample and time - v.sample < 0.14 then return end
  if v.sample then
    local x, y, z = p.x-v.sx, p.y-v.sy, p.z-v.sz
    local d = math.sqrt(x*x + y*y + z*z)
    local speed = d / (time - v.sample)
    v.speed = v.speed + 0.35 * (speed - v.speed)
    if d > 0.08 then
      v.moving = true
      x, z = x/d, z/d
      -- Positive curvature points along cross(look, up), as in cars.hlsl.
      v.bend = v.dx and math.clampN((v.dx*z-v.dz*x)/d, -0.03, 0.03) or 0
      v.dx, v.dz = x, z
    else
      v.bend = 0
    end
  end
  v.sample, v.sx, v.sy, v.sz = time, p.x, p.y, p.z
end

local function sample(v, camera)
  local ref, a = v.ref, v.shape
  if #ref == 0 or not ref:isActive() or (v.parent and not v.parent:isActive()) or (a and (#v.mesh == 0 or not v.mesh:isVisible())) then
    reset(v)
    v.close, v.known = false, false
    return
  end
  local world = ref:getWorldTransformationRaw()
  if not world then reset(v) v.close, v.known = false, false return end
  local p = v.position
  if a then world:transformPointTo(p, a.centre)
  else
    local pos = world.position
    p:set(pos.x, pos.y, pos.z)
  end
  p:set(p.x + shift.x, p.y + shift.y, p.z + shift.z)
  motion(v, p)
  local d2 = distance2(p, camera)
  v.close = false
  v.known = false
  if not a or not (v.hint or v.moving) then return end
  local u, l = world.up, world.look
  local sy, sz = length(u), length(l)
  v.width, v.height, v.length = a.w * length(world.side), a.h * sy, a.l * sz
  if not plausible(v.width, v.height, v.length) then return end
  if not v.accepted then dirty, v.accepted = true, true end
  v.known, v.close, v.distance = true, d2 < 180*180, math.sqrt(d2)
  if d2 >= 160*160 or d2 ~= d2 then return end
  local sign = v.dx and v.dx*l.x + v.dz*l.z < 0 and -1 or 1
  v.look:set(sign*l.x/sz, sign*l.y/sz, sign*l.z/sz)
  v.up:set(u.x/sy, u.y/sy, u.z/sy)
  -- Two LODs can overlap while fading. Keep the same representative in discovery order.
  local band = math.floor(v.distance / 2)
  for k = band - 1, band + 1 do
    local other = buckets[k]
    while other do
      if distance2(other.position, p) < 1.21 then return true end
      other = other.nextInBand
    end
  end
  v.nextInBand, buckets[band] = buckets[band], v
  near[#near + 1] = v
end

local function counts(n, known)
  return known > 0 and string.format('server %d near, %d known', n, known) or 'none found'
end

-- Clean needs model identities, not per-frame positions for spray and shadows.
-- Return only this frame's candidates. Report totals over the last sweep.
local function sampleBatch(camera, start)
  if #entries == 0 then status = 'none found' end
  for i = 1, math.min(12, #entries) do
    if clock() - start >= 0.00012 then break end
    if cursor >= #entries then cursor, seenNear, seenKnown = 0, 0, 0 end
    cursor = cursor + 1
    local v = entries[cursor]
    local before = #near
    local duplicate = sample(v, camera)
    if v.known and not duplicate then
      seenKnown = seenKnown + 1
      if #near > before then seenNear = seenNear + 1 end
    end
    if cursor == #entries then status = counts(seenNear, seenKnown) end
  end
end

local function update(sim, camera, jump, start, sparse)
  if frame == sim.frame then return end
  start = start or clock()
  local deadline = start + budget - uploadReserve
  frame, time = sim.frame, time + math.max(0, sim.dt)
  table.clear(near)
  table.clear(buckets)
  if serial ~= jump then
    for _, v in ipairs(entries) do reset(v) end
    serial = jump
  end
  if sparse then
    sampleBatch(camera, start)
  else
    local known = 0
    for i, v in ipairs(entries) do
      local duplicate
      -- Reading a model is the costly part. Beyond 70 m every fourth frame is enough, in between it is moved along
      if v.close and v.known and v.distance >= 70 and (i + frame) % 4 ~= 0 then
        duplicate = v.twin
        if not duplicate and v.distance < 160 then
          if v.dx then
            local p, way = v.position, v.speed * sim.dt
            p:set(p.x + v.dx * way, p.y, p.z + v.dz * way)
          end
          near[#near + 1] = v
        end
      elseif v.close or ((i + frame) % 8 == 0 and clock() < deadline) then
        duplicate = sample(v, camera)
        v.twin = duplicate
      end
      if v.known and not duplicate then known = known + 1 end
    end
    status = counts(#near, known)
  end
  -- Leave room for selection and uploads. Native AABB work cannot be preempted.
  if not scan and time >= nextScan then scan = coroutine.create(refresh) end
  for i = 1, 24 do
    if not scan or clock() >= deadline then break end
    local ok, pause = coroutine.resume(scan, sim)
    if not ok then
      scan = nil
      error(pause)
    end
    if coroutine.status(scan) == 'dead' then scan, nextScan = nil, time + 1.5 end
    if pause then break end
  end
  if clock() >= nextSave and dirty and #report > 0 then
    nextSave = clock() + 300
    local ok, written = pcall(save)
    dirty = not (ok and written)
    elapsed, peak, samples = 0, 0, 0
  end
  local cost = clock() - start
  elapsed, peak, samples = elapsed + cost, math.max(peak, cost), samples + 1
end

return function (sim, camera, jump, start, sparse)
  if failures < 3 then
    local ok = pcall(update, sim, camera, jump, start, sparse)
    if not ok then
      failures = failures + 1
      table.clear(near)
      status = failures >= 3 and 'disabled' or 'retrying'
    end
  end
  return near, status
end
