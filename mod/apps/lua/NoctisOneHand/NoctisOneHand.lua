-- Noctis One Hand: the right hand steers, the left can reach for the lights or horn.
-- Works on the driver the car already has. Changes the picture only: no car files, no physics, no input.
-- With the app Real Driver Hands by Neo FX (separate, optional) its driver model is used, and its finger, grip and
-- crash movements are kept: each frame they are read as the difference from the game's own pose and added to this one.
-- Matrices here are 12 numbers, rows x, y, z and position, in the space of the car: x left, y up, z forward.

local sqrt, sin, cos, atan2, abs, max, min, floor, rad, pi = math.sqrt, math.sin, math.cos, math.atan2, math.abs, math.max, math.min, math.floor, math.rad, math.pi
local SECTORS = 48

local skin = require('skin')
local set = ac.storage({ on = true, rest = true, gestures = true, move = true, place = 38, light = 0.5, realistic = true, sheen = 1 }, 'all')
local function fitOf(id) return ac.storage({ size = 0, depth = 0, up = 0, side = 0, stalkHeight = 0, stalkReach = 0 }, 'fit2_' .. id .. '_') end
local carID = ac.getCarID(0)
local fit = fitOf(carID) -- millimetres, for this car

-- Vectors
local function v(x, y, z) return { x, y, z } end
local function add(a, b, k) k = k or 1 return { a[1] + b[1] * k, a[2] + b[2] * k, a[3] + b[3] * k } end
local function mul(a, k) return { a[1] * k, a[2] * k, a[3] * k } end
local function dot(a, b) return a[1] * b[1] + a[2] * b[2] + a[3] * b[3] end
local function cross(a, b) return { a[2] * b[3] - a[3] * b[2], a[3] * b[1] - a[1] * b[3], a[1] * b[2] - a[2] * b[1] } end
local function len(a) return sqrt(dot(a, a)) end
local function unit(a) return mul(a, 1 / max(len(a), 1e-9)) end
local function mix(a, b, k) return a + (b - a) * k end
local function smooth(a, b, x) local t = max(0, min(1, (x - a) / (b - a))) return t * t * (3 - 2 * t) end
local function blend(a, b, k) return { mix(a[1], b[1], k), mix(a[2], b[2], k), mix(a[3], b[3], k) } end

-- Matrices
local function row(m, i) return { m[i * 3 - 2], m[i * 3 - 1], m[i * 3] } end
local function rows(x, y, z, p) return { x[1], x[2], x[3], y[1], y[2], y[3], z[1], z[2], z[3], p[1], p[2], p[3] } end
local function times(a, b) -- first a, then b
  local o = {}
  for i = 0, 3 do
    local x, y, z = a[i * 3 + 1], a[i * 3 + 2], a[i * 3 + 3]
    for j = 1, 3 do o[i * 3 + j] = x * b[j] + y * b[3 + j] + z * b[6 + j] + (i == 3 and b[9 + j] or 0) end
  end
  return o
end
local function inverse(m)
  local x, y, z, p = row(m, 1), row(m, 2), row(m, 3), row(m, 4)
  local a, b, c = cross(y, z), cross(z, x), cross(x, y)
  local d = 1 / dot(x, a) a, b, c = mul(a, d), mul(b, d), mul(c, d)
  return { a[1], b[1], c[1], a[2], b[2], c[2], a[3], b[3], c[3], -dot(p, a), -dot(p, b), -dot(p, c) }
end
local function turn(axis, a) -- rotation about an axis
  local k, s, c = unit(axis), sin(a), cos(a) local x, y, z, C = k[1], k[2], k[3], 1 - c
  return { c + x * x * C, x * y * C + z * s, x * z * C - y * s, y * x * C - z * s, c + y * y * C, y * z * C + x * s, z * x * C + y * s, z * y * C - x * s, c + z * z * C, 0, 0, 0 }
end
local function swing(a, b) -- shortest rotation from one direction to another
  a, b = unit(a), unit(b) local c = cross(a, b) local s = len(c)
  if s < 1e-6 then return { 1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0 } end
  return turn(c, atan2(s, dot(a, b)))
end
local function placed(m, p) return { m[1], m[2], m[3], m[4], m[5], m[6], m[7], m[8], m[9], p[1], p[2], p[3] } end

-- Nodes of the game
local function read(raw)
  local a, b, c, d = raw.row1, raw.row2, raw.row3, raw.row4
  return { a.x, a.y, a.z, b.x, b.y, b.z, c.x, c.y, c.z, d.x, d.y, d.z }
end
local function write(raw, m)
  local a, b, c, d = raw.row1, raw.row2, raw.row3, raw.row4
  a.x, a.y, a.z, b.x, b.y, b.z = m[1], m[2], m[3], m[4], m[5], m[6]
  c.x, c.y, c.z, d.x, d.y, d.z = m[7], m[8], m[9], m[10], m[11], m[12]
end
local function chain(node, top) -- nodes from this one up to the car
  local o = {}
  for _ = 1, 40 do
    -- BODYTR holds where the car is on the map and which way it points. All of this works inside the car
    if not node or #node == 0 or node:name(1) == top or node:name(1) == 'BODYTR' then break end
    local raw = node:getTransformationRaw()
    if raw then o[#o + 1] = { raw = raw, name = node:name(1) } end
    node = node:getParent()
  end
  return o
end
local function inCar(c, from, live) -- live: matrices by node name used instead of the game's own
  local m
  for i = from or 1, #c do
    local l = live and live[c[i].name] or read(c[i].raw)
    m = m and times(m, l) or l
  end
  return m
end

local rig, rim, note, clock = nil, nil, 'Waiting for the driver', 0
local FINGERS, STEPS = { 'Index', 'Middle', 'Ring', 'Pinkie' }, { 8, 12, 14 }
local LIFT = { 1.9, 1.0, 1.2 }

-- The app Dark Empress draws another car with its own driver and wheel over this one. While it is in view it stores a
-- number here, a new one for each time it is fitted, and 0 before it removes anything
local guest = 0
local function find()
  local root = ac.findNodes(guest > 0 and 'EM_BODY' or 'carRoot:0')
  if #root == 0 then return nil, 'No car to sit in' end
  local top = root:name(1)
  local function get(n) local r = root:findNodes(n) if #r == 0 then return nil end return r:at(1) end
  local o = { wheel = get('STEER_HR'), chains = {}, raw = {}, names = {}, above = {} }
  if not o.wheel then return nil, 'This car has no steering wheel to hold' end
  o.steer = chain(o.wheel, top) o.top = top
  local names = { 'RIG_Leg_L', 'RIG_Shin_L' }
  for _, s in ipairs { 'R', 'L' } do
    for _, k in ipairs { 'Arm', 'ForeArm', 'ForeArm_END', 'HAND' } do names[#names + 1] = 'RIG_' .. k .. '_' .. s end
    for i = 1, 3 do
      names[#names + 1] = 'HAND_' .. s .. '_Thumb' .. i
      for _, f in ipairs(FINGERS) do names[#names + 1] = 'HAND_' .. f .. (i + (s == 'R' and 3 or 0)) end
    end
  end
  for _, n in ipairs(names) do
    local node = get('DRIVER:' .. n)
    if not node then return nil, 'This driver model has another skeleton' end
    o.chains[n] = chain(node, top) o.raw[n] = o.chains[n][1].raw o.names['DRIVER:' .. n] = n
  end
  local up = get('DRIVER:RIG_Arm_R'):getParent() -- Real Driver hangs its own driver somewhere above the car's
  for _ = 1, 40 do
    if #up == 0 then break end
    if not up:name(1):find('^DRIVER:') then o.above[#o.above + 1] = up end
    if up:name(1) == top then break end
    up = up:getParent()
  end
  if guest > 0 then o.home = {} for n, raw in pairs(o.raw) do o.home[n] = read(raw) end end
  return o
end

-- All copies of the bones that are drawn: body, sleeves, watches and rings of Real Driver, or the car's own driver.
-- Found again each frame, because Real Driver can replace them at any time
local lit, skinError = 0, nil
local function relight(driver)
  lit = 0.5
  local dark = set.realistic and smooth(86, 98, ac.getSunAngle()) or 0 -- only the lights of the cabin are left, and they are close
  local ok, err = pcall(skin.sync, driver, set.realistic, set.sheen, set.light * (1 - 0.5 * dark))
  if not ok and skinError ~= err then ac.log('Noctis skin: ' .. tostring(err)) end
  skinError = err
end
local function releaseSkin()
  if not rig then return end
  for _, parent in ipairs(rig.above) do
    local kids = parent:getChildren()
    for i = 1, #kids do
      if kids:name(i) == 'RDP_DRIVER_REPLACEMENT' then skin.sync(kids:at(i), false, 0, set.light) end
    end
  end
end
ac.onRelease(function() pcall(releaseSkin) end)
local function drawn()
  for _, parent in ipairs(rig.above) do
    local kids = parent:getChildren()
    for i = 1, #kids do
      if kids:name(i) == 'RDP_DRIVER_REPLACEMENT' and kids:isActive(i) then
        local all, o = kids:at(i):findNodes('DRIVER:?'), {}
        for j = 1, #all do
          local n = rig.names[all:name(j)]
          if n then
            o[n] = o[n] or {}
            o[n][#o[n] + 1] = all:at(j):getTransformationRaw()
          end
        end
        if o.RIG_HAND_R and o.RIG_HAND_L then
          if lit <= 0 then relight(kids:at(i)) end
          return o, true
        end
      end
    end
  end
  local o = {}
  for n, raw in pairs(rig.raw) do o[n] = { raw } end
  return o, false
end

-- Real Driver does not copy the car's seat position to its own driver. In some cars it holds the height or even
-- which side the driver sits on, so this runs also when one-handed driving is off or has stopped
local function seatDriver()
  local all = ac.findNodes('carRoot:0'):findNodes('DRIVER:DRIVER')
  if #all < 2 then return end
  local native, copies = nil, {}
  for i = 1, #all do
    local node = all:at(i) local up, copy = node:getParent(), false
    for _ = 1, 40 do
      if not up or #up == 0 then break end
      if up:name(1) == 'RDP_DRIVER_REPLACEMENT' then copy = true break end
      up = up:getParent()
    end
    local raw = node:getTransformationRaw()
    if raw then
      if copy then copies[#copies + 1] = raw else native = native or raw end
    end
  end
  if native then for _, c in ipairs(copies) do write(c, read(native)) end end
end

local function wheelAxes(m)
  local x, y, z = unit(row(m, 1)), unit(row(m, 2)), unit(row(m, 3))
  return x, y, z, row(m, 4)
end

-- The rim in sectors, clockwise from the top: radius of the middle of the tube, depth, half the thickness
local function rimOfMesh(W)
  local inv, sc, far, pts = inverse(W), len(row(W, 1)), {}, {}
  local meshes = rig.wheel:findMeshes('?')
  for i = 1, #meshes do
    local mesh = meshes:at(i) local buf = mesh:getVertices()
    if buf then
      local up = chain(mesh:getParent(), rig.top)
      if #up > 0 then
        local M = times(inCar(up), inv)
        for j = 1, #buf do
          local p = buf:get(j).pos local x, y = p.x * M[1] + p.y * M[4] + p.z * M[7] + M[10], p.x * M[2] + p.y * M[5] + p.z * M[8] + M[11]
          local r = sqrt(x * x + y * y)
          if r > 0.11 and r < 0.235 then
            local k = floor(atan2(-x, y) / (2 * pi) * SECTORS + 0.5) % SECTORS
            pts[#pts + 1] = { k, r, p.x * M[3] + p.y * M[6] + p.z * M[9] + M[12] } far[k] = max(far[k] or 0, r)
          end
        end
      end
    end
  end
  local z, n, lo, hi = {}, {}, {}, {}
  for _, q in ipairs(pts) do local k = q[1] if q[2] > far[k] - 0.008 then z[k], n[k] = (z[k] or 0) + q[3], (n[k] or 0) + 1 end end
  for _, q in ipairs(pts) do
    local k = q[1] local c = z[k] / n[k]
    if q[2] > far[k] - 0.036 and abs(q[3] - c) < 0.024 then lo[k], hi[k] = min(lo[k] or 9, q[3]), max(hi[k] or -9, q[3]) end
  end
  local raw, o = {}, {}
  for k = 0, SECTORS - 1 do
    if not n[k] or n[k] < 2 or not lo[k] then return nil end
    local t = max(0.011, min(0.020, (hi[k] - lo[k]) / 2)) raw[k] = { (far[k] - t) * sc, z[k] / n[k] * sc, t * sc }
  end
  for k = 0, SECTORS - 1 do -- buttons and paddles stick out: median of seven neighbours
    o[k] = {}
    for c = 1, 3 do local s = {} for j = -3, 3 do s[#s + 1] = raw[(k + j) % SECTORS][c] end table.sort(s) o[k][c] = s[4] end
  end
  return o
end

-- The hands the author of the car put on the rim tell where it is, also when the wheel mesh cannot be read
local function rimOfHands(W)
  local x, y, z, c = wheelAxes(W) local r, d = 0, 0
  local function at(n) local p = add(row(inCar(rig.chains[n]), 4), c, -1) return dot(p, x), dot(p, y), dot(p, z) end
  for s, k in pairs { R = 4, L = 1 } do
    local a, b, m = at('HAND_Middle' .. k) local _, _, e = at('HAND_Middle' .. k + 2)
    local _, _, f = at('HAND_Index' .. k) local _, _, g = at('HAND_Index' .. k + 2)
    local _, _, t = at('HAND_' .. s .. '_Thumb2') local _, _, u = at('HAND_' .. s .. '_Thumb3')
    r = r + (sqrt(a * a + b * b) - 0.027) / 2 d = d + ((m + e + f + g) / 4 + (t + u) / 2) / 4
  end
  return max(0.14, min(0.22, r)), d
end

-- tools/onehand/rims.py measures the wheels of the installed cars, one line each: car, radius, depth, thickness in metres
local function rimOfList()
  local text = io.load(ac.getFolder(ac.FolderID.ExtCfgState) .. '/noctis_realism/rims.txt') or ''
  for line in text:gmatch('[^\r\n]+') do
    local id, r, d, t = line:match('^(%S+) ([%d.-]+) ([%d.-]+) ([%d.-]+)$')
    if id == carID then return tonumber(r), tonumber(d), tonumber(t) end
  end
end

local function measure()
  local W = inCar(rig.steer) local r, d = rimOfHands(W)
  local ok, m = pcall(rimOfMesh, W)
  if ok and m then
    local a, b, s = 0, 0, 0
    for k = 0, SECTORS - 1 do a, b = a + m[k][1] / SECTORS, b + m[k][2] / SECTORS end
    for k = 0, SECTORS - 1 do s = s + (m[k][1] - a) ^ 2 / SECTORS end
    if abs(a - r) < 0.032 and abs(b - d) < 0.03 and sqrt(s) < 0.012 then note = string.format('Rim read from the wheel, %.0f cm across', a * 200) return m end
  end
  local lr, ld, t = rimOfList()
  note = string.format(lr and 'Rim measured before, %.0f cm across' or 'Rim guessed from the hands of the car, %.0f cm across', (lr or r) * 200)
  local o = {} for k = 0, SECTORS - 1 do o[k] = { lr or r, ld or d, t or 0.017 } end
  return o
end

-- Shoulder, elbow and wrist: two bones towards a wrist position. f points along the fingers, n out of the palm
local out, last, extra = nil, {}, nil -- bones that are drawn, what was written to them, what Real Driver adds
local function put(name, m)
  local all = out[name]
  if all then for i = 1, #all do write(all[i], m) end end
  last[name] = m
end
local function turned(a, m) return unit(row(times({ a[1], a[2], a[3], 0, 0, 0, 0, 0, 0, 0, 0, 0 }, m), 1)) end
local function arm(s, wrist, f, n, pole, native)
  if extra then wrist, f, n = add(wrist, extra[s].move), turned(f, extra[s].turn), turned(n, extra[s].turn) end
  local cA, cF = rig.chains['RIG_Arm_' .. s], rig.chains['RIG_ForeArm_' .. s]
  local A, F = inCar(cA), inCar(cF) local S, parent = row(A, 4), inCar(cA, 2)
  local size = len(row(A, 1)) -- some cars scale the driver
  local function bone(k) return len(row(read(rig.raw[k .. s]), 4)) * size end
  local a, e = bone 'RIG_ForeArm_', bone 'RIG_ForeArm_END_' local b = e + bone 'RIG_HAND_'
  local way = add(wrist, S, -1) local d = min(len(way), (a + b) * 0.995) way = unit(way) d = max(d, abs(a - b) + 0.01) wrist = add(S, way, d)
  local q = unit(add(pole, way, -dot(pole, way))) local c = (a * a + d * d - b * b) / (2 * a * d)
  local elbow = add(add(S, way, a * c), q, a * sqrt(max(0, 1 - c * c)))
  local da, df = unit(add(elbow, S, -1)), unit(add(wrist, elbow, -1))
  local upper, lower = mul(row(A, 2), -1), mul(row(F, 2), -1)
  if native and native > 0 then -- the stock bones have small offsets from their local Y axes
    upper = blend(upper, unit(add(row(F, 4), S, -1)), native)
    lower = blend(lower, unit(add(row(inCar(rig.chains.RIG_HAND_L), 4), row(F, 4), -1)), native)
  end
  A = placed(times(A, swing(upper, da)), S) F = placed(times(F, swing(lower, df)), elbow)
  local x, y = mul(n, s == 'R' and size or -size), mul(f, -size) local H = rows(x, y, mul(cross(x, y), 1 / size), wrist)
  local rel = row(times(H, swing(mul(y, -1), df)), 3) local z = row(F, 3) local tw = atan2(dot(cross(z, rel), df), dot(z, rel))
  local F1, F2 = placed(times(F, turn(df, tw * 0.25)), elbow), placed(times(F, turn(df, tw * 0.65)), add(elbow, df, e)) -- the skin of the forearm turns with the wrist
  if native and native > 0 then
    F1 = placed(times(F, turn(df, tw * 0.25 * (1 - native))), elbow)
    local stock = times(read(rig.raw.RIG_ForeArm_END_L), F)
    local y = unit(blend(row(F2, 2), row(stock, 2), native))
    local z2 = unit(cross(blend(row(F2, 1), row(stock, 1), native), y))
    F2 = rows(mul(cross(y, z2), size), mul(y, size), mul(z2, size), blend(row(F2, 4), row(stock, 4), native))
  end
  put('RIG_Arm_' .. s, times(A, inverse(parent))) put('RIG_ForeArm_' .. s, times(F1, inverse(A)))
  put('RIG_ForeArm_END_' .. s, times(F2, inverse(F1))) put('RIG_HAND_' .. s, times(H, inverse(F2)))
end

local left = { mode = nil, from = {}, weight = 1, quiet = 1, lit = 0, hold = 0, queue = {} }
local function leftFinger(name) return name:match('^HAND_%a+[123]$') or name:match('^HAND_L_') end
local function bend(name, m, s)
  local e = extra and extra.bend[name]
  if s == 'L' and (left.mode == 'flash' or left.mode == 'horn') then e = nil end
  if e then m = placed(times(e, m), row(e, 4))
  else local p = rig.raw[name].row4 m = placed(m, { p.x, p.y, p.z }) end
  if s == 'L' and left.weight < 1 then
    local a, k = left.from[name], left.weight
    local y = unit(blend(row(a, 2), row(m, 2), k))
    local z = unit(cross(blend(row(a, 1), row(m, 1), k), y))
    m = rows(cross(y, z), y, z, blend(row(a, 4), row(m, 4), k))
    if left.unhook and name:match('^HAND_%a+1$') then
      -- Straighten the hooked fingers before the tips pass the rim.
      local t = left.mode == 'flash' and k or 1 - k
      m = times(turn({ 0, 0, 1 }, rad(33) * sin(pi * t * t)), m)
    end
  end
  put(name, m)
end
local function fingers(s, a, b, c, alive)
  local k, first = s == 'R' and 1 or -1, s == 'R' and 3 or 0 local curl, room = { a, b, c }, max(0.2, min(1, a / 34)) -- a flat finger lifts less
  for j, f in ipairs(FINGERS) do
    local lift = extra and (s == 'R' or left.mode == 'rest') and (extra.lift[s .. f] or 0) * room or 0
    local own = alive * sin(clock * (0.31 + 0.07 * j) + j * 1.9) * sin(clock * 0.13 + j)
    for i = 1, 3 do
      local m = turn({ 0, 0, 1 }, (rad(curl[i] * (0.9 + 0.1 * j) + own) - lift * LIFT[i]) * k)
      if i == 1 then m = times(m, turn({ 1, 0, 0 }, rad(mix(3.2, -1.5, min(1, a / 34)) * (j - 2.3)))) end
      bend('HAND_' .. f .. (i + first), m, s)
    end
  end
  local thumbAngle = s == 'L' and left.mode == 'horn' and -18 or -30
  for i = 1, 3 do bend('HAND_' .. s .. '_Thumb' .. i, times(turn({ 0, 0, 1 }, rad(STEPS[i]) * k * 0.8), turn({ 1, 0, 0 }, rad(i == 1 and thumbAngle or i == 2 and 8 or 12))), s) end
end

local failed, other = false, false
-- Sample the lamps, never the light switch. A held beam gets one pull.
-- Only store edges while approaching the stalk. Shorten the gaps until
-- the fingers have caught up, then follow the observed edges directly.
local function cancel()
  left.flashUntil, left.hornUntil, left.pressUntil, left.preview = nil, nil, nil, nil
  left.start, left.previous, left.press = nil, nil, 0
  for i = #left.queue, 1, -1 do left.queue[i] = nil end
end

local function controls(car, dt)
  local l = left
  local beam = car.highBeams == true
  -- With high beams on a flash turns them off for a moment, so the flash itself counts too. Both may come a frame or two apart
  local button = car.flashingLightsActive == true
  local flash = (beam and not l.beam and not l.button or button and not l.button) and clock - (l.edge or -1) > 0.05
  if flash then l.edge = clock end
  l.beam, l.button = beam, button
  l.lit = button and l.lit + dt or 0
  local horn = car.hornActive == true
  if l.quiet > 0 then
    l.quiet = l.quiet - dt
    flash, l.blockHorn = false, horn
  end
  if not horn then l.blockHorn = false end
  if l.blockHorn then horn = false end
  if not set.gestures then cancel() return false, false end
  if l.preview then
    local t = clock - l.preview
    if l.demoHorn then
      horn = horn or t < 0.10 or (t >= 0.38 and t < 0.48) or (t >= 0.70 and t < 1.65)
      if t >= 1.65 then l.preview = nil end
    elseif t >= l.count * 0.145 then
      flash, l.count = true, l.count + 1
      if l.count == 6 then l.preview = nil end
    end
  end
  return flash, horn
end

local function stroke(l)
  if not l.start then return 0 end
  local t = clock - l.start
  return mix(l.initial, l.strength, smooth(0, l.attack, t)) * (1 - smooth(l.attack, l.attack + l.release, t))
end

-- Each flash of the game lasts 0.13 s. Longer means the button is held, and the stalk stays pulled
local function pull(dt)
  local l, q = left, left.queue
  local still = l.lit > 0.17 and #q == 0
  l.hold = max(0, min(1, l.hold + (still and dt / 0.06 or -dt / 0.10)))
  if l.weight < 1 then return 0 end
  -- As soon as the last pull has visibly released, take the next edge.
  -- Keep at least one sampled peak and one valley even at 20 fps.
  if #q > 0 and (not l.start or clock - l.start + 1e-6 >= max(2 * dt, l.attack + l.release * 0.66)) then
    local edge = table.remove(q, 1)
    local period = min(edge - (l.previous or -1), (q[1] or (edge + 1)) - edge)
    l.initial = stroke(l)
    l.previous, l.start = edge, clock
    l.strength = (0.96 + 0.04 * sin(clock * 21)) * mix(0.48, 1, smooth(0.055, 0.15, period))
    l.attack = min(0.070, max(dt, period * 0.38))
    l.release = min(0.100, max(dt, period * 0.50))
    -- At low frame rates put the peak on a frame instead of missing it.
    if dt > 0.03 then l.attack = max(1, floor(l.attack / dt + 0.5)) * dt end
  end
  return max(stroke(l), smooth(0, 1, l.hold))
end

-- Finger rotations in the hand's own frame. The little finger anchors the
-- grip while the other three wrap around the far side of the stalk.
local curl, squeeze = { 22, 44, 37 }, { 11, 9, 6 }
local thumb, spread = { 48, -8, 4 }, { -9, 15, 12 }
local function hook(amount, crowd)
  for j, name in ipairs(FINGERS) do
    for i = 1, 3 do
      local angle = curl[i] + (j == 4 and 11 or squeeze[i] * amount + crowd * 9 * (j - 2))
      local m = turn({ 0, 0, 1 }, -rad(angle))
      if i == 1 then m = times(m, turn({ 1, 0, 0 }, rad((j - 2) * 3))) end
      bend('HAND_' .. name .. i, m, 'L')
    end
  end
  for i = 1, 3 do
    bend('HAND_L_Thumb' .. i, times(turn({ 0, 0, 1 }, -rad(thumb[i])), turn({ 1, 0, 0 }, rad(spread[i]))), 'L')
  end
end

local function stock(live)
  local h = inCar(rig.chains.RIG_HAND_L, 1, live)
  local p = add(row(inCar(rig.chains.RIG_ForeArm_L, 1, live), 4), row(inCar(rig.chains.RIG_Arm_L, 1, live), 4), -1)
  return row(h, 4), unit(mul(row(h, 2), -1)), unit(mul(row(h, 1), -1)), unit(p)
end

-- Start every new path at the last pose actually drawn, including halfway
-- through a return. The other endpoint can move with the driver's legs or wheel.
local function reach(mode, dt)
  local l = left
  if l.mode ~= mode then
    local native = not l.wrist
    if native then l.wrist, l.f, l.n, l.pole = stock() l.native = 1 end
    l.w0, l.f0, l.n0, l.p0, l.native0 = l.wrist, l.f, l.n, l.pole, l.native
    for name in pairs(rig.raw) do
      if leftFinger(name) then
        local m = read(rig.raw[name])
        if not native then m = last[name]
        elseif extra and extra.bend[name] then
          local e = extra.bend[name]
          m = placed(times(e, m), row(e, 4))
        end
        l.from[name] = m
      end
    end
    l.duration = 0.35
    if mode == 'flash' then
      l.duration = l.mode == 'horn' and 0.15 or l.mode == 'rest' and 0.175 or 0.078
    elseif mode == 'horn' then
      l.duration, l.press, l.bounce = 0.17, 0, 0.013
      l.pressUntil = max(l.pressUntil, clock + l.duration + 0.075)
    end
    l.unhook = (l.mode == 'flash' or mode == 'flash') and l.mode ~= 'stock' and mode ~= 'stock'
    l.mode, l.elapsed = mode, 0
  end
  l.elapsed = l.elapsed + dt
  l.weight = smooth(0, l.duration, l.elapsed)
end

local function leftHand(X, Y, Z, C, radial, live, own, car, dt)
  local l = left
  local flash, horn = controls(car, dt)
  local crash = extra and len(extra.L.move) > 0.05
  if crash then
    cancel()
    l.mode, l.native = 'crash', 1
    l.wrist, l.f, l.n, l.pole = stock(live)
    for full, name in pairs(rig.names) do
      if live[full] and (leftFinger(name) or name == 'RIG_HAND_L' or name:match('Arm.*_L$')) then
        if other then last[name] = live[full] else put(name, live[full]) end
      end
    end
    return
  end
  local home = set.rest and 'rest' or 'stock'
  if not l.mode then l.mode, l.elapsed, l.duration, l.weight = home, 1, 1, 1 end
  -- The right forearm sweeps across the horn on large left turns.
  local across = dot(radial, X)
  local blocked = across > 0.10
  if blocked then l.hornUntil, l.pressUntil = nil, nil end
  if horn and not blocked then
    l.hornUntil = clock + 0.40
    l.pressUntil = max(l.pressUntil or 0, clock + 0.055)
    l.flashUntil, l.start = nil, nil
    for i = #l.queue, 1, -1 do l.queue[i] = nil end
  elseif flash and not horn then
    l.flashUntil, l.hornUntil = clock + 0.70, nil
    if #l.queue < 5 then l.queue[#l.queue + 1] = clock end
  end
  if l.lit > 0.17 and l.flashUntil and not horn then l.flashUntil = clock + 0.70 end
  local mode = clock < (l.hornUntil or 0) and 'horn' or clock < (l.flashUntil or 0) and 'flash' or home
  if mode == 'stock' and l.mode == mode and l.weight == 1 then
    -- A passive hand still counts as seen. Otherwise it can mark our own
    -- previous right hand pose as a fresh Real Driver animation.
    if not other and (l.wrist or not last.RIG_HAND_L) then
      for name in pairs(rig.raw) do
        if name == 'RIG_HAND_L' or leftFinger(name) then last[name] = read(rig.raw[name]) end
      end
    end
    l.wrist = nil
    return
  end

  local scale = rig.handScale
  local r = rim[36][1] + fit.size / 1000
  local center = add(C, Z, rim[36][2] + fit.depth / 1000)
  reach(mode, dt)
  local w, f, n, pole
  if mode == 'rest' then
    local L, K = row(inCar(rig.chains.RIG_Leg_L, 1, live), 4), row(inCar(rig.chains.RIG_Shin_L, 1, live), 4)
    local t = unit(add(K, L, -1)) local up = unit(add({ 0, 1, 0 }, t, -t[2]))
    f = unit(add(add(t, { -0.38, 0, 0 }), up, -0.10)) n = unit(add(mul(up, -1), f, dot(up, f)))
    w, pole = add(add(add(L, add(K, L, -1), 0.5), up, 0.098), { 0.012, 0, 0 }), v(0.75, -0.35, -0.5)
    fingers('L', 16, 20, 14, own * 1.5)
  elseif mode == 'stock' then
    w, f, n, pole = stock()
    for name in pairs(l.from) do bend(name, read(rig.raw[name]), 'L') end
  elseif mode == 'flash' then
    local a = pull(dt)
    local height = 0.064 + fit.stalkHeight / 1000 -- measured by eye in the C63, whose stalk is in view
    f = unit(add(add(Z, X, 0.32 + 0.065 * a), Y, 0.35 - 0.11 * a))
    n = unit(add(mul(X, -1), f, dot(X, f)))
    w = add(add(center, X, r + 0.010 - 0.002 * a), Y, height - 0.047 - 0.003 * a)
    w = add(w, Z, 0.010 + fit.stalkReach / 1000 - scale * 0.101 - 0.019 * a)
    pole = v(0.32 + 0.03 * a, -0.86 + 0.07 * a, -0.18)
    -- When the right hand comes across, tuck the wrist under it. Pivot
    -- around the stalk so the switch stays put even at full lock.
    local crowd = smooth(0.62, 0.97, across)
    if crowd > 0 then
      local pivot = add(add(center, Y, height + 0.009), Z, 0.060 + fit.stalkReach / 1000)
      local R = turn(X, -rad(37) * crowd)
      f, n = turned(f, R), turned(n, R)
      local d = add(w, pivot, -1)
      w = add(pivot, turned(d, R), len(d))
      w = add(add(w, Z, -0.014 * crowd * a), X, 0.006 * crowd * a)
    end
    hook(a, crowd)
  else
    local down = clock <= l.pressUntil
    if l.weight == 1 then
      l.press = max(0, min(1, l.press + (down and dt / 0.060 or -dt / 0.105)))
      if l.press == 1 then l.bounce = 0.034 end
    end
    local a = smooth(0, 1, l.press)
    local side = max(smooth(-0.9, 0.6, across), smooth(-0.2, -0.8, dot(radial, Y)))
    f = unit(add(add(Y, X, 0.075 - 0.10 * side), Z, -0.11))
    n = unit(add(Z, f, -dot(Z, f)))
    local hub = add(center, X, 0.045 * side)
    w = add(add(hub, f, -0.063 * scale), n, -0.027 * scale)
    w = add(w, Z, -0.029 - l.bounce * (1 - a) + a * 0.00065 * sin(clock * 51))
    pole = v(0.75, -0.54 + 0.04 * a, -0.30)
    fingers('L', 5, 13, 8, 0)
  end
  local k = l.weight
  local native = mode == 'stock' and 1 or 0
  if k < 1 then
    -- Draw the hooked fingers back on the driver's side before crossing the rim.
    local clearance = smooth(0.055, 0.17, len(add(l.w0, w, -1))) * max(0, 0.19 + dot(add(l.w0, center, -1), Z))
    w = add(blend(l.w0, w, k), Z, -sin(pi * k) * clearance)
    if l.unhook then
      w = add(w, X, (0.063 + 0.018 * smooth(0.62, 0.97, across)) * sin(pi * k))
    end
    f = unit(blend(l.f0, f, k))
    n = blend(l.n0, n, k) n = unit(add(n, f, -dot(f, n)))
    pole, native = blend(l.p0, pole, k), mix(l.native0, native, k)
  end
  if l.wrist then
    local delta = add(w, l.wrist, -1)
    if len(delta) > 4 * dt then w = add(l.wrist, unit(delta), 4 * dt) end
  end
  l.wrist, l.f, l.n, l.pole, l.native = w, f, n, pole, native
  arm('L', w, f, n, pole, native)
end

local function pose(speed, live, car, dt)
  local lx, ly, Z, C = wheelAxes(inCar(rig.steer))
  local Y = unit(add({ 0, 1, 0 }, Z, -Z[2])) local X = cross(Y, Z)
  C = add(add(C, Y, fit.up / 1000), X, -fit.side / 1000)
  local theta = atan2(-dot(ly, X), dot(ly, Y)) -- how far the wheel is turned, clockwise
  local alive = set.move and 1 or 0 local own = extra and 0 or alive -- Real Driver moves the fingers itself
  local place = rad(set.place) + alive * rad(1.2) * sin(clock * 0.11) * sin(clock * 0.047 + 1)
  local at = (place / (2 * pi) * SECTORS) % SECTORS local i = floor(at) local a, b, k = rim[i % SECTORS], rim[(i + 1) % SECTORS], at - i
  local r, z, tube = mix(a[1], b[1], k) + fit.size / 1000, mix(a[2], b[2], k) + fit.depth / 1000, mix(a[3], b[3], k)
  local phi = place + theta local radial = add(mul(X, -sin(phi)), Y, cos(phi))
  local grip, flat = add(add(C, radial, r), Z, z), smooth(rad(25), rad(80), abs(theta)) -- fingers hang over the rim, then the palm pushes it round

  local S = row(inCar(rig.chains.RIG_Arm_R), 4)
  local f = add(grip, add(S, v(-0.06, -0.20, 0.20)), -1) f = unit(add(f, Z, -dot(f, Z)))
  local over = max(0, dot(radial, f)) f = unit(add(mul(f, 0.7), unit(add(mul(radial, over), f, 0.3)), 0.3)) over = max(0, dot(radial, f))
  local g = (1 - flat) * smooth(0.15, 0.7, over) -- where the rim runs along the hand the fingers lie flat on it
  local tilt = rad(mix(-1, 24, g)) f = unit(add(mul(f, cos(tilt)), Z, sin(tilt)))
  local n = unit(cross(f, unit(cross(Z, f)))) if dot(n, Z) < 0 then n = mul(n, -1) end
  arm('R', add(add(grip, n, -(tube + mix(0.024, 0.013, g))), f, -mix(0.062, 0.092, g)), f, n, v(-0.55, -0.8, -0.1))
  fingers('R', mix(5, 34 + 12 * over, g), mix(8, 40 + 16 * over, g), mix(6, 26 + 8 * over, g), own * (1 + 2 * min(1, speed / 150)))

  leftHand(X, Y, Z, C, radial, live, own, car, dt)
end

-- What Real Driver changed on top of the game's own pose: hands in the car, fingers in their joints
local function difference(live)
  local o, most = { bend = {}, lift = {} }, 0
  for _, s in ipairs { 'R', 'L' } do
    local c = rig.chains['RIG_HAND_' .. s] local a, b = inCar(c), inCar(c, 1, live)
    o[s] = { move = add(row(b, 4), row(a, 4), -1), turn = times(inverse(a), b) } most = max(most, len(o[s].move))
  end
  for full, m in pairs(live) do
    local n = rig.names[full]
    if n:find('^HAND') then
      local d = times(m, inverse(read(rig.raw[n]))) most = max(most, abs(d[2]), abs(d[3]), abs(d[6]))
      o.bend[n] = placed(d, row(m, 4))
    end
  end
  -- Real Driver taps by pressing one finger further in, which is hidden behind the rim or inside the thigh from here.
  -- What a finger does more than its neighbours lifts it off instead. A grip closes all of them and stays a grip
  if max(len(o.R.move), len(o.L.move)) < 0.03 then
    for s, first in pairs { R = 3, L = 0 } do
      local k, press, least = s == 'R' and 1 or -1, {}, 9
      for _, f in ipairs(FINGERS) do
        local d = o.bend['HAND_' .. f .. (first + 3)]
        press[f] = d and atan2(d[2], d[1]) * k or 0 least = min(least, press[f])
      end
      for _, f in ipairs(FINGERS) do
        o.lift[s .. f] = min(0.4, press[f] - least)
      end
    end
  end
  return most > 1e-4 and o or nil
end

function script.frameBegin(dt)
  local car = ac.getCar(0)
  local seated, why = pcall(seatDriver)
  if not seated then ac.log('Noctis One Hand seat: ' .. tostring(why)) end
  local now = ac.load('noctis.guest') or 0
  if now ~= guest then
    guest, carID = now, now > 0 and 'ds9_dark_empress' or ac.getCarID(0)
    rig, rim, failed, last, fit, left.mode, left.wrist = nil, nil, false, {}, fitOf(carID), nil, nil
  end
  if not set.on or failed or not car or not (guest > 0 or car.isDriverVisible) or ac.getSim().isInMainMenu then
    left.quiet = 1 cancel() return
  end
  if car.justJumped then left.quiet = 1 cancel() end
  local ok, err = pcall(function()
    if not rig then
      local why rig, why = find()
      if not rig then note, failed = why, true return end
    end
    if rig.home then -- a bone that still holds what was written here last frame goes back before it is posed again
      for n, raw in pairs(rig.raw) do
        local l, m = last[n], read(raw)
        if l and abs(l[1] - m[1]) + abs(l[5] - m[5]) + abs(l[9] - m[9]) + abs(l[10] - m[10]) + abs(l[11] - m[11]) < 1e-5 then write(raw, rig.home[n]) end
      end
    end
    lit = lit - dt
    out, other = drawn()
    local live, fresh = {}, false
    for full, n in pairs(rig.names) do
      if out[n] then
        local m, l = read(out[n][1]), last[n] live[full] = m
        if n:find 'HAND' and (not l or abs(l[10] - m[10]) + abs(l[11] - m[11]) + abs(l[1] - m[1]) + abs(l[5] - m[5]) + abs(l[9] - m[9]) > 1e-5) then fresh = true end
      end
    end
    if other and not fresh then return end -- nothing new since this was posed
    if not other and guest == 0 then ac.updateDriverModel(0) end -- back to the game's own pose
    if not rim then
      if abs(car.steer) > 45 then return end
      rim = measure()
      rig.handScale = len(row(inCar(rig.chains.RIG_HAND_L), 1))
    end
    extra = fresh and difference(live) or nil
    clock = clock + dt
    pose(car.speedKmh, live, car, dt)
  end)
  if not ok then failed, note = true, 'Stopped: ' .. tostring(err) ac.log('Noctis One Hand: ' .. tostring(err)) end
end

function script.windowMain()
  if ui.checkbox('Drive with one hand', set.on) then
    set.on, lit = not set.on, 0
    if not set.on then pcall(releaseSkin) end
  end
  if ui.checkbox('Left hand rests on the thigh', set.rest) then set.rest = not set.rest end
  if ui.checkbox('Left hand flashes and honks', set.gestures) then set.gestures = not set.gestures end
  if ui.button('Try flash') then left.preview, left.demoHorn, left.count = clock, false, 0 end
  if ui.button('Try horn') then left.preview, left.demoHorn = clock, true end
  if ui.checkbox('Small finger movements', set.move) then set.move = not set.move end
  local function slide(t, key, label, lo, hi) local x, changed = ui.slider('##' .. key, t[key], lo, hi, label) if changed then t[key] = x end end
  slide(set, 'place', 'Hand on the wheel: %.0f degrees from the top', 0, 80)
  if other and skin.bare then
    if ui.checkbox('Realistic skin', set.realistic) then
      set.realistic, lit = not set.realistic, 0
      if not set.realistic then pcall(releaseSkin) end
    end
    local sheen, edited = ui.slider('##sheen', set.sheen * 100, 0, 200, 'Skin sheen: %.0f%%')
    if edited then set.sheen, lit = max(0, min(2, sheen / 100)), 0 end
    if set.realistic and skin.status then ui.textWrapped(skin.status) end
    local x, changed = ui.slider('##light', set.light * 100, 20, 120, 'Skin and clothes brightness: %.0f%%')
    if changed then set.light, lit = x / 100, 0 end
  end
  ui.text('Fit for this car')
  slide(fit, 'size', 'Wheel size: %.0f mm', -120, 120) slide(fit, 'depth', 'Hand away from you: %.0f mm', -120, 120)
  slide(fit, 'up', 'Hand up: %.0f mm', -120, 120) slide(fit, 'side', 'Hand right: %.0f mm', -120, 120)
  slide(fit, 'stalkHeight', 'Stalk height: %.0f mm', -45, 45)
  slide(fit, 'stalkReach', 'Stalk reach: %.0f mm', -25, 25)
  if ui.button('Reset the fit') then
    fit.size, fit.depth, fit.up, fit.side, fit.stalkHeight, fit.stalkReach = 0, 0, 0, 0, 0, 0
  end
  if ui.button('Measure again') then rig, rim, failed, last = nil, nil, false, {} end
  ui.textWrapped(note)
  if other then ui.textWrapped('With the driver and movements of Real Driver Hands') end
end
