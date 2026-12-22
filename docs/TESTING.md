# Noctis Realism A/B test checklist

## Setup

- Test offline. Online weather is set by the server, so you cannot control it.
- Use the same car, route, camera and time of day for each comparison.
- Use the cockpit camera. Keep traffic and track settings the same.
- Open the Noctis Realism app. Set the weather style to Noctis Realism.
- Drive the same spot twice. Toggle Before/after for the second look.
- Before/after compares against a neutral tonemap, not your old setup.

## Conditions

| Condition | Look at | OK | Notes |
|---|---|---|---|
| Day, clear | Sky and road brightness. No grey haze. Shadows readable. Foliage looks natural. | [ ] | |
| Overcast | Clouds have shape. The picture still has depth. | [ ] | |
| Dusk | Warm sky, cooler road. Sun and highlights keep colour. | [ ] | |
| Night | Road is readable. Headlights and street lights do not bloom too much. Blacks are not crushed. | [ ] | |
| Wet | Reflections follow the lights. Road is not a mirror. Little shimmer or noise. | [ ] | |
| Tunnel entry | You can still see the road. Exposure changes smoothly. | [ ] | |
| Tunnel exit | No long white flash. No pumping. | [ ] | |
| Cockpit mirrors | Sharp. Updates smoothly. Lights and shadows match the main view. | [ ] | |
| Instruments | Readable in sun, in tunnels and at night. No glare over them. | [ ] | |

## Performance

For each profile, open the Status tab and press Clear window.
Keep the tab or app open and drive the same section for at least 10 seconds.
Note the numbers right at the end. They cover the last 10 seconds only.
Restart the game after changing profile.
VRAM is for the whole GPU, so close other heavy programs.

| Profile | Condition | Average ms | 1% low ms | CPU ms | GPU ms | VRAM MB |
|---|---|---|---|---|---|---|
| Balanced | Day | | | | | |
| Balanced | Night, wet | | | | | |
| Quality | Day | | | | | |
| Quality | Night, wet | | | | | |
| Performance | Day | | | | | |
| Performance | Night, wet | | | | | |

Target is 60 fps. That is 16.7 ms. The 1% low ms shows spikes. Lower is better.

## Sending feedback

Send one item per problem.

1. A screenshot. Add a second one with Before/after on.
2. A screenshot of the Status tab.
3. Slider values from the Look and Light tabs, if you changed any.
4. Car, track, weather, time of day and profile.
5. One sentence on what is wrong and what you expected.
