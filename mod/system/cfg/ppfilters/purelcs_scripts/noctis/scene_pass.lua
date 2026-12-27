--------
-- Noctis Realism: scene pass, registered in Pure as a custom HDR filter. Road sheen, local contrast and colour are done here, in
-- linear HDR and before Pure's exposure and film curve. `NoctisScene` is filled by Noctis_Realism.lua every frame.
--------

local folder = NoctisScene.folder
local buffers = {}
local camUp, camSide, camLook, camPos = vec3(), vec3(), vec3(), vec3()

-- One of two photographs of each kind per session, so only four are loaded. Mornings have the other ones than evenings
local skies, pick = {}, os.time()
for i, name in ipairs({ 'dusk_gold', 'dusk_rose', 'night_clear', 'night_clouds' }) do
  skies[i] = folder .. name .. (math.floor(pick / 2 ^ (i - 1)) % 2 == 1 and '2.dds' or '.dds')
end
local evening = { skies[1], skies[2] }
local morning = { evening[1]:find('2.dds', 1, true) and evening[1]:gsub('2%.dds', '.dds') or evening[1]:gsub('%.dds', '2.dds'),
  evening[2]:find('2.dds', 1, true) and evening[2]:gsub('2%.dds', '.dds') or evening[2]:gsub('%.dds', '2.dds') }

-- Boxes around the 16 nearest cars in view space, for cars.hlsl
local cars, nearest = {}, {}
for i = 0, 15 do cars[i] = { a = vec4(0, 0, 0, 0), b = vec4(0, 0, 0, 0), c = vec4(0, 0, 0, 0), e = vec4(0, 0, 0, 0) } end
local isTraffic = {}
-- Speed of other cars online, from how far they move: what the game reports for traffic of a server cannot be relied on
local moved = {}
local function realSpeed(car, dt)
  local m, p = moved[car.index], car.position
  if car.index == 0 then return car.speedMs end
  if not m or car.justJumped then
    moved[car.index] = { x = p.x, y = p.y, z = p.z, time = 0, speed = car.speedMs }
    return car.speedMs
  end
  m.time = m.time + dt
  if m.time > 0.2 then
    local x, y, z = p.x - m.x, p.y - m.y, p.z - m.z
    local v = math.sqrt(x * x + y * y + z * z) / m.time
    -- Faster than any car: it was moved to another place
    if v >= 140 or v ~= v then m.speed = car.speedMs else m.speed = m.speed + (v - m.speed) * 0.5 end
    m.x, m.y, m.z, m.time = p.x, p.y, p.z, 0
  end
  return math.max(m.speed, car.speedMs)
end
local function toView(out, x, y, z, w)
  out:set(x * camSide.x + y * camSide.y + z * camSide.z, x * camUp.x + y * camUp.y + z * camUp.z, x * camLook.x + y * camLook.y + z * camLook.z, w)
end
local bend = vec4()
local loaded, discover = pcall(dofile, folder .. 'traffic.lua')
local retained, pool = {}, {}
local function candidate(car, key, pos, distance, focused, trails)
  local visible = focused or ac.isVisibleInMainCamera(pos, 6, false)
  if not visible and not (trails and ac.isVisibleInMainCamera(pos, 50, false)) then return end
  local i = #nearest + 1
  local v = pool[i] or {}
  pool[i], nearest[i] = v, v
  v.car, v.key, v.visible = car, key, visible
  v.score = focused and -1 or distance * (retained[key] and 0.85 or 1) + (visible and 0 or 160)
end

local function nearer(a, b) return a.score < b.score end

local function updateCars(interior, s, b)
  local start = os.preciseClock()
  table.clear(nearest)
  local sim = ac.getSim()
  local trails = math.max(s.wet.x, s.snow.x) > 0.02 or s.spray > 0.01
  for i = 0, sim.carsCount - 1 do
    local car = ac.getCar(i)
    local focused = i == sim.focusedCar
    if car and not (interior and focused) and (focused or (car.isActive and car.distanceToCamera < 160)) then
      candidate(car, i, car.position, car.distanceToCamera, focused, trails)
    end
  end
  if loaded and discover then
    local found, status = discover(sim, camPos, s.jumpSerial, start)
    s.traffic = status
    for _, v in ipairs(found) do candidate(v, v, v.position, v.distance, false, trails) end
  else
    s.traffic = 'disabled'
  end
  table.sort(nearest, nearer)
  table.clear(retained)
  local bodies, spray = 0, 0
  for i = 0, 15 do
    local item, box = nearest[i + 1], cars[i]
    if item then
      local car = item.car
      retained[item.key] = true
      if item.visible then bodies = i + 1 end
      if type(item.key) == 'table' then
        local p, l, u = car.position, car.look, car.up
        toView(box.a, p.x - camPos.x, p.y - camPos.y, p.z - camPos.z, car.width * 0.5)
        toView(box.b, l.x, l.y, l.z, car.length * 0.5)
        toView(box.c, u.x, u.y, u.z, car.height * 0.5)
        box.e:set(math.clampN((car.speed - 5) / 20, 0, 1) * s.spray, car.bend, 1, 0)
      else
        local p, u, l, m, h = car.position, car.up, car.look, car.aabbCenter, car.aabbSize
        -- The box comes from the collider, which ends above the ground, and origin of a car is somewhere in it. Ground is below the wheels
        local ground = 0
        for w = 0, 3 do
          local wheel = car.wheels[w]
          local q = wheel.position
          ground = ground + ((q.x - p.x) * u.x + (q.y - p.y) * u.y + (q.z - p.z) * u.z - wheel.tyreRadius) / 4
        end
        if ground ~= ground or ground < -1 or ground > 0.3 then ground = 0 end
        local half = math.max(m.y + h.y / 2 - ground, 0.9) / 2
        local y = ground + half
        toView(box.a, p.x + u.x * y + l.x * m.z - camPos.x, p.y + u.y * y + l.y * m.z - camPos.y, p.z + u.z * y + l.z * m.z - camPos.z, h.x / 2)
        toView(box.b, l.x, l.y, l.z, h.z / 2)
        toView(box.c, u.x, u.y, u.z, half)
        local k = car.index
        if isTraffic[k] == nil then isTraffic[k] = (ac.getCarID(k) or ''):find('traffic') and 1 or 0.45 end
        -- How the way behind a car bends: change of direction per metre, sideways
        local w, speed, across = car.angularVelocity, realSpeed(car, sim.dt), 0
        if speed > 4 and w then
          toView(bend, (w.y * l.z - w.z * l.y) / speed, (w.z * l.x - w.x * l.z) / speed, (w.x * l.y - w.y * l.x) / speed, 0)
          local B, C = box.b, box.c
          across = bend.x * (B.y * C.z - B.z * C.y) + bend.y * (B.z * C.x - B.x * C.z) + bend.z * (B.x * C.y - B.y * C.x)
        end
        box.e:set(math.min(1, math.max(0, speed - 5) / 20) * s.spray, math.clampN(across == across and across or 0, -0.03, 0.03), k == sim.focusedCar and 0 or isTraffic[k], 0)
      end
      if box.e.x > 0.02 then spray = i + 1 end
    else
      box.a.w, box.e.x = 0, 0
    end
  end
  b.passScene.values.gCarCount = bodies
  b.passScene.values.gTrailCount = trails and math.min(#nearest, 16) or 0
  b.passCars.values.gCarCount, b.passCars.values.gTrailCount = bodies, b.passScene.values.gTrailCount
  b.passSpray.values.gCarCount = spray
end

-- Axes of the car around the camera, and where the camera is in it
local cabin = { side = vec4(1, 0, 0, 0), up = vec4(0, 1, 0, 0), look = vec4(0, 0, 1, 0) }
-- Cabins differ a lot, so this one is measured: rays from the eyes of the driver find both doors, the dashboard and the floor. Ambient light
-- goes where those are. Positions in the car: x to the passenger, y up, z ahead
local fit = { car = -1, tries = 0, box = vec4(), left = -0.5, right = 1.2, dash = 0.62, floor = -1.0, dashHeight = -0.40 }
local rayFrom, rayTo = vec3(), vec3()
local function measureCabin(car, index, toPassenger)
  fit.car, fit.left, fit.right, fit.dash, fit.floor, fit.dashHeight = index, -0.5, 1.2, 0.62, -1.0, -0.40
  local ok, err = pcall(function ()
    local root = ac.findNodes('carRoot:' .. index)
    local p, e, a, u, l = car.position, car.driverEyesPosition, car.side, car.up, car.look
    -- Which way the axis for sides points is checked by where the eyes are, see below
    local eyeSide = -toPassenger * math.abs(e.x)
    local function cast(x, y, z, dx, dy, dz, length)
      x = x * toPassenger + eyeSide; dx = dx * toPassenger
      y, z = y + e.y, z + e.z
      rayFrom:set(p.x + a.x * x + u.x * y + l.x * z, p.y + a.y * x + u.y * y + l.y * z, p.z + a.z * x + u.z * y + l.z * z)
      rayTo:set(a.x * dx + u.x * dy + l.x * dz, a.y * dx + u.y * dy + l.y * dz, a.z * dx + u.z * dy + l.z * dz)
      local hit = root:raycast(render.createRay(rayFrom, rayTo, length), nil, nil, nil, nil, -1)
      return hit and hit > 0 and hit or nil
    end
    local function nearest(low, high, ...)
      local best
      for _, v in ipairs({ ... }) do if v and v >= low and v <= high and (not best or v < best) then best = v end end
      return best
    end
    -- Doors, below the windows and ahead of the seat
    local l1, l2 = cast(0, -0.40, 0.30, -1, 0, 0, 1.2), cast(0, -0.45, 0.42, -1, 0, 0, 1.2)
    local r1, r2 = cast(0.35, -0.40, 0.42, 1, 0, 0, 1.8), cast(0.35, -0.48, 0.46, 1, 0, 0, 1.8)
    local d1, d2 = cast(0.42, -0.36, 0.1, 0, 0, 1, 1.6), cast(0.60, -0.40, 0.1, 0, 0, 1, 1.6)
    -- The floor is the lowest thing found: seats and the steering column are in the way of some rays
    local f1, f2, f3 = cast(0.10, -0.50, 0.45, 0, -1, 0, 1), cast(0.70, -0.50, 0.45, 0, -1, 0, 1), cast(0.60, -0.50, 0.30, 0, -1, 0, 1)
    -- Arms of the driver and armrests are in front of a door, so the further one of two hits counts
    local function furthest(low, high, a, b)
      a, b = a and a >= low and a <= high and a or nil, b and b >= low and b <= high and b or nil
      return a and b and math.max(a, b) or a or b
    end
    local left, right, dash, floor = furthest(0.32, 0.9, l1, l2), furthest(0.4, 1.4, r1, r2), nearest(0.2, 1.2, d1, d2), math.max(f1 or 0, f2 or 0, f3 or 0)
    if floor < 0.25 or floor > 0.9 then floor = nil end
    fit.left = left and -left + 0.03 or fit.left
    fit.right = right and 0.35 + right - 0.03 or fit.right
    fit.dash = dash and 0.1 + dash - 0.03 or fit.dash
    fit.floor = floor and -0.50 - floor + 0.06 or fit.floor
    ac.log(string.format('Noctis Realism: cabin of %s, doors %.2f and %.2f, dashboard %.2f, floor %.2f%s', ac.getCarID(index) or '?', fit.left, fit.right, fit.dash, fit.floor,
      left and right and dash and floor and '' or ', partly guessed'))
  end)
  if not ok then ac.log('Noctis Realism: cabin was not measured, ' .. tostring(err)) end
end

local function updateCabin(s)
  local sim = ac.getSim()
  local car = sim.focusedCar >= 0 and ac.getCar(sim.focusedCar)
  if s.cabin.w == 0 or not car then return end
  local a, u, l = car.side, car.up, car.look
  toView(cabin.side, a.x, a.y, a.z, 0)
  toView(cabin.up, u.x, u.y, u.z, 0)
  toView(cabin.look, l.x, l.y, l.z, 0)
  -- Sides are found from where the driver sits. X of car space is mirrored in some views, so it is taken from the axis itself
  s.ambient.w = car.driverEyesPosition.x > 0 and -1 or 1
  if fit.car ~= sim.focusedCar then measureCabin(car, sim.focusedCar, s.ambient.w) end
  -- The head moves, the car around it does not: where the eyes would be from here
  local p, e = car.position, car.driverEyesPosition
  local x, y, z = camPos.x - p.x, camPos.y - p.y, camPos.z - p.z
  local moved = (x * a.x + y * a.y + z * a.z) * s.ambient.w + math.abs(e.x)
  if moved ~= moved or math.abs(moved) > 0.5 then moved = 0 end
  local rise, ahead = math.clampN(x * u.x + y * u.y + z * u.z - e.y, -0.4, 0.4), math.clampN(x * l.x + y * l.y + z * l.z - e.z, -0.5, 0.5)
  cabin.side.w, cabin.up.w, cabin.look.w = moved, rise, ahead
  fit.box:set(fit.left, fit.right, fit.dash, fit.floor)
end

-- Mirrors are drawn by the game with Pure's sky. This puts the same sky there as in front of the car
local mirrorSky = {
  async = true, cacheKey = 1, blendMode = render.BlendMode.AlphaBlend, depthMode = render.DepthMode.ReadOnly, depth = 1e8,
  textures = { txNoise3D = folder .. 'noise3D.dds', txDuskGold = skies[1], txDuskRose = skies[2], txNightClear = skies[3], txNightClouds = skies[4] },
  values = { gMix = NoctisScene.skyMix, gTurn = NoctisScene.skyTurn, gDrift = NoctisScene.drift, gTintLow = NoctisScene.tintLow, gTintHigh = NoctisScene.tintHigh,
    gSky2 = NoctisScene.sky2, gSunWorld = vec4(), gMoonWorld = vec4(), gParams = vec4(), gScale = 1, gSunset = 1 },
  shader = folder .. 'mirror_sky.fx'
}
render.on('mirror.root.transparent', function ()
  if NoctisScene.active and NoctisScene.paint.x > 0.01 then render.fullscreenPass(mirrorSky) end
end)

-- Depth from above keeps covered roads dry. Defer the first redraw after a teleport.
local roof = { at = vec3(0, 1e8, 0), matrix = mat4x4(), pos = vec4(), down = vec3(0, -1, 0), north = vec3(0, 0, 1), from = vec3() }
local roofSize, roofRefreshDistance = 480, 85
local function updateRoof(s)
  roof.pos:set(camPos.x, camPos.y, camPos.z, 0)
  if roof.failed or (roof.after and ac.getSim().frame < roof.after) or math.max(s.wet.x, s.snow.x, s.skyTurn.z) < 0.01 then return end
  if not roof.shot then
    local ok, err = pcall(function ()
      roof.shot = ac.GeometryShot(ac.findNodes('trackRoot:yes'), vec2(512, 512), 1, true)
      roof.shot:setShadersType(render.ShadersType.SampleDepth)
      roof.shot:setOrthogonalParams(vec2(roofSize, roofSize), 600)
      roof.shot:setGrass(false)
      roof.shot:setSky(false)
      roof.shot:setParticles(false)
    end)
    if not ok then
      roof.failed = true
      return ac.log('Noctis Realism: no map of roofs, ' .. tostring(err))
    end
  end
  local dx, dz = camPos.x - roof.at.x, camPos.z - roof.at.z
  if dx * dx + dz * dz > roofRefreshDistance ^ 2 or math.abs(camPos.y - roof.at.y) > 60 then
    roof.at:set(camPos.x, camPos.y, camPos.z)
    roof.from:set(camPos.x + camLook.x * 90, camPos.y + 200, camPos.z + camLook.z * 90)
    roof.shot:update(roof.from, roof.down, roof.north, 0)
    roof.matrix:set(roof.shot:viewMatrix():mul(roof.shot:projectionMatrix()))
  end
  roof.pos.w = 2.2 / roofSize
end

-- Where the car heads to on the screen, and how fast it goes, for the streaks seen from the cockpit
local speed = vec4(0, 0.5, 0.5, 0)
local ahead, thrust = vec4(), 0
local function updateSpeed(s, tanX, tanY)
  local sim = ac.getSim()
  local car = sim.focusedCar >= 0 and ac.getCar(sim.focusedCar)
  speed.x = 0
  if not car or s.cabin.w == 0 then return end
  local v = car.velocity
  toView(ahead, v.x, v.y, v.z, 0)
  if ahead.z < 3 then return end
  speed.y = math.clampN(0.5 + 0.5 * ahead.x / (ahead.z * tanX), 0.2, 0.8)
  speed.z = math.clampN(0.5 - 0.5 * ahead.y / (ahead.z * tanY), 0.25, 0.75)
  speed.x = math.min(1, math.max(0, car.speedKmh - 40) / 170)
  -- Accelerating streaks the world at any speed
  local g = math.max(0, math.min(1, car.acceleration.z / 0.5)) * math.min(1, car.speedKmh / 40)
  thrust = thrust + (g - thrust) * math.min(1, sim.dt * (g > thrust and 7 or 2))
  speed.x = math.min(1.4, speed.x + 0.5 * thrust) * s.cockpitSpeed
end

local function create(size)
  local hdr, none = render.TextureFormat.R16G16B16A16.Float, render.AntialiasingMode.None
  local half = vec2(math.ceil(size.x / 2), math.ceil(size.y / 2))
  local quarter = vec2(math.ceil(size.x / 4), math.ceil(size.y / 4))
  local small = vec2(math.ceil(size.x / 16), math.ceil(size.y / 16))
  local eighth = vec2(math.ceil(size.x / 8), math.ceil(size.y / 8))
  local wetSize = vec2(math.ceil(size.x * 3 / 8), math.ceil(size.y * 3 / 8))
  local sheenSize = vec2(math.ceil(size.x * 3 / 16), math.ceil(size.y * 3 / 16))
  local sheenTexel = vec4(1 / sheenSize.x, 1 / sheenSize.y, 1 / size.x, 1 / size.y)
  local quarterTexel = vec4(1 / quarter.x, 1 / quarter.y, 0, 0)
  local s = NoctisScene
  local b = {
    output = ui.ExtraCanvas(size, 1, none, hdr),
    wetSize = wetSize, sheenSize = sheenSize, hdr = hdr, none = none, jumpSerial = s.jumpSerial, resetWhite = true, resetCabin = true,
    neutral = ui.ExtraCanvas(vec2(1, 1), 1, none, hdr),
    sheenRaw = ui.ExtraCanvas(sheenSize, 1, none, hdr),
    sheen = ui.ExtraCanvas(sheenSize, 1, none, hdr),
    sheenWide = ui.ExtraCanvas(sheenSize, 1, none, hdr),
    airRaw = ui.ExtraCanvas(small, 1, none, hdr),
    air = ui.ExtraCanvas(small, 1, none, hdr),
    glowRaw = ui.ExtraCanvas(eighth, 1, none, hdr),
    glow = ui.ExtraCanvas(eighth, 1, none, hdr),
    glowWide = ui.ExtraCanvas(eighth, 1, none, hdr),
    baseRaw = ui.ExtraCanvas(small, 1, none, render.TextureFormat.R16.Float),
    base = ui.ExtraCanvas(small, 1, none, render.TextureFormat.R16.Float),
    road = ui.ExtraCanvas(half, 1, none, render.TextureFormat.R8.UNorm),
    cabinLight = ui.ExtraCanvas(vec2(4, 1), 1, none, render.TextureFormat.R32G32B32A32.Float),
    cabinBefore = ui.ExtraCanvas(vec2(4, 1), 1, none, render.TextureFormat.R32G32B32A32.Float),
    cabinParams = vec4(1, 0, 0, 0),
    white = ui.ExtraCanvas(vec2(2, 1), 1, none, render.TextureFormat.R32G32B32A32.Float),
    whiteBefore = ui.ExtraCanvas(vec2(2, 1), 1, none, render.TextureFormat.R32G32B32A32.Float),
    whiteParams = vec4(1, 0, 0, 0),
    starParams = vec4(12, 0.055, 0, 0),
    cabinShadow = ui.ExtraCanvas(quarter, 1, none, render.TextureFormat.R8.UNorm),
    spray = ui.ExtraCanvas(quarter, 1, none, render.TextureFormat.R8.UNorm),
    rays = ui.ExtraCanvas(eighth, 1, none, hdr),
    sprayParams = vec4(),
    surfaceRaw = ui.ExtraCanvas(half, 1, none, hdr),
    surface = ui.ExtraCanvas(half, 1, none, hdr),
    average = ui.ExtraCanvas(eighth, 1, none, hdr),
    bounceMid = ui.ExtraCanvas(quarter, 1, none, hdr),
    bounce = ui.ExtraCanvas(quarter, 1, none, hdr),
    quarter = quarter,
    view = vec4(), up = vec4(), params = vec4(), toWorldX = vec4(), toWorldZ = vec4(), sheenValues = vec4(), glowParams = vec4(), wetParams = vec4(), sun = vec4(), moon = vec4(), skyTexel = vec4(),
  }
  -- Reuse only after the last reader has finished. Each pair has identical format and dimensions.
  b.carMask = b.surfaceRaw                  -- smooth reads raw normals before car classification
  b.source = b.sheen                        -- source -> sheenRaw -> sheen
  b.bounceRaw, b.starRaw = b.bounce, b.bounceMid
  b.raysRaw, b.glowTemp = b.average, b.average  -- average, then rays, then wide glow
  b.cabinShadowRaw = b.spray                -- cabin blur precedes spray
  b.passSource = {
    async = true, cacheKey = 1,
    textures = { txInput = 'dynamic::pp::hdr', ['txDepth.1'] = 'dynamic::pp::depth' },
    values = { gView = b.view, gUp = b.up, gParams = b.params, gTexel = sheenTexel },
    shader = folder .. 'source.fx'
  }
  b.passSheen = {
    async = true, cacheKey = 1,
    textures = { txInput = b.source, ['txDepth.1'] = 'dynamic::pp::depth', txRoad = b.road, txNoise3D = folder .. 'noise3D.dds' },
    values = { gView = b.view, gUp = b.up, gParams = b.params, gTexel = sheenTexel, gToWorldX = b.toWorldX, gToWorldZ = b.toWorldZ, gWet = s.wet },
    shader = folder .. 'sheen.fx'
  }
  b.passBlur = {
    async = true, cacheKey = 1,
    textures = { txInput = b.sheenRaw },
    shader = folder .. 'sheen_blur.fx'
  }
  b.passBase = {
    async = true, cacheKey = 1,
    textures = { txInput = 'dynamic::pp::hdr' },
    values = { gTexel = vec4(1 / small.x, 1 / small.y, 0, 0), gScale = 1 },
    shader = folder .. 'base.fx'
  }
  b.passAir = {
    async = true, cacheKey = 1,
    textures = { txInput = 'dynamic::pp::hdr', ['txDepth.1'] = 'dynamic::pp::depth' },
    values = { gView = b.view, gUp = b.up, gTexel = vec4(1 / small.x, 1 / small.y, 0, 0), gScale = 1, gWet = s.wet },
    shader = folder .. 'air.fx'
  }
  b.passGlow = {
    async = true, cacheKey = 1,
    textures = { txInput = 'dynamic::pp::hdr', ['txDepth.1'] = 'dynamic::pp::depth' },
    values = { gView = b.view, gUp = b.up, gParams = b.glowParams, gTexel = vec4(1 / eighth.x, 1 / eighth.y, 0, 0), gScale = 1, gWet = s.wet },
    shader = folder .. 'glow.fx'
  }
  b.passWet = {
    async = true, cacheKey = 1,
    textures = { txInput = 'dynamic::pp::hdr', ['txDepth.1'] = 'dynamic::pp::depth', txAir = b.air, txRoad = b.road, txNoise3D = folder .. 'noise3D.dds' },
    values = {
      gView = b.view, gUp = b.up, gParams = b.wetParams, gBudget = s.budget, gTexel = vec4(1 / size.x, 1 / size.y, 0, 0), gScale = 1, gWet = s.wet,
      gToWorldX = b.toWorldX, gToWorldZ = b.toWorldZ
    },
    shader = folder .. 'wet.fx'
  }
  local halfTexel, eighthTexel = vec4(1 / half.x, 1 / half.y, 0, 0), vec4(1 / eighth.x, 1 / eighth.y, 0, 0)
  b.passRoad = {
    async = true, cacheKey = 1, textures = { ['txDepth.1'] = 'dynamic::pp::depth' },
    values = { gView = b.view, gUp = b.up, gTexel = halfTexel, gWet = s.wet }, shader = folder .. 'road.fx'
  }
  b.passCabin = {
    async = true, cacheKey = 1, textures = { txInput = b.air, txBefore = b.cabinBefore },
    values = { gView = b.view, gParams = b.cabinParams }, shader = folder .. 'cabin_light.fx'
  }
  b.passSurface = {
    async = true, cacheKey = 1, textures = { ['txDepth.1'] = 'dynamic::pp::depth' },
    values = { gView = b.view, gUp = b.up, gTexel = halfTexel, gWet = s.wet }, shader = folder .. 'surface.fx'
  }
  b.passSmooth = {
    async = true, cacheKey = 1, textures = { txSurface = b.surfaceRaw }, values = { gView = b.view, gTexel = halfTexel }, shader = folder .. 'smooth.fx'
  }
  b.passCars = {
    async = true, cacheKey = 1, textures = { txSurface = b.surface, ['txDepth.1'] = 'dynamic::pp::depth' },
    values = { gView = b.view, gUp = b.up, gTexel = vec4(1 / size.x, 1 / size.y, 0, 0),
      gWet = s.wet, gCarCount = 0, gTrailCount = 0 }, shader = folder .. 'car_mask.fx'
  }
  b.passAverage = {
    async = true, cacheKey = 1, textures = { txInput = 'dynamic::pp::hdr', ['txDepth.1'] = 'dynamic::pp::depth' },
    values = { gView = b.view, gUp = b.up, gTexel = eighthTexel, gScale = 1, gWet = s.wet }, shader = folder .. 'average.fx'
  }
  b.passBounce = {
    async = true, cacheKey = 1, textures = { ['txDepth.1'] = 'dynamic::pp::depth', txSurface = b.surface, txAverage = b.average },
    values = { gView = b.view, gUp = b.up, gTexel = halfTexel, gWet = s.wet, gParams = vec4(3, 0, 0, 0) }, shader = folder .. 'bounce.fx'
  }
  b.passBlur1 = {
    async = true, cacheKey = 1, textures = { txInput = b.bounceRaw, txSurface = b.surface },
    values = { gTexel = quarterTexel, gParams = vec4(1, 0, 0, 0) }, shader = folder .. 'bounce_blur.fx'
  }
  b.passBlur2 = {
    async = true, cacheKey = 1, textures = { txInput = b.bounceMid, txSurface = b.surface },
    values = { gTexel = quarterTexel, gParams = vec4(2, 0, 0, 0) }, shader = folder .. 'bounce_blur.fx'
  }
  b.passSky = {
    async = true, cacheKey = 1,
    textures = { txInput = 'dynamic::pp::hdr', ['txDepth.1'] = 'dynamic::pp::depth', txNoise3D = folder .. 'noise3D.dds',
      txDuskGold = skies[1], txDuskRose = skies[2], txNightClear = skies[3], txNightClouds = skies[4] },
    values = { gView = b.view, gUp = b.up, gParams = s.paint, gMix = s.skyMix, gTurn = s.skyTurn, gDrift = s.drift, gTintLow = s.tintLow, gTintHigh = s.tintHigh, gSky2 = s.sky2, gTexel = b.skyTexel, gSun = b.sun, gMoon = b.moon, gToWorldX = b.toWorldX, gToWorldZ = b.toWorldZ,
      gScale = 1, gSunset = 1 },
    shader = folder .. 'sky.fx'
  }
  b.passWhite = {
    async = true, cacheKey = 2, textures = { txInput = b.air, txBefore = b.whiteBefore, ['txDepth.1'] = 'dynamic::pp::depth' },
    values = { gParams = b.whiteParams, gSun = b.sun, gView = b.view }, shader = folder .. 'white.fx'
  }
  b.passStar = {
    async = true, cacheKey = 1, textures = { txInput = 'dynamic::pp::hdr', ['txDepth.1'] = 'dynamic::pp::depth' },
    values = { gView = b.view, gUp = b.up, gParams = b.starParams, gScale = 1 }, shader = folder .. 'star.fx'
  }
  b.passSpray = {
    async = true, cacheKey = 1, textures = { ['txDepth.1'] = 'dynamic::pp::depth', txNoise3D = folder .. 'noise3D.dds' },
    values = { gCarCount = 0, gTrailCount = 0, gView = b.view, gUp = b.up, gTexel = quarterTexel, gWet = s.wet, gBudget = s.budget, gParams = b.sprayParams }, shader = folder .. 'spray.fx'
  }
  b.passRays = {
    async = true, cacheKey = 1, textures = { txInput = 'dynamic::pp::hdr', ['txDepth.1'] = 'dynamic::pp::depth' },
    values = { gView = b.view, gUp = b.up, gSun = b.sun, gWet = s.wet, gScale = 1 }, shader = folder .. 'rays.fx'
  }
  b.passCabinShadow = {
    async = true, cacheKey = 1, textures = { ['txDepth.1'] = 'dynamic::pp::depth', txSurface = b.surface, txCabinLight = b.cabinLight },
    values = { gView = b.view, gUp = b.up, gWet = s.wet }, shader = folder .. 'cabin_shadow.fx'
  }
  b.neutral:clear(rgbm(0, 0, 0, 1))
  b.passScene = {
    async = true, cacheKey = 1,
    textures = { txInput = 'dynamic::pp::hdr', ['txDepth.1'] = 'dynamic::pp::depth', txCarMask = b.carMask, txSheen = b.sheen, ['txBase.1'] = b.base, ['txRoof.1'] = b.base,
      txSheenWide = b.sheenWide, txAir = b.air, txGlow = b.glow, txGlowWide = b.glowWide,
      txWet = b.neutral, txWetSoft = b.neutral, txNoise3D = folder .. 'noise3D.dds',
      txRoad = b.road, txWhite = b.white, txStar = b.neutral, txCabinLight = b.cabinLight, txCabinShadow = b.cabinShadow, txSpray = b.spray, txRays = b.rays, txSurface = b.surface, txBounce = b.bounce, txDuskGold = skies[1], txDuskRose = skies[2], txNightClear = skies[3], txNightClouds = skies[4] },
    values = { gCarCount = 0, gTrailCount = 0,
      gView = b.view, gUp = b.up, gTexel = vec4(1 / size.x, 1 / size.y, 0, 0), gBudget = s.budget, gMaterial = s.material, gCabin = s.cabin, gMist = s.mist, gFilm = s.film, gAmbient = s.ambient, gCabS = cabin.side, gCabU = cabin.up, gCabL = cabin.look, gMix = s.skyMix, gTurn = s.skyTurn, gDrift = s.drift, gTintLow = s.tintLow, gTintHigh = s.tintHigh, gSky2 = s.sky2, gSnow = s.snow, gCity = s.city, gSheen = b.sheenValues, gScale = 1,
      gWhite = s.white, gLow = s.low, gHigh = s.high, gTone = s.tone, gLook = s.look, gLand = s.land, gSky = s.sky,
      gAir = s.air, gCityLow = s.cityLow, gCityHigh = s.cityHigh, gSun = b.sun, gSkyLow = s.skyLow, gSkyHigh = s.skyHigh, gSkyLit = s.skyLit, gSkyShade = s.skyShade, gMoon = b.moon, gSunset = 0, gPaint = 0, gHaze = s.skyHaze,
      gSpeed = speed, gCamera = s.camera, gFit = fit.box, gRoof = roof.matrix, gRoofAt = roof.pos, gWet = s.wet, gToWorldX = b.toWorldX, gToWorldZ = b.toWorldZ
    },
    shader = folder .. 'scene.fx'
  }
  for i = 0, 15 do
    for _, v in ipairs({ b.passScene.values, b.passSpray.values, b.passCars.values }) do
      v['gCarA' .. i], v['gCarB' .. i], v['gCarC' .. i], v['gCarE' .. i] = cars[i].a, cars[i].b, cars[i].c, cars[i].e
    end
  end
  return b
end

-- Saves the untouched HDR picture with distance in alpha, plus what is needed to repeat all of Noctis and Pure on it offline. This is
-- for tuning on real light in place of screenshots. Stays on this PC: Documents/Assetto Corsa/cfg/extension/state/noctis_realism
local function capture(params, input)
  local n, f = params.cameraNearPlane, params.cameraFarPlane
  local canvas = ui.ExtraCanvas(vec2(1280, 720), 1, render.AntialiasingMode.None, render.TextureFormat.R32G32B32A32.Float)
  canvas:updateWithShader({
    textures = { txInput = input, ['txDepth.1'] = 'dynamic::pp::depth' },
    values = { gNear = n, gFar = f },
    shader = [[float4 main(PS_IN pin) {
      float d = txDepth.SampleLevel(samPointClamp, pin.Tex, 0);
      return float4(txInput.SampleLevel(samLinearClamp, pin.Tex, 0).rgb, d >= 0.9999995 ? 1e6 : gNear * gFar / (gFar - d * (gFar - gNear)));
    }]]
  })
  local data = canvas:encode()
  canvas:dispose()
  if not data then return ac.log('Noctis Realism: frame was not captured') end
  local dir = ac.getFolder(ac.FolderID.ExtCfgState) .. '\\noctis_realism'
  io.createDir(dir)
  local name = dir .. '\\frame_' .. os.time()
  io.save(name .. '.dds', data)
  io.save(name .. '.json', JSON.stringify({ near = n, far = f, fov = params.cameraVerticalFOVRad, up = { camSide.y, camUp.y, camLook.y },
    exposure = pure.exposure.getValue(), gamma = ac.getPpTonemapGamma(), mood = NoctisScene.mood }))
  ac.log('Noctis Realism: frame captured')
end

local cabinOut
local softRaw, softOut, softSize, cabinSize
-- Only the cabin, so nothing of the bright road bleeds into its edges. Alpha: how much of a texel is cabin
local softPass = { async = true, cacheKey = 1, textures = { ['txDepth.1'] = 'dynamic::pp::depth' }, values = { gNear = 0.1, gFar = 1000 }, shader = [[float4 main(PS_IN pin) {
  float d = txDepth.SampleLevel(samPointClamp, pin.Tex, 0), z = gNear * gFar / (gFar - d * (gFar - gNear));
  float cabin = 1 - smoothstep(1.6, 2.2, z);
  return float4(min(max(txInput.SampleLevel(samLinearClamp, pin.Tex, 0).rgb, 0), 1e4) * cabin, cabin);
}]] }
local cabinPass = { async = true, cacheKey = 3, textures = { ['txDepth.1'] = 'dynamic::pp::depth', txSoft = 'color::#00000000' }, values = { gSoft = 0, gDim = 0, gRed = 1, gScale = 1, gNear = 0.1, gFar = 1000 }, shader = [[float4 main(PS_IN pin) {
  float d = txDepth.SampleLevel(samPointClamp, pin.Tex, 0), z = gNear * gFar / (gFar - d * (gFar - gNear));
  float3 c = max(txInput.SampleLevel(samPointClamp, pin.Tex, 0).rgb, 0);
  [branch]
  if (gSoft > 0) {
    // Hands and wheel are closest and get the most, the edge of the dashboard the least
    float4 soft = txSoft.SampleLevel(samLinearClamp, pin.Tex, 0);
    c = lerp(c, soft.rgb / max(soft.a, 1e-3), saturate(gSoft * soft.a * (1 - smoothstep(0.5, 2.2, z) * 0.6)));
  }
  c *= exp2(gDim * (1 - smoothstep(2.4, 4, z)));
  // Red light far above white comes out of a film curve orange or yellow. Held back it stays red. Indicators and street lamps have
  // too much green to count, and the sky is left alone
  float level = c.r * gScale, red = gRed * smoothstep(0.42, 0.22, c.g / (c.r + 1e-7)) * smoothstep(0.6, 1.6, level) * (d < 0.9999995 ? 1 : 0);
  float held = 1.1 + 0.5 * (1 - exp(-max(level - 1.1, 0) * 0.25));
  c = lerp(c, float3(min(level, held), min(c.gb * gScale, held * float2(0.035, 0.03))) / gScale, red);
  return float4(c, 1);
}]] }
-- Tail lights stay red and the cabin can be darker, everything else is left as Pure draws it
local function finish(params, size, input)
  local soft = math.min(1, NoctisScene.soft)
  if NoctisScene.dim >= 0 and NoctisScene.red <= 0 and soft <= 0.02 then return input end
  if not cabinOut or cabinSize ~= size.x * 10000 + size.y then cabinSize = size.x * 10000 + size.y cabinOut = ui.ExtraCanvas(size, 1, render.AntialiasingMode.None, render.TextureFormat.R16G16B16A16.Float) end
  cabinPass.textures.txInput = input
  local v = cabinPass.values
  v.gSoft = 0
  if soft > 0.02 then
    local half = vec2(math.floor(size.x / 2), math.floor(size.y / 2))
    if not softRaw or softSize ~= size.x * 10000 + size.y then
      softSize = size.x * 10000 + size.y
      softRaw, softOut = ui.ExtraCanvas(half, 1, render.AntialiasingMode.None, render.TextureFormat.R16G16B16A16.Float), ui.ExtraCanvas(half, 1, render.AntialiasingMode.None, render.TextureFormat.R16G16B16A16.Float)
    end
    softPass.textures.txInput, softPass.values.gNear, softPass.values.gFar = input, params.cameraNearPlane, params.cameraFarPlane
    if softRaw:updateWithShader(softPass) then
      softOut:gaussianBlurFrom(softRaw, NoctisScene.soft > 1 and 23 or 15)
      cabinPass.textures.txSoft, v.gSoft = softOut, soft
    end
  end
  v.gDim, v.gRed, v.gScale, v.gNear, v.gFar = NoctisScene.dim, NoctisScene.red, NoctisScene.scale, params.cameraNearPlane, params.cameraFarPlane
  return cabinOut:updateWithShader(cabinPass) and cabinOut or input
end
---@param params ac.PostProcessingParameters
---@param size vec2
local function draw(params, exposure, mainPass, updateExposure, size, input)
  -- Secondary views stay plain Pure: they are small, and depth belongs to the main one
  if not mainPass then return input end
  if NoctisScene.light and NoctisScene.paint.x <= 0.01 and not NoctisScene.capture then return finish(params, size, input) end

  local key = size.x * 10000 + size.y
  local b = buffers[key]
  if not b then
    buffers = {}
    b = create(size)
    buffers[key] = b
  end

  local s = NoctisScene
  if b.jumpSerial ~= s.jumpSerial then
    b.jumpSerial, b.resetWhite, b.resetCabin = s.jumpSerial, true, true
    thrust, speed.x = 0, 0
    table.clear(moved)
    roof.pos.w, roof.at.y, roof.after = 0, 1e8, ac.getSim().frame + 3
  end
  local near, far = params.cameraNearPlane, params.cameraFarPlane
  local tanY = math.tan(params.cameraVerticalFOVRad / 2)
  ac.getCameraUpTo(camUp)
  ac.getCameraSideTo(camSide)
  ac.getCameraForwardTo(camLook)
  b.view:set(tanY * size.x / size.y, tanY, near * far, far - near)
  b.up:set(camSide.y, camUp.y, camLook.y, far)

  if s.capture then
    s.capture = false
    local ok, err = pcall(capture, params, input)
    if not ok then ac.log('Noctis Realism: capture failed, ' .. tostring(err)) end
  end

  -- Rows turning a view space position into world X and Z. Wrapped where all patterns repeat, so there is enough precision far from origin
  ac.getCameraPositionTo(camPos)
  b.toWorldX:set(camSide.x, camUp.x, camLook.x, camPos.x % 9522)
  b.toWorldZ:set(camSide.z, camUp.z, camLook.z, camPos.z % 9522)

  local sun = pure.stellar.getSunDirection()
  b.sun:set(sun.x * camSide.x + sun.y * camSide.y + sun.z * camSide.z, sun.x * camUp.x + sun.y * camUp.y + sun.z * camUp.z,
    sun.x * camLook.x + sun.y * camLook.y + sun.z * camLook.z, s.sun)
  local moon = pure.stellar.getMoonDirection()
  b.moon:set(moon.x * camSide.x + moon.y * camSide.y + moon.z * camSide.z, moon.x * camUp.x + moon.y * camUp.y + moon.z * camUp.z,
    moon.x * camLook.x + moon.y * camLook.y + moon.z * camLook.z, 0.25 + 0.35 * s.mood.night)

  -- Painted sky goes in first, so all passes below see it
  local paint = 0
  local dusk = s.morning and morning or evening
  for _, p in ipairs({ b.passSky, b.passScene, mirrorSky }) do p.textures.txDuskGold, p.textures.txDuskRose = dusk[1], dusk[2] end
  mirrorSky.values.gScale, mirrorSky.values.gSunset = s.scale, s.skyColour
  mirrorSky.values.gParams.x = s.paint.x
  mirrorSky.values.gSunWorld:set(sun.x, sun.y, sun.z, 0)
  mirrorSky.values.gMoonWorld:set(moon.x, moon.y, moon.z, 0)
  if s.paint.x > 0.01 then
    if not b.painted then b.painted = ui.ExtraCanvas(size, 1, b.none, b.hdr) end
    b.skyTexel:set(1 / size.x, 1 / size.y, s.skyTime, s.mood.night)
    b.passSky.textures.txInput = input
    b.passSky.values.gScale, b.passSky.values.gSunset = s.scale, s.skyColour
    if b.painted:updateWithShader(b.passSky) then input, paint = b.painted, 1 end
  end
  if s.light then return finish(params, size, input) end
  b.passScene.values.gPaint, b.passScene.values.gSunset = paint, s.sunset

  updateCars(ac.isInteriorView(), s, b)
  updateCabin(s)
  updateRoof(s)
  updateSpeed(s, tanY * size.x / size.y, tanY)
  if roof.shot then b.passScene.textures['txRoof.1'] = roof.shot:depth() or b.base end
  if not b.road:updateWithShader(b.passRoad) then return input end
  if not (b.surfaceRaw:updateWithShader(b.passSurface) and b.surface:updateWithShader(b.passSmooth)) then return input end
  if (b.passCars.values.gCarCount > 0 or b.passCars.values.gTrailCount > 0)
      and not b.carMask:updateWithShader(b.passCars) then return input end
  local needBounce = s.budget.y > 0 and (s.material.w > 0.001 or s.cabin.w > 0)
  b.passScene.textures.txBounce = needBounce and b.bounce or b.neutral
  if needBounce then
    b.passAverage.textures.txInput, b.passAverage.values.gScale = input, s.scale
    if not (b.average:updateWithShader(b.passAverage) and b.bounceRaw:updateWithShader(b.passBounce)
      and b.bounceMid:updateWithShader(b.passBlur1) and b.bounce:updateWithShader(b.passBlur2)) then return input end
  end

  local sheenReady = false
  if s.sheen > 0 then
    b.params:set(s.roughness, 40 / s.scale, 0, 0)
    b.passSource.textures.txInput = input
    sheenReady = b.source:updateWithShader(b.passSource)
    sheenReady = b.sheenRaw:updateWithShader(b.passSheen) and sheenReady
    sheenReady = b.sheen:updateWithShader(b.passBlur) and sheenReady
    if sheenReady then b.sheenWide:gaussianBlurFrom(b.sheen, 35) end
  end
  b.sheenValues:set(sheenReady and s.sheen or 0, s.shoulder, b.sheenSize.x, b.sheenSize.y)

  -- Until shaders are compiled Pure's own picture stays on the screen
  b.passBase.textures.txInput = input
  b.passBase.values.gScale = s.scale
  if not b.baseRaw:updateWithShader(b.passBase) then return input end
  b.base:gaussianBlurFrom(b.baseRaw, 23)

  b.passAir.textures.txInput, b.passGlow.textures.txInput = input, input
  b.passAir.values.gScale, b.passGlow.values.gScale = s.scale, s.scale
  b.glowParams.x = s.glowFrom
  if not b.airRaw:updateWithShader(b.passAir) or not b.glowRaw:updateWithShader(b.passGlow) then return input end
  b.air:gaussianBlurFrom(b.airRaw, 35)
  -- Swap only after a successful draw so an async miss cannot advance history.
  b.whiteParams.x = b.resetWhite and 1 or math.min(1, ac.getSim().dt * 0.9 + 0.001)
  b.passWhite.textures.txBefore = b.white
  if not b.whiteBefore:updateWithShader(b.passWhite) then return input end
  b.whiteBefore, b.white = b.white, b.whiteBefore
  b.passScene.textures.txWhite, b.resetWhite = b.white, false
  if s.cabin.w > 0 then
    b.cabinParams.x = b.resetCabin and 1 or math.min(1, ac.getSim().dt * 9 + 0.02)
    b.passCabin.textures.txBefore = b.cabinLight
    if not b.cabinBefore:updateWithShader(b.passCabin) then return input end
    b.cabinBefore, b.cabinLight = b.cabinLight, b.cabinBefore
    b.passScene.textures.txCabinLight, b.resetCabin = b.cabinLight, false
    b.passCabinShadow.textures.txCabinLight = b.cabinLight
    if not b.cabinShadowRaw:updateWithShader(b.passCabinShadow) then return input end
    b.cabinShadow:gaussianBlurFrom(b.cabinShadowRaw, 15)
  end
  local spraying = s.spray > 0.01 and b.passSpray.values.gCarCount > 0
  if spraying then
    b.sprayParams.x = s.skyTime
    if not b.spray:updateWithShader(b.passSpray) then return input end
  end
  b.passScene.textures.txSpray = spraying and b.spray or b.neutral
  if s.sky2.w > 0.001 then
    b.passRays.textures.txInput, b.passRays.values.gScale = input, s.scale
    if not b.raysRaw:updateWithShader(b.passRays) then return input end
    b.rays:gaussianBlurFrom(b.raysRaw, 15)
  elseif b.raysReady then
    b.rays:clear(rgbm(0, 0, 0, 0))
  end
  b.raysReady = s.sky2.w > 0.001
  if s.camera.w >= 0.06 and s.budget.x > 0 then
    if not b.star then
      b.star = ui.ExtraCanvas(b.quarter, 1, b.none, b.hdr)
      b.passScene.textures.txStar = b.star
    end
    b.passStar.textures.txInput, b.passStar.values.gScale = input, s.scale
    if not b.starRaw:updateWithShader(b.passStar) then return input end
    b.star:gaussianBlurFrom(b.starRaw, 7)
  end
  b.glow:gaussianBlurFrom(b.glowRaw, 15)
  -- Twice, or edges of the kernel show up as straight lines in the sky
  b.glowTemp:gaussianBlurFrom(b.glowRaw, 63)
  b.glowWide:gaussianBlurFrom(b.glowTemp, 63)

  if s.wet.x > 0 then
    if not b.wet then
      b.wet = ui.ExtraCanvas(b.wetSize, 1, b.none, b.hdr)
      b.wetSoft = ui.ExtraCanvas(b.wetSize, 1, b.none, b.hdr)
      b.wetNear = ui.ExtraCanvas(b.wetSize, 1, b.none, b.hdr)
      b.passScene.textures.txWet, b.passScene.textures.txWetSoft = b.wetNear, b.wetSoft
    end
    b.wetParams:set(s.ripples, 16 / s.scale, s.mood.rain, s.skyTime % 3600)
    b.passWet.textures.txInput = input
    b.passWet.values.gScale = s.scale
    if not b.wet:updateWithShader(b.passWet) then return input end
    b.wetSoft:gaussianBlurFrom(b.wet, 15)
    -- A far lamp is hit by a single ray, and one texel of this size would be a bright square on the road
    b.wetNear:gaussianBlurFrom(b.wet, 7)
  end

  b.passScene.textures.txInput = input
  b.passScene.values.gScale = s.scale
  if not b.output:updateWithShader(b.passScene) then return input end
  -- The other looks darken the cabin and hold red lamps themselves
  if s.soft <= 0.02 then return b.output end
  local dim, red = s.dim, s.red
  s.dim, s.red = 0, 0
  local done = finish(params, size, b.output)
  s.dim, s.red = dim, red
  return done
end

SPICE_HDR__addFilter('NoctisScene', draw, function () end, function () return NoctisScene.active end)
