-- Dev app. Only the update loop can advance the plan, including after async loads.
local function offline(sim)
  return not sim.isOnlineRace and not sim.isAltOnlineRace
end

local function log(fmt, ...)
  ac.log('NRSTRESS ' .. string.format(fmt, ...))
end

-- SRP 0.9.3 main_layout. Approximate centre lines in map order (X,Z), then
-- refine against physics. The index is the nominal stop, Y selects the deck.
local sites = {
  junction = {index=5, y=11, path={
    {1045,-5000},{1193,-5350},{1255,-5500},{1288,-5600},{1317,-5650},
    {1332,-5700},{1332,-5800},{1334,-6200}}},
  bayshore = {index=2, y=5, path={{3820,-3485},{4502,-3933},{5150,-4350}}},
  centre = {index=6, y=-2, path={
    {1780,-7040},{1945,-7200},{2002,-7250},{2016,-7350},{2059,-7400},
    {2150,-7500},{2259,-7600},{2349,-7700},{2415,-7800},{2450,-8000}}},
  tunnel = {index=2, y=-17, path={{1210,-1480},{1815,-2000},{2320,-2440}}},
  -- Beyond the parking bays, distribute distant traffic along the adjacent road.
  tatsumi = {index=2, y=23.72, path={{5320,-4380},{5889,-4667},{6300,-4820}}}
}

local function vector(s)
  local x,y,z = s:match('^([%d.+-]+)%s*,%s*([%d.+-]+)%s*,%s*([%d.+-]+)$')
  assert(tonumber(x) and tonumber(y) and tonumber(z), 'expected x,y,z')
  return vec3(tonumber(x), tonumber(y), tonumber(z))
end

local function plan(data)
  local steps, step = {}
  local fields = {site=true, cars=true, seconds=true, lights=true, headlights=true,
    emissive=true, camera=true, pos=true, dir=true, settle=true}
  for raw in data:gsub('^\239\187\191', ''):gmatch('[^\r\n]+') do
    local line = raw:gsub('[;#].*', ''):match('^%s*(.-)%s*$')
    local name = line:match('^%[([%w_-]+)%]$')
    if name then
      step = {name=name}
      steps[#steps+1] = step
    elseif line ~= '' then
      local key, value = line:match('^([%w_]+)%s*=%s*(.+)$')
      key = key and key:lower()
      assert(step and fields[key] and not step[key], 'invalid or duplicate field: '..line)
      step[key] = value
    end
  end
  assert(#steps > 0, 'empty plan')
  for _,s in ipairs(steps) do
    local why = 'invalid step '..s.name..': '
    assert(sites[s.site], why..'site')
    s.cars, s.seconds, s.settle = tonumber(s.cars), tonumber(s.seconds), tonumber(s.settle or 5)
    assert(s.cars and s.cars%1==0 and s.cars>=0 and s.cars<=155, why..'cars')
    assert(s.seconds and s.seconds>0 and s.seconds<math.huge and s.settle and s.settle>=1
      and s.settle<math.huge, why..'seconds or settle')
    s.emissive = s.emissive or s.lights
    for _,k in ipairs({'lights','headlights','emissive'}) do
      assert(s[k]=='1' or s[k]=='0', why..k)
      s[k] = s[k]=='1'
    end
    if s.camera then
      assert(s.camera=='cockpit' or s.camera=='drivable', why..'camera')
      s.camera = s.camera=='cockpit' and ac.CameraMode.Cockpit or ac.CameraMode.Drivable
    end
    s.key = s.site..':'..(s.pos or '')..':'..(s.dir or '')
    if s.pos or s.dir then
      assert(s.pos and s.dir, why..'supply both pos and dir')
      s.pos, s.dir = vector(s.pos), vector(s.dir)
      s.dir.y = 0
      assert(s.dir:dot(s.dir)>0.001, why..'direction')
      s.dir:normalize()
    end
  end
  return steps
end

local up, down = vec3(0,1,0), vec3(0,-1,0)
local function right(d) return vec3(-d.z,0,d.x) end
local function coords(p) return string.format('%.3f,%.3f,%.3f',p.x,p.y,p.z) end
local function pathPoint(site, distance)
  local sign = distance<0 and -1 or 1
  local i = site.index
  distance = math.abs(distance)
  while true do
    local a,b = site.path[i], site.path[i+sign]
    local d = vec3(b[1]-a[1],0,b[2]-a[2])
    local length = math.sqrt(d:dot(d))
    if length>=distance or not site.path[i+sign*2] then
      return vec3(a[1],site.y,a[2]) + d*(distance/length)
    end
    distance, i = distance-length, i+sign
  end
end

local function guide(site, distance)
  return pathPoint(site, distance), (pathPoint(site,distance+12)-pathPoint(site,distance-12)):normalize()
end

-- Bound search work per frame. Use short vertical casts for the tyres, plus
-- horizontal clearance at bumper height so a median cannot bisect a vehicle.
local casts = 0
local function ray(p,d,len,n)
  casts = casts+1
  if casts>=160 then
    casts=0
    coroutine.yield()
  end
  return physics.raycastTrack(p,d,len,nil,n)
end

local function clear(p,d,len)
  return ray(p,d,len)<0
end

local function road(p,d,above,below)
  local n = vec3()
  local h = ray(p+up*above,down,above+below,n)
  if h<0 or n.y<0.94 then return end
  local hit = p+up*(above-h)
  local across = right(d)
  local base = hit+up*0.65
  if not clear(base-across*1.25,across,2.5) or not clear(base-d*2.6,d,5.2) then return end
  for _,v in ipairs({across*1.2,across*(-1.2),d*2.4,d*(-2.4)}) do
    local drop = ray(base+v,down,1.2)
    if drop<0 or math.abs(drop-0.65)>0.32 then return end
  end
  return {p=hit,d=(d-n*d:dot(n)):normalize(),n=n}
end

local function roof(p)
  local h = ray(p+up*1.5,up,19)
  if h>=0 then return h+1.5 end
  -- Some physics decks are one-sided.
  h = ray(p+up*20,down,16)
  return h>=0 and 20-h or 0
end

local function locate(s)
  local site = sites[s.site]
  local best, score
  if s.pos then
    best = road(s.pos,s.dir,1.8,3)
    -- A recorded PICK should reproduce its curved traffic path as well.
    local nearest=28
    for along=-400,400,2 do
      local p,d=guide(site,along)
      local delta=p:distance(s.pos)
      if best and delta<nearest and d:dot(s.dir)>0.95 then
        best.along,nearest=along,delta
      end
    end
  elseif s.site=='tatsumi' then
    best = road(vec3(5888.60,23.72,-4650.93),vec3(0.366,0,0.931):normalize(),2,3)
  else
    -- Search the northbound approach and crossing. Prefer a continuous roof
    -- over an isolated sign gantry. Probe below the upper deck first.
    local junction = s.site=='junction'
    local shifts = junction and {32,44,56,68,80,20,8,-8,-24,-42,-62,-84,-108,-128,-144,-160} or {0,16,-16}
    for _,along in ipairs(shifts) do
      local p,d = guide(site,along)
      for lateral=-25,15,2 do
        for _,height in ipairs({3,12}) do
          local a = road(p+right(d)*lateral,d,height,height==3 and 13 or 9)
          if a then
            local cover = roof(a.p)
            local covered = cover>=4 and roof(a.p+d*4)>=4
            local cost = math.abs(lateral+5)+math.abs(a.p.y-site.y)*1.3+math.abs(along)*0.06
            -- Without a detectable deck, favour the approach to C1Part8.
            if junction and along<=-128 and not covered then cost=cost-14 end
            if (junction or s.site=='tunnel') and covered then cost=cost-60 end
            if s.site=='bayshore' and cover>0 then cost=cost+60 end
            if cover>0 and cover<4 then cost=cost+100 end
            if not score or cost<score then
              a.along=along
              best,score=a,cost
            end
          end
        end
      end
    end
  end
  assert(best,'no clear road for '..s.site)
  local h = roof(best.p)
  log('PICK site=%s pos=%s dir=%s overhead=%.2fm',s.site,coords(best.p),coords(best.d),h)
  if (s.site=='junction' or s.site=='tunnel') and h<4 then
    log('WARN site=%s no confirmed physics roof, check view or set pos and dir',s.site)
  end
  return best
end

-- First six slots remain invariant as N increases. Far rows use two lanes
-- per direction of placement, with ~9 m between rows along the road.
local near = {14,23,34,-17,55,-43}
local bays = {
  {5903.24,24.21,-4656.69},{5910.38,24.43,-4659.50},{5917.52,24.65,-4662.32},
  {5862.72,23.42,-4649.45,-1},{5854.79,22.93,-4646.39,-1},{5847.55,22.53,-4643.56,-1}
}
local function slot(s,anchor,cars,i)
  if s.site=='tatsumi' and not s.pos and bays[i] then
    local b=bays[i]
    local d=b[4] and vec3(0.93,0,-0.37) or vec3(0.37,0,0.93)
    return road(vec3(b[1],b[2],b[3]),d:normalize(),2,3)
  end
  local k=i-7
  local spacing=s.site=='tatsumi' and 8.65 or 8.9
  local distance=near[i] or (65+math.floor(k/4)*spacing)*(k%2==0 and 1 or -1)
  local lane=near[i] and (i%2) or (math.floor(k/2)%2)
  local site=sites[s.site]
  local p,d=guide(site,(anchor.along or 0)+distance)
  local origin=pathPoint(site,anchor.along or 0)
  if s.pos and not anchor.along then
    -- Outside the mapped corridor use the supplied heading.
    p,d=anchor.p+anchor.d*distance,anchor.d
  elseif s.site~='tatsumi' then
    p=p+(anchor.p-origin)
  end
  local previous = anchor
  for j=i-1,1,-1 do
    local a=cars[j].a
    if a.distance and a.distance*distance>0 and a.distance~=distance then
      previous=a
      break
    end
  end
  p.y=previous.p.y
  local across=right(d)
  -- Allow wider height variation for gaps between sparse near slots, then
  -- follow the last row closely on slopes. Try half-lane offsets if blocked.
  local gap=math.abs(distance-(previous.distance or 0))
  local span=math.max(1.6,0.13*gap)
  for trial=0,50 do
    local shift=math.ceil(trial/2)*1.75*(trial%2==0 and 1 or -1)
    local q=p+across*(lane*3.5+shift)
    local a=road(q,d,span,span)
    if a then
      local r=a.p:distance(anchor.p)
      local ok=(i<=6 and r>=12 and r<=60) or (i>6 and r>60 and r<=400)
      for j=math.max(1,i-6),i-1 do
        local delta=cars[j].a.p-a.p
        if math.abs(delta:dot(d))<5.3 and math.abs(delta:dot(across))<2.6 then ok=false break end
      end
      if ok then
        a.distance=distance
        return a
      end
    end
  end
end

-- Folder suffix, KN5 stem, front/rear mesh IDs shared by A through D,
-- vertical correction from tyre bounds. All assets stay in content/cars.
local fleet = {
  {'audi_a6','van','Plane.065','Plane.061',0.20},
  {'bmw_x5','nohesiaudi','Drl','Plane.009',0.10},
  {'tesla_model_3','van','DRL','REAR_DRL',0.04},
  {'volkswagen_jetta','audi_a4','FRONT_DRL','REAR_DRL',-0.02},
  {'toyota_prius','van','DRL','tl',-0.02},
  {'ford_puma','van','EXT_CHROME_DRL','EXT_RED_BRAKE',-0.08}
}

local function lamp(a,front)
  local l=assert(ac.LightSource(ac.LightType.Regular),'light allocation failed')
  local sign=front and 1 or -1
  l.position=a.p+a.n*0.78+a.d*(sign*2.35)
  l.direction=(a.d*sign-a.n*0.09):normalize()
  l.color=front and rgb(7,7.5,8) or rgb(3,0.08,0.02)
  l.spot,l.spotSharpness=front and 65 or 135,0.35
  l.range,l.fadeAt,l.fadeSmooth=front and 34 or 7,110,50
  l.shadows,l.affectsCars,l.showInReflections=false,true,true
  l.longSpecular=1
  return l
end

local function lights(c,s)
  if not s or not s.lights then
    if c.front then c.front:dispose() end
    if c.rear then c.rear:dispose() end
    c.front,c.rear=nil,nil
  end
  if not s then return end
  if c.emissive~=s.emissive then
    c.head:setMaterialProperty('ksEmissive',s.emissive and rgb(65,70,80) or rgb(0,0,0))
    c.tail:setMaterialProperty('ksEmissive',s.emissive and rgb(45,1,0.2) or rgb(0,0,0))
    c.emissive=s.emissive
  end
  if s.lights and not c.front then
    c.front=lamp(c.a,true)
    c.rear=lamp(c.a,false)
  end
end

local cars,runner,active,original = {},nil,nil,nil
local status='Waiting for offline plan'
local function trim(n)
  for i=#cars,n+1,-1 do
    local c=cars[i]
    cars[i]=nil
    lights(c,nil)
    if c.model then c.model:dispose() end
    if c.node then c.node:dispose() end
  end
end

local function add(s,anchor,i)
  local a=assert(slot(s,anchor,cars,i),'no lane for car '..i..' at '..s.site)
  local dist=a.p:distance(anchor.p)
  local spec=fleet[(i-1)%#fleet+1]
  local stem=ac.getFolder(ac.FolderID.ContentCars)..'/nohesi_traffic_'..spec[1]..'/'..spec[2]
  local main=stem..'.kn5'
  local lod=dist<=60 and '' or dist<=125 and '_lod_b' or dist<=230 and '_lod_c' or '_lod_d'
  local file=stem..lod..'.kn5'
  assert(io.fileExists(main),'missing '..main)
  assert(file==main or io.fileExists(file),'missing '..file)
  local c={a=a}
  cars[i]=c
  c.node=assert(ac.findNodes('carsRoot:yes'):createBoundingSphereNode('nr_stress_'..i,4),'no cars root')
  c.node:setOrientation(a.d,a.n):setPosition(a.p+a.n*spec[5])
  local function loaded(err,model)
    if cars[i]~=c or not offline(ac.getSim()) then
      if model then model:dispose() end
      return
    end
    c.err,c.model,c.ready=err,model,true
  end
  -- SceneReference:clone() duplicates only the handle. These APIs pool KN5s.
  if lod=='' then c.node:loadKN5Async(file,loaded)
  else c.node:loadKN5LODAsync(file,main,loaded) end
  local elapsed=0
  repeat
    elapsed=elapsed+coroutine.yield()
    assert(elapsed<15,'load timeout '..file)
  until c.ready
  assert(not c.err and c.model and not c.model:empty(),'load '..file..' '..tostring(c.err))
  c.head,c.tail=c.model:findMeshes(spec[3]),c.model:findMeshes(spec[4])
  assert(not c.head:empty() and not c.tail:empty(),'missing lamp mesh '..file)
  c.head:ensureUniqueMaterials()
  c.tail:ensureUniqueMaterials()
  lights(c,s)
  while elapsed<0.25 do elapsed=elapsed+coroutine.yield() end
end

local function wait(seconds)
  local t=0
  while t<seconds do t=t+coroutine.yield() end
end

local function place(anchor)
  for _,sign in ipairs({1,-1}) do
    physics.forceUserBrakesFor(0.35)
    physics.setCarPosition(0,anchor.p,anchor.d*sign)
    physics.setCarVelocity(0,vec3(0,0,0))
    wait(0.6)
    local car=ac.getCar(0)
    assert(car.position:distance(anchor.p)<2.5,'teleport missed deck, landed '..coords(car.position))
    if car.look:dot(anchor.d)>0.95 then return end
  end
  error('could not align player')
end

local function check(s,anchor)
  local car=ac.getCar(0)
  assert(car.position:distance(anchor.p)<2.5 and car.look:dot(anchor.d)>0.95,'player moved or reset')
  assert(math.abs(car.speedKmh)<0.5,'player moving')
  assert(car.headlightsActive==s.headlights,'headlights overridden')
  assert(not s.camera or ac.getSim().cameraMode==s.camera,'camera overridden')
end

local function measure(s,anchor)
  status=s.name..' settling'
  wait(s.settle)
  check(s,anchor)
  status=s.name..' sampling'
  local samples,total,cpu,gpu= {},0,0,0
  local unit
  while total<s.seconds do
    local dt=coroutine.yield()
    check(s,anchor)
    local c,g=ac.getPerformanceCPUAndGPUTime()
    assert(c and g and c>=0 and g>0 and c<math.huge and g<math.huge,'invalid CPU/GPU timer')
    -- SDK does not document units. A 12-25 ms GPU frame is either ~0.02 or ~20.
    unit=unit or (g<1 and 1000 or 1)
    samples[#samples+1]=g*unit
    cpu,gpu,total=cpu+c*unit,gpu+g*unit,total+dt
  end
  table.sort(samples)
  local count=#samples
  local vram=ac.getVRAMConsumption()
  local n=0
  for _,c in ipairs(cars) do
    if c.front then n=n+1 end
    if c.rear then n=n+1 end
  end
  log('step=%s site=%s cars=%d lights=%d headlights=%d gpu=%.3f cpu=%.3f fps=%.2f vram=%s gpu_p95=%.3f frames=%d emissive=%d timer_scale=%d budget=%s',
    s.name,s.site,#cars,n,s.headlights and 1 or 0,gpu/count,cpu/count,count/total,
    vram and string.format('%.0f',vram.usage) or 'na',samples[math.ceil(count*0.95)],count,s.emissive and 1 or 0,unit,
    vram and vram.budget and string.format('%.0f',vram.budget) or 'na')
end

local function run(data)
  local steps=plan(data)
  assert(ac.getTrackID()=='shuto_revival_project_beta' and ac.getTrackLayout()=='main_layout','expected SRP main_layout')
  assert(physics.allowed(),'physics denied, check [_SCRIPTING_PHYSICS] ALLOW_TOOLS=1 and extended physics')
  local car=ac.getCar(0)
  original={headlights=car.headlightsActive,camera=ac.getSim().cameraMode}
  log('START car=%s camera=%s',ac.getCarID(0),tostring(original.camera))
  local key,anchor,expectedCamera
  for _,s in ipairs(steps) do
    active=s.name
    status=s.name..' preparing'
    if s.camera then
      ac.setCurrentCamera(s.camera)
      original.switched=true
      expectedCamera=s.camera
    end
    s.camera=expectedCamera
    if key~=s.key then
      trim(0)
      anchor=locate(s)
      place(anchor)
      key=s.key
    end
    ac.setHeadlights(s.headlights)
    trim(s.cars)
    for _,c in ipairs(cars) do lights(c,s) end
    for i=#cars+1,s.cars do
      status=string.format('%s loading %d/%d',s.name,i,s.cars)
      add(s,anchor,i)
    end
    measure(s,anchor)
  end
end

local function stop()
  runner=nil
  trim(0)
  if original and offline(ac.getSim()) then
    if physics.allowed() then physics.forceUserBrakesFor(0) end
    ac.setHeadlights(original.headlights)
    if original.switched then ac.setCurrentCamera(original.camera) end
  end
  original=nil
end
ac.onRelease(stop)

local attempted=false
local function update(dt)
  local sim=ac.getSim()
  if not offline(sim) then
    if runner then stop() end
    return
  end
  if runner and sim.isSessionFinished then error('session ended during plan') end
  if not sim.isLive or not sim.isSessionStarted or sim.isInMainMenu or sim.isReplayActive or dt<=0 then return end
  local car=ac.getCar(0)
  if not car or not car.isActive or not car.isUserControlled then return end
  local input=dt
  if not runner then
    attempted=true
    local file=ac.getFolder(ac.FolderID.ExtCfgState)..'/noctis_realism/stress.ini'
    if not io.fileExists(file) then return end
    runner=coroutine.create(run)
    input=assert(io.load(file),'cannot read stress.ini')
  elseif original then
    assert(physics.allowed(),'physics permission lost')
    physics.forceUserBrakesFor(0.35)
  end
  local ok,why=coroutine.resume(runner,input)
  if not ok then error(why,0) end
  if coroutine.status(runner)=='dead' then
    stop()
    status='Done'
    log('DONE')
  end
end

function script.update(dt)
  if attempted and not runner then return end
  local ok,why=pcall(update,dt)
  if not ok then
    attempted=true
    status='Failed, see NRSTRESS log'
    log('FAIL step=%s reason=%s',active or 'setup',tostring(why))
    stop()
  end
end

function script.windowMain()
  if offline(ac.getSim()) then ui.text(status) end
end
