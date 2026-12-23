# Noctis Realism 0.4.0 alpha

A graphics mod for Assetto Corsa that adds volumetric clouds, a linear light film grade and reflections on the road. It is a complete WeatherFX style for Custom Shaders Patch, with its own film renderer, a matching PP filter, an in-game control app and three performance profiles.

Requirement: Assetto Corsa with Custom Shaders Patch 0.3.1. Other CSP versions may change the WeatherFX API.

This is an alpha, tuned on one PC (RTX 5070, 2560x1440). Versions 0.3.0 and 0.4.0 have not been confirmed in the game yet. Frame rate has not been measured, see `docs/TESTING.md`.

It is a fork of the public domain base WeatherFX, [acc-weatherfx-base](https://github.com/ac-custom-shaders-patch/acc-weatherfx-base) (Unlicense).

Exposure and contrast are calibrated on true HDR values sampled in the game (No Hesi 110, noon to night, cockpit and chase).

## Install

Clone the repository, close Assetto Corsa and Content Manager, then run in PowerShell from the repository folder:

```powershell
powershell -ExecutionPolicy Bypass -File ".\install.ps1"
```

Add `-Profile quality` or `-Profile performance` for the other two profiles. Running it again switches profile. In the game, open the Noctis Realism app from the app bar.

## Uninstall

```powershell
powershell -ExecutionPolicy Bypass -File ".\uninstall.ps1"
```

Settings go back to what they were before the first install. A setting you changed yourself after installing is kept and listed. Full copies of the edited files stay in `backups\`.

To compare with your old look without uninstalling, choose Default as the weather style and the PP filter you used before in Content Manager. Neither filter is modified.

## How it works

| Part | Location under the game folder | Job |
|---|---|---|
| Weather style | `extension\weather\noctis_realism` | Sun, sky, clouds, ambient light, fog, eye adaptation |
| Film renderer | `shaders\noctis_grade.hlsl`, `shaders\pp_final.fx` in the style | Replaces YEBIS with one full-resolution pass |
| Look state | `src\noctis_state.lua` in the style | Saved settings, scene mood, grade values |
| PP filter | `system\cfg\ppfilters\Noctis_Realism.ini` | Base exposure, everything else neutral |
| App | `apps\lua\NoctisRealism` | Live sliders, before/after, frame statistics |

The style is a fork of the public domain base WeatherFX (Unlicense). The first commit holds the unmodified import, so `git diff b6b5901 -- mod/extension` shows every original change.

### Light

- Eye adaptation follows measured light around the camera and is smoothed in stops: 0.4 s towards bright, 1.1 s towards dark. Tunnels open up by at most about 2.8 EV, so they stay darker than daylight and the exit does not stay white.
- Clouds keep catching the sun after it has set for the road. Their undersides take the colour of the horizon while cores stay grey. This is the main step towards the look this mod aims for.
- In overcast weather, part of the ambient light is moved to come from above, which gives cars and barriers shape.
- The night sky is slate, with less of the stock blue.

### Sky

Clouds are volumetric: raymarched through an original 3D noise volume, with light absorbed on its way from the sun and scattered more than once. They are computed into a panorama, one slice per frame, so the cost per frame is small. The main view, reflections on cars and mirrors share that panorama. Amount of clouds follows the weather type, the Clouds slider shifts it. At night they glow from the city below.

### Dusk and dawn

Stock sky goes dark almost as soon as the sun touches the horizon. `src/noctis_dusk.lua` replaces it with colours keyed by height of the sun: gold, orange, then a red afterglow with lit cloud undersides and blue above. The same colours light the clouds and the ground, so roads stay readable and cool under a warm horizon. The Twilight slider sets its strength.

### Scene effects

These are rendering passes built on depth and HDR colour, in `src/noctis_effects.lua`:

- Road sheen: each road pixel gathers light from the screen column above it, weighted by roughness of asphalt, so lamps, tail lights, signs and walls reflect in it as tall streaks. Works on dry roads too, stronger when wet. Only what is on screen can be reflected.
- Air: distance fades into light of the city around it, so signs and lamps tint the haze.
- Halos: only around things bright enough to be light sources. Dark areas get no veil.
- Local contrast, limited to avoid outlines along the cabin.

Before/after in the app switches all of them together with the grade.

### Film grade

AC materials carry brightness factors made for gamma-space lighting. In linear mode a No Hesi road reflects about 0.5% of light and a cabin sits 13 stops below the sky, while car paint is normal. The first step of the grade therefore compresses scene contrast (material response, 0.56), and the look is built on top.

Everything is computed in linear light before the display curve: white balance, night vision, foliage, sky, cool shade with warm light, shadow lift, contrast around middle grey. The curve is mostly per channel with some ratio preservation, so orange skies do not turn yellow and brake lights do not turn neon. Tints are normalised, so changing colour never changes exposure. There is no vignette, chromatic aberration, motion blur, depth of field or sharpening.

Greens move towards olive in daylight only. Green paint on cars is affected a little too. The Foliage slider controls it.

### Weather and servers

The weather controller is not touched. Time, weather, rain and wetness come from the game or the server, and the mod only draws them. No physics, networking, controller, NeckFX or audio setting is changed.

## Limits of this alpha

- Shadows of clouds on the ground still come from the stock cloud system and do not match shapes in the sky.
- Reflections of objects outside the screen come from the cubemap. Screen-space reflections cannot show them. CSP has no ray tracing.
- Puddles and rain on the road depend on RainFX support in the track.
- `Reflections` scales reflections made by the game. Road sheen is separate. There is no separate roughness control in the API.
- The look needs the Noctis film renderer option on (default) and the Noctis_Realism filter. Other filters work, but were made for other exposure values.
- Built for CSP 0.3.1. A future CSP may change the WeatherFX API.
- The Dream Realism Patreon gallery could not be opened without a browser session. The look was matched to two reference photos (not in this repository), the 7.3 showcase video and the Shutoko rain clip.

## Development

`python tools\check_static.py` compiles the shaders, parses the Lua, checks API names against the installed SDK, runs the look state in a Lua VM and verifies the film curve. `tools\Test-Install.ps1` tests install and rollback on temporary folders.

See `docs\SETTINGS.md` for profiles, `docs\TESTING.md` for the test drive and `docs\CONTRACT.md` for the app and renderer channel.

## Changelog

### 0.4.0 alpha, 23 December 2026

- Sunset and dawn redone: painted by height of the sun, with an afterglow that lasts after the sun is gone and clouds lit from below.
- Thin high clouds.
- Low sunlight is gold and orange in place of pure red, and dusk keeps lighting the ground.
- Rain weather types without actual rain no longer mute sun and sunset.

### 0.3.0 alpha, 23 December 2026

- Volumetric clouds with real depth and lighting, also in reflections. Replaces stock cloud sprites.
- Daylight redone: white sun in place of a yellow one, deeper sky, more contrast between sun and shade.
- Sky has its own tone response and keeps its colour.
- Nights: clouds lit by the city, no more black void above.
- Asphalt has damp and dry patches, so reflections break up the way they do on real roads.
- New Clouds slider.

### 0.2.3 alpha, 23 December 2026

- Fixed blocky patches on car roofs and bonnets, stray dots around cars and crawling stair-steps along barriers. Road is now recognised for each screen pixel, and raised flat surfaces do not count.
- Reflections follow slopes of the road. Slightly weaker by default.
- Cockpit mirrors are no longer stretched: they stay real while the virtual mirror is shown, with accurate projection.

### 0.2.2 alpha, 23 December 2026

- Road reflections rebuilt: smooth streaks in place of beads and zigzags. No random rays, no noise.
- Reflections no longer bleed onto cars and bonnet.

### 0.2.1 alpha, 23 December 2026

- Shadows outside are properly dark and neutral. The brightness boost for the cabin used to lift them as well and tint them lavender. It now applies to the cabin only, using depth.
- More contrast by day.

### 0.2.0 alpha, 22 December 2026

- New scene effects: traced road reflections, light in the air, halos around light sources, local contrast.
- Nights: cooler shadows, more contrast, contact shadows under cars.
- New Air slider. Wet road is now Road sheen and works on dry roads.

### 0.1.1 alpha, 22 December 2026

- Fixed the crushed picture: black road and cabin, neon paint. Exposure, contrast and shadow gain now come from measured scene light, with separate cabin levels for day, dusk and night.
- Glare no longer adds a veil over dark areas.
- Fixed an infinite brightness reference for name tags and in-world UI, inherited from the base style.
- Added `tools/probe_hdr.py` and `tools/preview_grade.py` to calibrate from real samples without launching the game repeatedly.

### 0.1.0 alpha, 22 December 2026

- First version: film renderer, twilight sky and clouds, overcast shape, slate nights, stop-based eye adaptation, control app, three profiles, reversible installer.
