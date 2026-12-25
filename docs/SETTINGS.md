# Settings

## Sliders on the Noctis page

Open the Pure PP app, page Noctis. The line "Running" shows which CSP parts are active. A new script version resets these settings to their defaults.

"Traffic" counts scene models detected separately from regular AC cars. "Near" covers 160 metres. The filter shares 16 boxes between both sorts of car and keeps the focused car first in outside views. "None found" can also mean the server models are hidden from WeatherFX. Repeated scene errors disable discovery for that session.

While traffic is unknown or newly detected, Noctis overwrites `cfg\extension\state\noctis_realism\traffic.txt` under the Assetto Corsa documents folder at most every 20 seconds. It lists root counts and up to 40 children per root, with classes and size estimates where available. Unrecognised labels are masked. CPU times cover scene discovery and tracking, including the initial AC candidate list.

For an offline check, copy the optional `tools\traffic_probe` folder to `apps\lua\traffic_probe` with the game closed. It uses the installed No Hesi traffic A6 LOD D. Park on a flat straight in practice, open Noctis traffic probe and press Start. Look for one moving car and a rise in the Traffic count. Press Stop to remove the model. The installer skips this app.

| Name | Default | Range | What it does |
|---|---|---|---|
| Preset | As set | 5 looks | Natural, Dreamy, Tokyo Night and Cinematic multiply the sliders below. "As set" is the sliders alone |
| Noctis look | 1.15 | 0 to 2 | Strength of Noctis colour and depth over Pure. At 0 the scene pass is off and Pure's settings are not moved. Above 1 only the tints and colour get stronger |
| Camera look | 0.71 | 0 to 1.6 | As if filmed: black shade, lamps and sunlight that burn out, strong colours. 0 is how eyes see it |
| Chase camera | 1.59 | 0 to 2 | Camera behind the car: how much it feels acceleration, braking, corners and speed. 0 is a fixed one |
| Cockpit speed | 2 | 0 to 2 | Speed felt from the cockpit: the view widens and the world streaks past. 0 is off. Head movement (NeckFX) is not changed |
| Lamp stars | 0 | 0 to 3 | Small stars around lamps, as a lens draws them |
| Wet look | 0.99 | 0 to 2 | Puddles and damp asphalt that mirror cars, lamps and sky, in rain and for about four minutes after it. Only looks, grip does not change. 0 leaves it to the game |
| Surface detail | 0.58 | 0 to 2 | Grain, relief and stains of asphalt and concrete on any map |
| Bounced light | 0.54 | 0 to 2.5 | Lit walls, tail lights and signs light what is next to them |
| Car shine | 1.3 | 0 to 2.5 | Lamps slide over the paint of all cars, yours too |
| Shade under cars | 1 | 0 to 1.6 | Traffic stands on the road in place of floating |
| Mood | 1.2 | 0 to 2 | Higher is darker and more dramatic, lower shows more |
| Atmosphere | 1.34 | 0 to 2.6 | Haze that separates near from far and carries light |
| Dreamy sky | 1.26 | 0 to 1.8 | Photographed skies at dusk and at night, higher is more colourful. 0 is the plain sky |
| Living clouds | 1.57 | 0 to 2 | Clouds of dusk and night move, form and dissolve. 0 holds them still |
| Evening mood | 3 | 0 to 6 | Colour of sunsets. 0 by chance, 1 as photographed, 2 pink haze, 3 deep red, 4 purple storm, 5 amber, 6 blue hour |
| Moonlight | 1.32 | 0 to 3 | Light and a faint ring around the moon, and clouds that it lights |
| Light rays | 1 | 0 to 3 | Rays of a low sun between buildings and trees |
| Aurora | 1.06 | 0 to 2 | Northern lights at night while it snows. "Aurora every night" shows them without snow too |
| City glow | 1.18 | 0 to 5 | Amber horizon and violet night sky. 0 for tracks in the wild |
| City windows | 0.36 | 0 to 2 | Lit rooms in distant dark buildings, and neon signs that breathe |
| Spray | 1 | 0 to 2.5 | Water that cars throw up behind them, lit by their lamps |
| Settling snow | 1 | 0 to 1.2 | Snow stays on roads, barriers and roofs. Only looks, grip does not change |
| Lightning | 1 | 0 to 2 | Flashes in thunderstorms. 0 for none |
| Rainbow | 1 | 0 to 3 | After rain, when the sun comes out |
| Low mist | 1 | 0 to 3 | Drifting mist on the ground at dawn, dusk and night, and after rain. Lamps light it |
| Film look | 0.8 | 0 to 2 | Red halation around lamps, fine grain and slightly darker corners |
| Lamp glow | 0.32 | 0 to 6 | Halos around street lamps, headlights and tail lights |
| Contrast | 1.05 | 0.6 to 1.6 | Contrast around middle grey |
| Local contrast | 1.3 | 0 to 3 | Depth of asphalt, concrete and clouds |
| Colour | 1.03 | 0 to 2 | Saturation. Vivid colours are changed less |
| Paint colour | 1.02 | 0 to 1.4 | Takes white shine off car paint under lamps, so yellow stays yellow. 0 is how the game draws it |
| White balance | 0.79 | 0 to 1.8 | How far eyes get used to orange street light. 0 leaves everything orange |
| Warmth | 0.11 | -1 to 1 | White balance, cool to warm |
| Natural foliage | 0.5 | 0 to 1 | Moves emerald greens towards olive, less at night |
| Cabin realism | 1.27 | 0 to 2 | Light of the windows shapes the cabin: passing lamps, sunsets, shade in seams and footwells |
| Ambient light | 0 | 0 to 3 | Coloured light strips in dashboard, doors and footwells at dusk and night. 0 for cars without |
| Ambient colour | 0.75 | 0 to 1 | Red 0, amber 0.08, green 0.33, ice blue 0.55, blue 0.66, violet 0.75, pink 0.9. Colour and light are kept for each car you change them in. The slider itself shows the common value after a restart |
| Windscreen film | 1.23 | 0 to 3 | Traces of dust and wipers that catch lamps and the sun |
| Cabin light | 0.45 | 0 to 2 | Lifts dark parts of the cabin only |
| Screen light in cabin | 1.73 | 0 to 3 | How much gauges, screens and the ambient strips of the car light up the cabin around them |
| Soft highlights | 0.7 | 0 to 1.5 | Calms lamps, sun and their glare |
| Road reflections | 1.17 | 0 to 2 | Streaks of lamps and tail lights on dry and damp roads. Strong at night, weak by day. 0 also saves GPU time |
| Headlight reach | 1.01 | 0.5 to 1.5 | Range of dynamic lights |
| Headlight beams | 1.48 | 0 to 2 | Light in the air in front of lamps. Needs the CSP engine |
| Sun glow | 0.63 | 0 to 3 | Light spread around the sun, orange when it is low |
| Sun shafts | 0.81 | 0 to 2 | Sunlight in the air. Needs the CSP engine |
| Capture frame for tuning | off | click | Each click saves the current picture with real light and depth to `Documents\Assetto Corsa\cfg\extension\state\noctis_realism`. Nothing is sent anywhere |
| Clouds in clear weather | on | on or off | Photographed clouds in place of an empty sky. Takes effect after a restart of the session |
| Match virtual mirror | on | on or off | The virtual mirror goes through the same processing as the road. Off uses Pure's separate mirror shader |

At "Noctis look" 0 Pure's base look stays, and so do headlight reach, beams, sun shafts, fog blur, heat shimmer, the brighter reflected sky by day and the mirror choice. Road reflections are off.

## Profiles

```powershell
powershell -ExecutionPolicy Bypass -File ".\install.ps1" -Profile balanced
```

Balanced is the default. All profiles set 2560x1440 and screen space reflections, and keep SSGI, TAA, depth of field and DLSS neural rendering off.

| Setting | Balanced | Quality | Performance | DLAA |
|---|---|---|---|---|
| Antialiasing | 4x MSAA, CMAA extra sharp | Same as balanced | Same as balanced | DLAA, no MSAA, CMAA extra sharp |
| Ambient occlusion | LSAO, 8 directions | LSAO, 16 directions | HBAO | CORTAO |
| Screen space reflections | 32 steps, 62.5% resolution | 64 steps, full resolution | 28 steps, 50% resolution | 40 steps, 75% resolution |
| Cubemap size and faces per frame | 512, 1 | 1024, 2 | 512, 1 | 512, 1 |
| Main cubemap resolution in Reflections FX | 512 | 1024 | 512 | 512 |
| Shadow maps and distance | 2048, 150 m, fourth cascade off | 4096, 250 m | 2048, 150 m, no distant shadows | 4096, 200 m |
| Mirrors | 1024, 400 m, one per frame | 2048, all every frame, full colour | 1024, one per frame | 2048, one per frame |
| Cars with lights | 8 | 12 | 5 | 8 |
| Cars casting headlight shadows | 1 | 2 | none | 1 |
| Screen space lighting | 37.5%, track bounce only | on | off | on |
| Dynamic lights in reflections and on trees | Trees only | on | off | on |
| Rain maps | high | high | medium | high |
| Pure cloud resolution (`cloudsRM.resolution`) | 3 | 4 | 2 | 3 |
| Pure cloud quality (`cloudsRM.perf_quality`) | 0.55 | 0.65 | 0.5 | 0.55 |
| Pure economic cloud definitions | off | off | on | off |
| Pure ground fog | off | on | off | off |

## Motion blur

Balanced keeps Extra FX motion blur at 75%. To turn it off: Content Manager, Settings, Custom Shaders Patch, Extra FX, Motion blur. Running the installer again turns it back on.

## Pure's cloud quality

Since 1.0.0 the photographed skies are used and the settings below only matter if you choose raymarched clouds in Pure Config again.

Cloud quality belongs to Pure and is changed in the Pure Config app, in Pure's cloud settings. The starting values come from `config\pure\<profile>.ini`, which the installer copies to `Noctis_Realism_PPconfig.ini` next to the script.

Pure rewrites that file and saves your changes in it. Running the installer again with the same preset keeps them. Switching to a profile with a different preset replaces the file after making a backup in `backups\`.

## DLAA

The dlaa profile is an optional comparison and is not the default. It replaces MSAA with DLAA and is softer in motion. CSP downloads the DLSS library (about 29 MB) on first use. It is the only profile with CORTAO, because CORTAO needs temporal antialiasing to hide its noise.

DLSS 5 neural rendering is off in every profile. NVIDIA released it for RTX 50 cards inside supported games, and Assetto Corsa is not one of them. CSP can run it as a filter over the final picture if you supply the library yourself. Community guides report about half the frame rate, and advise against injected versions online.

## Frame generation

CSP has none. NVIDIA Smooth Motion is an optional driver feature for RTX 40 and 50 cards. Set it per game in NVIDIA App: Graphics, Assetto Corsa (`acs.exe`), Smooth Motion. The mod does not change the driver.

- Use it only when real FPS is stable at 60 or more, preferably 90 for a 180 Hz screen.
- It adds latency.
- In-game FPS counters show real frames only.
