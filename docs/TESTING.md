# Test drive

0.5.1 held 60 FPS in night traffic with the balanced profile. 0.8.2 was checked live at night, in tunnels and at dawn. The wet look of 1.0.0 was checked on captured frames. Photographed skies and motion blur have not been seen in the game yet. Drive offline with the balanced profile, so you control time and weather.

## First start

1. Install, start a session and open the Pure PP app.
2. It should show the Noctis Realism script. On page Noctis the line should read "Running: CSP engine, sun shafts, headlight beams".
3. The first load compiles shaders. Until they are ready you see Pure's own picture.

If the page is missing or the line reads something else, note it and go to "When something is wrong".

## Drive

| Check | Look at | OK |
|---|---|---|
| Day | Sky and road brightness, readable shadows, natural foliage, sun shafts | [ ] |
| Sunset | Warm light, cooler shade, highlights keep their colour | [ ] |
| Night, cockpit | Readable road and instruments, black cabin not crushed, lamps and beams not too strong, road reflections only on the road | [ ] |
| Tunnel | Road visible on entry, no long white exit, no pumping | [ ] |
| Wet | Reflections follow the lamps, little shimmer, road is not a mirror, no blur over drops | [ ] |
| Mirrors, virtual mirror on | Same colour and brightness as the road, not stretched | [ ] |
| Mirrors, virtual mirror off | Cockpit mirrors sharp and smooth | [ ] |

## A/B comparison

Stop at one spot, set "Noctis look" to 0, then back to 1. At 0 the scene pass is off and Pure's settings are not moved. Pure's base look and the CSP air effects stay on. Take a screenshot of both.

## Performance

1. Open CSP's frame time app and check real FPS, CPU time, GPU time and VRAM.
2. Drive No Hesi traffic by day, at night and in rain for at least a minute each. The goal is at least 60 real FPS at 2560x1440.
3. If it falls short, try "Road reflections" 0, then the performance profile. Restart the game after changing profile.

| Profile | Condition | Real FPS | CPU ms | GPU ms | VRAM |
|---|---|---|---|---|---|
| | | | | | |

## What to report

One item per problem:

- a screenshot
- time of day and weather
- map and car
- profile and any slider values you changed
- the "Running" line
- one sentence on what is wrong and what you expected

## When something is wrong

Try these in order and note which step changes the result.

1. In Content Manager, open Settings, Custom Shaders Patch, Weather FX and set the post-processing engine to YEBIS. Native sun shafts and headlight beams switch off.
2. Set "Noctis look" to 0.
3. Set "Road reflections" to 0.
4. Close the game and Content Manager, then uninstall:

```powershell
powershell -ExecutionPolicy Bypass -File ".\uninstall.ps1"
```
