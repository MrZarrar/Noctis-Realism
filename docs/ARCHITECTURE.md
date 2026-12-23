# Architecture

Noctis Realism 0.5.0 is a PP filter with a script for Pure 3.59 LCS, running on Custom Shaders Patch (CSP) 0.3.2-preview67 (build 4372). Until 0.4.0 it was its own weather style.

## Data flow

```mermaid
flowchart LR
  A[Pure: sky, clouds, weather, light] --> B[CSP draws the scene in HDR]
  B --> C[Noctis scene pass]
  C --> D[Pure: exposure and film curve]
  D --> E[CSP post-processing engine]
  E --> F[Screen]
  S[Noctis script] -. moves settings .-> A
  S -. fills values .-> C
  S -. drives volumetrics, fog blur, heat shimmer .-> E
```

| File under `system\cfg\ppfilters` | Job |
|---|---|
| `Noctis_Realism.ini` | The PP filter. Pure loads the script with the same name |
| `purelcs_scripts\Noctis_Realism.lua` | Sliders, moods, air effects and the mirror choice. Calls Pure's LCS base look from your Pure installation |
| `purelcs_scripts\noctis\scene_pass.lua` | The scene pass, registered in Pure as a custom HDR filter |
| `purelcs_scripts\noctis\*.fx`, `road.hlsl` | Shaders of the scene pass |
| `purelcs_scripts\noctis\noise3D.dds` | 3D noise volume for damp patches on asphalt |
| `purelcs_scripts\Noctis_Realism_PPconfig.ini` | Pure settings preset, copied from `config\pure\<profile>.ini` |

The scene pass works on the linear HDR picture before Pure's exposure and film curve. It first applies the power by which Pure's film curve compresses the scene, does its colour work there and goes back, so colours reach the screen at full strength. The mood darkens the world against the sky, everything else leaves brightness to Pure. It runs on the main view only. Secondary views stay plain Pure.

Moods move Pure's settings by time of day and weather: saturation of sun, sky and ambient light, cloud shadows, cloud contrast and backlight, reflections, light pollution, emissive surfaces and displays. The changes are relative, so the sliders in Pure Config keep working on top of them.

The script also sets native sun shafts, headlight beams, fog blur and heat shimmer of the CSP engine from the weather. Pure 3.59 does not use these.

## Replaced and retained

| Part of 0.4.0 | In 0.5.0 | Reason |
|---|---|---|
| Weather style, sky, sunset painter, raymarched clouds, cloud shadows, fog, light levels, exposure, film curve, light pollution | Replaced by Pure | Pure does all of these |
| YEBIS replacement renderer and bloom | Replaced by CSP post-processing engine 2 | Part of CSP |
| Air and haze pass | Back since 0.6.0 as part of the scene pass, next to the native volumetric medium of CSP | The native medium only scatters sun and headlights, not the light of a city |
| Volumetric headlights and fog blur of Extra FX | Replaced by the native versions in the post-processing engine | Part of the engine now |
| Virtual mirror shader | Replaced: CSP draws the mirror before post-processing | The mirror gets the same processing as the road |
| HBAO | Replaced by LSAO in the quality profile | LSAO has no noise, but is the slowest method |
| In-game app NoctisRealism | Dropped | Settings are in the Pure PP app, page Noctis |
| HDR probe and preview tools | Dropped | They belonged to the old renderer |
| Road sheen | Retained | CSP and Pure have nothing equivalent for dry roads. It fades down on wet roads, where screen space reflections (SSLR) take over |
| Road mask from depth | Retained | Road sheen needs it |
| Local contrast, tints for day, overcast, dusk and night with neutral luminance, foliage correction, calming of blue shade, night vision, cabin light, highlight shoulder | Retained | Original work, now in the scene pass |
| 3D noise volume | Retained | Damp patches under road sheen |
| Installer and profiles | Retained and extended | Now also handle Pure |

## Compatibility and fallback

The code was checked against CSP preview67: all 116 post-processing parameters Pure sets exist there, and Pure hands over an already gamma encoded picture through `ac.onPostProcessing`, so the filter sets `LINEAR_TONEMAPPING=0`. The combination ran in the game with 0.5.0.

| Situation | What happens |
|---|---|
| CSP engine, single screen | Scene pass, native sun shafts, headlight beams, fog blur, heat shimmer |
| YEBIS chosen | Native sun shafts, headlight beams and fog blur switch off. Pure's own rays and mirror shader are used |
| VR or triple screens | Native parts that CSP reports as unavailable switch off. Pure's own rays remain |
| HDR output | The script asks Pure to bypass YEBIS |
| Pure base look missing | The page shows a message and only exposure is set up |

If the picture is wrong with the CSP engine, open Content Manager, Settings, Custom Shaders Patch, Weather FX and set the post-processing engine to YEBIS.

Profiles contain no physics keys. CSP physics experiments stay off by default. Networking, server weather, controller, NeckFX and audio are not changed. No third-party DLLs are installed or recommended.

## Licences

Pure is a paid mod by Peter Boese. Every user needs their own copy, and its licence forbids sharing it. Nothing of Pure or CSP is in this repository.

Versions up to 0.4.0 were a fork of the public domain base WeatherFX, [acc-weatherfx-base](https://github.com/ac-custom-shaders-patch/acc-weatherfx-base) (Unlicense). That history is kept in the repository.

The repository has no licence file of its own.
