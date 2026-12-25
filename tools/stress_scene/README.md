# Offline SRP stress scene

After the benchmark, copy this folder to `apps/lua/stress_scene` and enable the app. In `shuto_revival_project_beta/main_layout/data/surfaces.ini`, temporarily add `[_SCRIPTING_PHYSICS]` with `ALLOW_TOOLS=1` on the next line. Keep the existing `[SURFACE_0]` setting `WAV_PITCH=extended-0`.

Copy the example [stress.ini](stress.ini) to `Documents/Assetto Corsa/cfg/extension/state/noctis_realism/stress.ini`. Start solo practice on main_layout with `nohesi_bmw_m340i_g20_chris`, fixed night rain and the usual cap. Enter Drive and leave the controls alone. The plan runs once, without opening the app.

Sections run in order. Use `site=junction`, `bayshore`, `centre`, `tunnel` or `tatsumi`. Optional `pos=x,y,z` and `dir=x,y,z` pin a stop. Set `cars=0` through `155`, `headlights` and `lights` to 0 or 1, and `seconds` per sample. Optional `emissive` follows lights by default, `settle` defaults to 5 seconds and `camera=cockpit` or `drivable` switches view only when specified.

Check `NRSTRESS PICK` against the intended view. Results include GPU p95 in ms, allocated light count (two per lit model, distance faded) and GPU-wide VRAM in MB. Look for `FAIL` or `DONE`. Remove the state plan and restore surfaces.ini before going online.
