--------
-- Noctis Realism: dusk and dawn. Stock sky loses nearly all of its light by the time sun touches the horizon, and turns what is
-- left into pure red. This table replaces it with colours measured from photographs, keyed by height of the sun.
-- Mirrored by DUSK in tools/preview_clouds.py.
--------

-- Height of the sun, then colours on a scale where exposure is already applied: horizon towards the sun, horizon away from it,
-- middle of the sky, zenith, light on clouds, ambient light in clouds
local keys = {
  { 0.24, { 10, 8.0, 5.0 }, { 7, 6.4, 6.0 }, { 6.0, 6.2, 6.6 }, { 2.2, 3.6, 6.0 }, { 14, 11, 7.0 }, { 1.9, 2.2, 2.8 } },
  { 0.12, { 11, 5.6, 1.9 }, { 5, 3.7, 3.2 }, { 6.4, 4.9, 3.7 }, { 1.7, 2.3, 3.6 }, { 14, 6.2, 2.1 }, { 0.95, 0.95, 1.2 } },
  { 0.04, { 10.5, 3.5, 0.70 }, { 3.2, 1.9, 1.8 }, { 7.0, 4.0, 2.1 }, { 1.1, 1.35, 2.15 }, { 14, 3.1, 0.95 }, { 0.46, 0.40, 0.50 } },
  { -0.03, { 8.5, 2.1, 0.32 }, { 1.6, 0.9, 1.0 }, { 4.2, 1.8, 1.0 }, { 0.48, 0.60, 1.10 }, { 11.5, 1.6, 0.72 }, { 0.20, 0.17, 0.23 } },
  { -0.09, { 3.0, 0.62, 0.13 }, { 0.4, 0.30, 0.42 }, { 0.85, 0.42, 0.40 }, { 0.12, 0.18, 0.40 }, { 3.0, 0.38, 0.26 }, { 0.06, 0.055, 0.08 } },
  { -0.16, { 0.40, 0.11, 0.04 }, { 0.06, 0.05, 0.07 }, { 0.08, 0.06, 0.08 }, { 0.016, 0.023, 0.046 }, { 0.10, 0.02, 0.02 }, { 0.02, 0.02, 0.03 } },
}

-- Colours are in units of scene light, same as `ac.setLightColor()`
NoctisDusk = { weight = 0, low = rgb(), away = rgb(), mid = rgb(), top = rgb(), sun = rgb(), ambient = rgb() }
local order = { NoctisDusk.low, NoctisDusk.away, NoctisDusk.mid, NoctisDusk.top, NoctisDusk.sun, NoctisDusk.ambient }

-- Exposure multiplier for an open spot outside. Unlike the actual one, it does not change in tunnels
NoctisOpenExposure = 10

local function mix(a, b, t)
  return a ^ (1 - t) * b ^ t
end

function NoctisUpdateDusk()
  local y, look = SunDir.y, NoctisLook.twilight
  NoctisDusk.weight = math.saturateN((0.26 - y) / 0.12) * math.saturateN((y + 0.2) / 0.06) * math.min(1, look)
    * NoctisClearSky() * (1 - FinalFog ^ 2) * (1 - SpaceLook) * (UseGammaFix and 1 or 0)
  if NoctisDusk.weight <= 0 then return end

  local i = 1
  while i < #keys - 1 and y < keys[i + 1][1] do i = i + 1 end
  local a, b = keys[i], keys[i + 1]
  local t = math.saturateN((a[1] - y) / (a[1] - b[1]))
  local scale = 1 / (0.45 * NoctisOpenExposure)
  for j = 1, #order do
    local p, q = a[j + 1], b[j + 1]
    order[j]:set(mix(p[1], q[1], t) * scale, mix(p[2], q[2], t) * scale, mix(p[3], q[3], t) * scale)
    if look > 1 then order[j]:adjustSaturation(1 + 0.4 * (look - 1)) end
  end
end
