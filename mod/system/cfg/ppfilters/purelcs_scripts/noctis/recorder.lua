-- At 60 FPS the last three seconds occupy 180 slots. Only a report
-- allocates strings or sorts samples. Never sort the live ring in place.
local capacity = 256
local cpus, gpus, times = {}, {}, {}
for i = 1, capacity do cpus[i], gpus[i], times[i] = 0, 0, 0 end
local cursor, count, jump = 0, 0, -1
local cpuOver, gpuOver, normal = 0, 0, 0
local cpuMean, gpuMean = 0, 0 -- one fast frame between slow ones must not restart the count
local elapsed, nextWrite, nextNormal = 0, 0, 300

local function summary()
  local cpu, gpu, sumC, sumG, seconds = {}, {}, 0, 0, 0
  for i = 1, count do
    local j = (cursor - i) % capacity + 1
    cpu[i], gpu[i] = cpus[j], gpus[j]
    sumC, sumG, seconds = sumC + cpu[i], sumG + gpu[i], seconds + times[j]
    if seconds >= 3 - 1e-6 then break end
  end
  table.sort(cpu)
  table.sort(gpu)
  local n = #cpu
  local p = math.ceil(0.95 * n)
  return string.format('cpu_ms=%.2f cpu_p95=%.2f gpu_ms=%.2f gpu_p95=%.2f fps=%.1f',
    sumC / n, cpu[p], sumG / n, gpu[p], n / seconds)
end

local function write(sim, scene, level, reason)
  local near = 0
  for i = 0, sim.carsCount - 1 do
    local car = ac.getCar(i)
    if car and car.isActive and car.distanceToCamera <= 60 then near = near + 1 end
  end
  local car = ac.getCar(math.max(0, sim.focusedCar))
  local traffic = scene.traffic
  if not (traffic:match('^server %d+ near, %d+ known$') or traffic == 'none found'
      or traffic == 'disabled' or traffic == 'retrying') then traffic = 'unknown' end
  -- WeatherFX has no app window enumeration or VRAM consumption API.
  -- Use the raw RainFX readings before the look scales rain and holds wetness.
  local row = string.format('%s over=%s %s level=%d cars=%d within60m=%d traffic="%s" rain=%.2f wet=%.2f night=%.2f interior=%d kmh=%.1f camera=%d drivable=%d carCameraIndex=%d\n',
    os.date('%Y-%m-%dT%H:%M:%S'), reason, summary(), level, sim.carsCount, near, traffic,
    pure.world.getRainFX_Intensity(), pure.world.getRainFX_Wetness(), scene.mood.night,
    ac.isInteriorView() and 1 or 0, car and car.speedKmh or 0,
    sim.cameraMode, sim.driveableCameraMode, sim.carCameraIndex)

  -- Read only on a write, so deleting the file also clears prior sessions.
  local dir = ac.getFolder(ac.FolderID.ExtCfgState) .. '\\noctis_realism'
  local path = dir .. '\\frames.txt'
  local rows = {}
  if io.fileExists(path) then
    local size = io.fileSize(path)
    assert(size >= 0 and size <= 32768)
    local previous = assert(io.load(path))
    for line in previous:gmatch('[^\r\n]+') do
      if #line <= 512 and line:match('^%d%d%d%d%-%d%d%-%d%dT%d%d:%d%d:%d%d over=') then
        rows[#rows + 1] = line .. '\n'
      end
    end
  else
    io.createDir(dir)
  end
  rows[#rows + 1] = row
  assert(io.save(path, table.concat(rows, '', math.max(1, #rows - 39)), true))
end

-- Called once per render frame with the same raw timers as Hold 60 FPS.
return function (sim, scene, cpu, gpu, level)
  local dt = sim.dt
  local valid = not (sim.isPaused or sim.isInMainMenu or sim.isReplayActive)
    and dt > 0 and dt < 0.5 and cpu and cpu > 0 and cpu < math.huge and gpu and gpu > 0 and gpu < math.huge
  if not valid or jump ~= scene.jumpSerial then
    jump, count, cpuOver, gpuOver, normal = scene.jumpSerial, 0, 0, 0, 0
    if not valid then return end
  end
  elapsed = elapsed + dt
  cursor, count = cursor % capacity + 1, math.min(count + 1, capacity)
  cpus[cursor], gpus[cursor], times[cursor] = cpu, gpu, dt
  local k = count == 1 and 1 or math.min(1, dt * 2)
  cpuMean, gpuMean = cpuMean + (cpu - cpuMean) * k, gpuMean + (gpu - gpuMean) * k
  cpuOver = cpuMean > 17 and cpuOver + dt or 0
  gpuOver = gpuMean > 17 and gpuOver + dt or 0
  normal = cpuMean <= 17 and gpuMean <= 17 and normal + dt or 0
  if elapsed + 1e-6 < nextWrite then return end
  local highC, highG = cpuOver >= 3 - 1e-6, gpuOver >= 3 - 1e-6
  local reason
  if highC or highG then
    reason = highC and (highG and 'CPU+GPU' or 'CPU') or 'GPU'
  elseif elapsed + 1e-6 >= nextNormal and normal >= 3 - 1e-6 then
    reason, nextNormal = 'none', elapsed + 300
  else
    return
  end
  nextWrite = elapsed + 20 -- throttle failed writes too
  write(sim, scene, level, reason)
end
