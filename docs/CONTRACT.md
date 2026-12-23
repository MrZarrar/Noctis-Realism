# Noctis Realism: shared contract

Paths: `<AC>` = `C:\Program Files (x86)\Steam\steamapps\common\assettocorsa`, `<CFG>` = `%USERPROFILE%\Documents\Assetto Corsa\cfg`.
CSP 0.3.1 (build 4302). Lua SDK definitions: `<AC>\extension\internal\lua-sdk\ac_apps\lib.lua` (apps), `...\ac_wfx_impl\lib.lua` (weather).
Config schemas: `<AC>\extension\config\*.ini`.

## Layout

- `mod/` mirrors `<AC>`: every file in it is new to the game, nothing replaces a stock file.
  - `mod/extension/weather/noctis_realism/` weather style and renderer (owned by the lead)
  - `mod/system/cfg/ppfilters/Noctis_Realism.ini` PP filter (owned by the lead)
  - `mod/apps/lua/NoctisRealism/` in-game control app
- `config/` performance profiles, `install.ps1`, `uninstall.ps1`, `docs/`, `tools/`.

## App and renderer channel

Both sides call `ac.connect` with exactly this layout (same order, same types), keepLive `true`, namespace `ac.SharedNamespace.Shared`:

```lua
{
  ac.StructItem.key('noctisRealism.v3'),
  ready = ac.StructItem.int32(),        -- renderer sets 1 once stored values are published
  revision = ac.StructItem.int32(),     -- app increments after every edit
  reset = ac.StructItem.int32(),        -- app increments to request factory defaults
  bypass = ac.StructItem.int32(),       -- 1 = neutral tonemap only, for A/B. Not persisted
  exposure = ac.StructItem.float(),     -- EV        -1.5..1.5  default 0
  contrast = ac.StructItem.float(),     -- x          0.8..1.25 default 1
  saturation = ac.StructItem.float(),   -- x          0.5..1.4  default 1
  warmth = ac.StructItem.float(),       --           -1..1      default 0  (cool to warm)
  shadows = ac.StructItem.float(),      --           -1..1      default 0  (deeper to lifted)
  grade = ac.StructItem.float(),        -- 0..1.25   default 1  (strength of the Noctis colour look)
  foliage = ac.StructItem.float(),      -- 0..1      default 0.6 (greens towards natural olive)
  twilight = ac.StructItem.float(),     -- 0..1.5    default 1  (sunset colour in sky and clouds)
  glare = ac.StructItem.float(),        -- 0..2      default 1
  haze = ac.StructItem.float(),         -- 0..2      default 1  (light scattered in the air)
  clouds = ac.StructItem.float(),       -- 0..2      default 1  (amount of clouds)
  reflections = ac.StructItem.float(),  -- 0.5..1.5  default 1  (all reflections)
  wetRoad = ac.StructItem.float(),      -- 0..2      default 1  (road sheen, traced reflections on asphalt)
  nightLights = ac.StructItem.float(),  -- 0.5..1.6  default 1  (headlights and street lights)
  sceneEV = ac.StructItem.float(),      -- renderer to app, read-only: current adaptation in EV
  nightK = ac.StructItem.float(),       -- renderer to app, read-only: 0 day to 1 night
}
```

The renderer owns persistence (its own `ac.storage`) and defaults. The app stores no look values: it reads the struct, writes a field, then increments `revision`. While `ready == 0` the app shows that the Noctis Realism weather style is not active and how to select it.
