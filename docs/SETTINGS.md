# Settings

## Sliders on the Noctis page

Open the Pure PP app, page Noctis. The line "Running" shows which CSP parts are active. A new script version resets these settings to their defaults.

| Name | Default | Range | What it does |
|---|---|---|---|
| Noctis look | 1 | 0 to 1.5 | Strength of Noctis colour and depth over Pure. At 0 the scene pass is off and Pure's settings are not moved. Above 1 only the tints and colour get stronger |
| Contrast | 1 | 0.8 to 1.2 | Contrast around middle grey |
| Local contrast | 0.6 | 0 to 1.5 | Depth of asphalt, concrete and clouds |
| Colour | 1 | 0.6 to 1.4 | Saturation. Vivid colours are changed less |
| Warmth | 0 | -1 to 1 | White balance, cool to warm |
| Natural foliage | 0.5 | 0 to 1 | Moves emerald greens towards olive, less at night |
| Cabin light | 0.6 | 0 to 2 | Lifts dark parts of the cabin only |
| Soft highlights | 0.7 | 0 to 1.5 | Calms lamps, sun and their glare |
| Road reflections | 1 | 0 to 2 | Streaks of lamps and tail lights on dry and damp roads. Strong at night, weak by day. 0 also saves GPU time |
| Headlight reach | 1.1 | 0.5 to 1.5 | Range of dynamic lights |
| Headlight beams | 1 | 0 to 2 | Light in the air in front of lamps. Needs the CSP engine |
| Sun shafts | 1 | 0 to 2 | Sunlight in the air. Needs the CSP engine |
| Match virtual mirror | on | on or off | The virtual mirror goes through the same processing as the road. Off uses Pure's separate mirror shader |

At "Noctis look" 0 Pure's base look stays, and so do headlight reach, beams, sun shafts, fog blur, heat shimmer, the brighter reflected sky by day and the mirror choice. Road reflections are off.

## Profiles

```powershell
powershell -ExecutionPolicy Bypass -File ".\install.ps1" -Profile balanced
```

Balanced is the default. All profiles set 2560x1440, 4096 px shadow maps, 2048 px mirrors drawn every frame, screen space reflections, and keep SSGI, TAA, motion blur, depth of field and DLSS neural rendering off.

| Setting | Balanced | Quality | Performance | DLAA |
|---|---|---|---|---|
| Antialiasing | 4x MSAA, CMAA extra sharp | Same as balanced | Same as balanced | DLAA, no MSAA, CMAA extra sharp |
| Ambient occlusion | LSAO, 12 directions | LSAO, 16 directions | HBAO | CORTAO |
| Screen space reflections | 80 steps, full resolution | 120 steps, full resolution | 60 steps, 75% resolution | 80 steps, full resolution |
| Cubemap size and faces per frame | 1024, 2 | 1024, 3 | 512, 1 | 1024, 2 |
| Main cubemap resolution in Reflections FX | 512 | 1024 | 512 | 512 |
| Shadow distance | 250 m | 250 m | 200 m | 250 m |
| Cars with lights | 12 | 16 | 8 | 12 |
| Cars casting headlight shadows | 2 | 3 | 1 | 2 |
| Lights on trees | on | on | off | on |
| Mirror colour | compact | full | compact, no smoke in mirrors | compact |
| Pure cloud resolution (`cloudsRM.resolution`) | 4 | 5 | 3 | 4 |
| Pure cloud quality (`cloudsRM.perf_quality`) | 0.65 | 0.75 | 0.5 | 0.65 |
| Pure economic cloud definitions | off | off | on | off |
| Pure ground fog | on | on | off | on |

## Pure's cloud quality

Cloud quality belongs to Pure and is changed in the Pure Config app, in Pure's cloud settings. The starting values come from `config\pure\<profile>.ini`, which the installer copies to `Noctis_Realism_PPconfig.ini` next to the script.

Pure rewrites that file and saves your changes in it. Running the installer again with the same preset keeps them. Switching to a profile with a different preset replaces the file after making a backup in `backups\`.

## DLAA

The dlaa profile is an optional comparison and is not the default. It replaces MSAA with DLAA and is softer in motion. CSP downloads the DLSS library (about 29 MB) on first use. It is the only profile with CORTAO, because CORTAO needs temporal antialiasing to hide its noise.

DLSS neural rendering is off in every profile. It works without upscaling in this CSP, but only with a library NVIDIA has not officially released. It costs a lot of performance and changes the picture.

## Frame generation

CSP has none. NVIDIA Smooth Motion is an optional driver feature for RTX 40 and 50 cards. Set it per game in NVIDIA App: Graphics, Assetto Corsa (`acs.exe`), Smooth Motion. The mod does not change the driver.

- Use it only when real FPS is stable at 60 or more, preferably 90 for a 180 Hz screen.
- It adds latency.
- In-game FPS counters show real frames only.
