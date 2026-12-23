local shared = ac.connect({
  ac.StructItem.key('noctisRealism.v3'),
  ready = ac.StructItem.int32(),
  revision = ac.StructItem.int32(),
  reset = ac.StructItem.int32(),
  bypass = ac.StructItem.int32(),
  exposure = ac.StructItem.float(),
  contrast = ac.StructItem.float(),
  saturation = ac.StructItem.float(),
  warmth = ac.StructItem.float(),
  shadows = ac.StructItem.float(),
  grade = ac.StructItem.float(),
  foliage = ac.StructItem.float(),
  twilight = ac.StructItem.float(),
  glare = ac.StructItem.float(),
  haze = ac.StructItem.float(),
  clouds = ac.StructItem.float(),
  reflections = ac.StructItem.float(),
  wetRoad = ac.StructItem.float(),
  nightLights = ac.StructItem.float(),
  sceneEV = ac.StructItem.float(),
  nightK = ac.StructItem.float(),
}, true, ac.SharedNamespace.Shared)

-- scale converts the stored value to the displayed one
local function control(key, default, min, max, scale, format, tip)
  return { key = key, id = '##' .. key, default = default, min = min * scale, max = max * scale,
    scale = scale, format = format, tip = tip }
end

local lookControls = {
  control('exposure', 0, -1.5, 1.5, 1, 'Exposure: %+.2f EV', 'Overall brightness of the picture.'),
  control('contrast', 1, 0.8, 1.25, 100, 'Contrast: %.0f%%', 'Separation between dark and bright areas.'),
  control('shadows', 0, -1, 1, 100, 'Shadows: %+.0f%%', 'Negative deepens shadows, positive lifts them.'),
  control('saturation', 1, 0.5, 1.4, 100, 'Saturation: %.0f%%', 'Strength of all colours.'),
  control('warmth', 0, -1, 1, 100, 'Warmth: %+.0f%%', 'Negative is cooler, positive is warmer.'),
  control('grade', 1, 0, 1.25, 100, 'Colour look: %.0f%%', 'Strength of the Noctis colour grade.'),
}

local lightControls = {
  control('twilight', 1, 0, 1.5, 100, 'Twilight: %.0f%%', 'Sunset colour in the sky and clouds.'),
  control('glare', 1, 0, 2, 100, 'Glare: %.0f%%', 'Halos around lamps, headlights and tail lights.'),
  control('clouds', 1, 0, 2, 100, 'Clouds: %.0f%%', 'Amount of clouds, on top of what the weather asks for.'),
  control('haze', 1, 0, 2, 100, 'Air: %.0f%%', 'City light caught in the air over distance.'),
  control('reflections', 1, 0.5, 1.5, 100, 'Reflections: %.0f%%', 'Strength of all reflections.'),
  control('wetRoad', 1, 0, 2, 100, 'Road sheen: %.0f%%', 'Lights mirrored in asphalt. Set to 0 for a matte road.'),
  control('nightLights', 1, 0.5, 1.6, 100, 'Night lights: %.0f%%', 'Brightness of headlights and street lights.'),
  control('foliage', 0.6, 0, 1, 100, 'Foliage: %.0f%%', 'Moves greens towards a natural olive.'),
}

local function edited()
  shared.revision = shared.revision + 1
end

local function drawControls(list)
  if shared.ready == 0 then return end
  for i = 1, #list do
    local c = list[i]
    ui.setNextItemWidth(ui.availableSpaceX())
    local value, changed = ui.slider(c.id, shared[c.key] * c.scale, c.min, c.max, c.format)
    if ui.itemClicked(ui.MouseButton.Right) then
      shared[c.key] = c.default
      edited()
    elseif changed then
      shared[c.key] = value / c.scale
      edited()
    end
    if ui.itemHovered() then ui.setTooltip(c.tip) end
  end
  ui.textDisabled('Right-click a slider to reset it.')
end

-- Rolling 10 s window: ring buffer plus a 0.1 ms histogram, so no sorting or allocation
local WINDOW, CAPACITY, BINS = 10, 8192, 2000
local times, bins, histogram = {}, {}, {}
for i = 1, CAPACITY do times[i], bins[i] = 0, 1 end
for i = 1, BINS do histogram[i] = 0 end
local head, count, total = 1, 0, 0
local refresh = 0
local statFps, statAverage, statLow, statCpu, statVram, statScene = '', '', '', '', '', ''

local function clearWindow()
  for i = 1, BINS do histogram[i] = 0 end
  head, count, total, refresh = 1, 0, 0, 0
end

local function dropOldest()
  local tail = (head - count - 1) % CAPACITY + 1
  total = total - times[tail]
  histogram[bins[tail]] = histogram[bins[tail]] - 1
  count = count - 1
end

local function pushFrame(dt)
  if count == CAPACITY then dropOldest() end
  local bin = math.min(BINS, math.floor(dt * 10000) + 1)
  times[head], bins[head] = dt, bin
  histogram[bin] = histogram[bin] + 1
  head = head % CAPACITY + 1
  count, total = count + 1, total + dt
  while total > WINDOW and count > 1 do dropOldest() end
end

-- Frame time that only the slowest 1% of frames exceed
local function slowFrameMs()
  local allowed, seen = math.floor(count * 0.01), 0
  for i = BINS, 1, -1 do
    seen = seen + histogram[i]
    if seen > allowed then return i * 0.1 end
  end
  return 0
end

local function updateStats()
  local sim = ac.getSim()
  statFps = string.format('FPS: %.0f', sim.fps)
  if count > 0 then
    local low = slowFrameMs()
    statAverage = string.format('Average: %.1f ms (%.0f fps)', total / count * 1000, count / total)
    statLow = string.format('1%% low: %.1f ms (%.0f fps), last %.0f s', low, 1000 / low, total)
  else
    statAverage, statLow = 'Average: collecting', '1% low: collecting'
  end
  local cpu, gpu = ac.getPerformanceCPUAndGPUTime()
  statCpu = string.format('CPU: %.1f ms   GPU: %.1f ms', cpu, gpu)
  local vram = ac.getVRAMConsumption()
  statVram = vram and string.format('VRAM (whole GPU): %.0f of %.0f MB', vram.usage, vram.budget)
    or 'VRAM: not available'
  statScene = shared.ready == 0 and 'Scene: not available'
    or string.format('Scene: %+.2f EV   Night: %.0f%%', shared.sceneEV, shared.nightK * 100)
end

local function statusTab()
  if refresh <= 0 then
    refresh = 0.5
    updateStats()
  end
  ui.text(statFps)
  ui.text(statAverage)
  ui.text(statLow)
  if ui.itemHovered() then ui.setTooltip('Speed that 99% of recent frames reach or beat.') end
  ui.text(statCpu)
  ui.text(statVram)
  ui.text(statScene)
  if ui.button('Clear window') then clearWindow() end
  if ui.itemHovered() then ui.setTooltip('Start a new 10 second measurement.') end
end

local function lookTab() drawControls(lookControls) end
local function lightTab() drawControls(lightControls) end

local function tabs()
  ui.tabItem('Look', lookTab)
  ui.tabItem('Light', lightTab)
  ui.tabItem('Status', statusTab)
end

local confirmLeft = 0

local function topBar()
  if ui.checkbox('Before/after', shared.bypass == 1) then
    shared.bypass = shared.bypass == 1 and 0 or 1
    edited()
  end
  if ui.itemHovered() then ui.setTooltip('Turn all Noctis effects and colour off for comparison.') end
  ui.sameLine(0, 16)
  if ui.button(confirmLeft > 0 and 'Confirm reset###reset' or 'Reset###reset') then
    if confirmLeft > 0 then
      shared.reset = shared.reset + 1
      confirmLeft = 0
    else
      confirmLeft = 3
    end
  end
  if ui.itemHovered() then ui.setTooltip('Click twice to restore all defaults.') end
end

function script.windowMain()
  local dt = ac.getUI().dt
  local sim = ac.getSim()
  if dt > 0 and not sim.isPaused and not sim.isInMainMenu then pushFrame(dt) end
  refresh = refresh - dt
  confirmLeft = confirmLeft - dt

  ui.pushFont(ui.Font.Small)
  topBar()
  if shared.ready == 0 then
    ui.textWrapped('The Noctis Realism weather style is not active. In Content Manager, open Settings > '
      .. 'Custom Shaders Patch > Weather FX and set Weather style to Noctis Realism.')
  end
  ui.tabBar('noctisTabs', tabs)
  ui.popFont()
end
