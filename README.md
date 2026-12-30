# Noctis Realism 3.8.0-beta

A night and day look for Assetto Corsa, built as a PP filter with a script for Pure 3.59 LCS on Custom Shaders Patch. Pure does the sky, clouds, weather, light and exposure. Noctis adds reflections of lamps on dry and damp roads, colour and depth, and drives light in the air.

0.5.1 held 60 FPS in the author's No Hesi night drives with the balanced profile. 0.8.2 was checked live in the game at night, in tunnels and at dawn. 1.0.1 was checked in the game offline by day, at sunset, at night and in rain, parked and driving, always at 60 FPS with the limit at 60. The GPU was 43 to 92% busy, most in night rain with five cars. It has not been checked in online traffic yet. The author's target is at least 60 real FPS in No Hesi traffic on an RTX 5070 12 GB at 2560x1440, 180 Hz.

## Requirements

- Assetto Corsa with Custom Shaders Patch 0.3.2-preview67 (build 4372) or newer. The code was checked against preview67.
- Your own copy of Pure 3.59, a paid mod by Peter Boese. It takes about 5 GB of disk space when installed. It is not included here, and its licence forbids sharing it.
- A 2560x1440 screen. Every profile sets this resolution.

## Install

Clone the repository, close Assetto Corsa and Content Manager, then run in PowerShell from the repository folder:

```powershell
powershell -ExecutionPolicy Bypass -File ".\install.ps1" -PureZip "<path to your Pure zip>"
```

Leave out `-PureZip` if Pure 3.59 is already installed.

| Parameter | Effect |
|---|---|
| `-Profile balanced\|quality\|performance\|dlaa` | Picks a profile. Default is balanced |
| `-PureZip <path>` | Installs Pure from your own zip |
| `-AllowOtherCsp` | Continues with an older or unreadable CSP version |
| `-FilesOnly` | Copies files and leaves game settings alone |
| `-WhatIf` | Shows what would happen without changing anything |

In the game, open the Pure PP app, page Noctis.

## Profiles

| Profile | For |
|---|---|
| balanced | Default: 4x MSAA, tuned for 60 FPS in traffic |
| quality | LSAO, sharper reflections and clouds, more lit cars, all mirrors every frame |
| performance | Cheaper reflections, clouds, lights and occlusion |
| dlaa | Optional comparison with DLAA in place of MSAA, softer in motion |

Run the installer again to switch. Details are in [docs/SETTINGS.md](docs/SETTINGS.md).

## Uninstall

```powershell
powershell -ExecutionPolicy Bypass -File ".\uninstall.ps1"
```

Settings go back to what they were before the install. A setting or mod file you changed yourself is kept and listed. `-Force` restores and removes those too. Pure stays installed unless you add `-RemovePure`, which removes the Pure files this installer added. `-WhatIf` works here as well. Backups stay in `backups\`.

## Rollback to 0.4.0

The old standalone weather style is on branch `archive/standalone-0.4` and tag `v0.4.0-alpha`. It was written for CSP 0.3.1.

```powershell
powershell -ExecutionPolicy Bypass -File ".\uninstall.ps1"
git checkout v0.4.0-alpha
powershell -ExecutionPolicy Bypass -File ".\install.ps1"
```

## How it works

Pure lights the scene, the Noctis scene pass works on the HDR picture, Pure applies exposure and its film curve, and the CSP post-processing engine finishes the frame. The script also moves Pure's settings by time and weather and sets native sun shafts, headlight beams, fog blur and heat shimmer. See [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

Time, weather, rain and wetness come from the game or the server. Profiles contain no physics keys, and networking, controller, NeckFX and audio are not changed.

## Limits of this beta

- Pure and the CSP post-processing engine work together on the author's PC, other setups are untested. If the picture is wrong, set the engine to YEBIS in Content Manager: Settings, Custom Shaders Patch, Weather FX.
- With YEBIS, in VR or on triple screens, native sun shafts and headlight beams are not available. Pure's own rays remain.
- Road sheen can only reflect what is on screen.
- The scene pass applies to the main view only.
- CSP has no frame generation. See the Smooth Motion notes in [docs/SETTINGS.md](docs/SETTINGS.md).

## Development

`python tools\check_static.py [folder with Pure]` compiles the shaders, runs the script in a Lua VM with a mocked Pure, and checks CSP calls, Pure calls and profile keys. It needs the Windows SDK, Node.js and an installed CSP. `tools\Test-Install.ps1` tests install and rollback on temporary folders.

The test drive is in [docs/TESTING.md](docs/TESTING.md).

## Changelog

### 3.8.0-beta, additions of 27 December 2026

- Both outside views stand exactly where the game puts them, on every car. Only movement is added: the car pulls away and comes back, the view opens with speed, corners and gear changes are felt.
- From the cockpit the view moves like a camera in a pair of glasses. Slider "Head camera" in the app Noctis Wipers, 0 is off.
- Slider "Speed shake" in the same app: vibration that grows with speed. "Passenger phone camera" (Ctrl+Shift+P, or bind a button there) films wheel and dashboard from the passenger seat.
- Cabin blur: at speed the cabin goes slightly out of focus.
- Wet road: far lamps are soft spots of light, no bright squares. Fewer glaring dots along the edges of a wet car.
- The left hand also flashes when the high beams are already on.

### 3.8.0-beta, 25 December 2026

- Chase sits close to the rear bumper with a slight downward aim. The car fills the view as the lens opens with speed. Gap sits farther back with a low mount, a level horizon and a fixed 64° lens that keeps both neighbouring lanes in view.
- Dry cars get a sharper sky reflection over a softer base. The filter estimates glass, tyres and trim from the picture and the car's shape. It applies the same treatment to server traffic it can detect. Tyres cast a smaller shadow and dry asphalt reflects less sunlight.
- "Hold 60 FPS" starts on. When GPU time stays high and frame rate falls, Noctis fades out effects in stages. The GPU line shows the level and time per frame. Existing 3.7 sliders keep their values.
- The filter reuses temporary textures and calculates car coverage at half resolution. Balanced keeps 4x MSAA and traces screen space reflections at half resolution.
- New style Clean, the default: light and colour of Pure without the crushed shade, plastic paint and purple rain of the older look, which is still there as "As set". Trims and vents in the cabin no longer sparkle, trees in rain have no white outlines, gloves keep their design at night.
- Wet road reflections are no longer painted over the wipers.
- The skies of dusk and night are whole again. Since 3.7 every part without clouds was black, with blue edges and stripes.
- New app Noctis One Hand: your driver steers with the palm of the right hand and rests the left on the thigh. The hand hangs over the rim on straights and lies flat when the wheel turns further. It uses the driver model of the car, or the model and movements of the separate app Real Driver Hands when you have it, with more realistic skin on its hands, and changes no car files. Checked in the game on the M340i, offline and parked, from 90 degrees left to 180 degrees right.
- Clean has the photographed sky at sunset and keeps bright tail lights red. The orange strips of the No Hesi Urus and Huracan STJ are red too, on your screen only.
- Noctis Wipers follows the rain again. It had stopped at a renamed field of CSP since 3.4. The wider view at speed is now a tick box in that app and off by default.
- Noctis One Hand now moves the left hand when you flash the headlights or honk, with a separate pull for each flash and buttons to preview both movements.
- Ambient strips and gauges no longer flood the cabin with blue. "Screen brightness" replaces "Screen light in cabin", which had almost no effect, and controls dashboards and their light. "Cabin light" below 0 darkens white interiors at night.
- The last 40 slowdown and normal driving samples stay on this PC with frame times, traffic counts and driving conditions. Delete `Documents\Assetto Corsa\cfg\extension\state\noctis_realism\frames.txt` to clear them.

In offline night rain with 40 player cars loaded and 155 lit traffic models, GPU time averaged 13.17 ms with 3.7 settings and 14.04 ms with 3.6 settings. The test ran uncapped. It did not reproduce the reported 25 ms online. All Noctis passes together cost about 1 ms in a separate test. Reducing those passes alone cannot recover the 8.3 ms needed to turn a 25 ms frame into a 60 FPS frame. The 3.8 changes and server traffic detection still need an online drive.

### 3.7.0 beta, 25 December 2026

- Noctis looks for moving traffic models in the scene. The Traffic line on the Noctis page shows how many it finds. This version has not been checked online.
- Dry cars get less light in the shadows. Tyres cast a tighter shade and dry asphalt reflects less light.
- Both chase views follow the height of the roof. The second sits 22 to 28 cm above it.
- After a jump the camera and the light adapt to the new place straight away.
- The skies are 4096 by 1024. The balanced profile draws shorter shadows and fewer distant details in mirrors and reflections.
- New starting values for the Noctis sliders. Lamp stars start off.

### 3.6.0 beta, 25 December 2026

- Acceleration is felt from the cockpit: the view widens by up to 7 degrees within a third of a second and eases off slowly, and the world streaks past at any speed. Slider "Cockpit speed". The widening is for the cockpit view, the dashboard and bonnet views only get the streaks.

### 3.5.0 beta, 25 December 2026

- Wet cars keep their contrast: wheels, grilles and panel gaps stay dark, and water shines most at flat angles. In 3.4 dark cars looked like grey clay in daytime rain.
- Drops on the paint of traffic cars, which have no rain effect of their own.
- Water thrown up by the wheels of all cars, on top of the mist behind them. It starts at lower speed. The speed of other cars is measured from how far they move.
- Rings of raindrops on wet roads are weaker up close, where they turned into white flecks.

Checked offline in daytime rain and at night. Spray of traffic on online servers is not checked yet.

### 3.4.0 beta, 25 December 2026

- Speed from the cockpit: the view widens with speed and acceleration, and the world streaks past at the edges while the cabin stays sharp. Slider "Cockpit speed", 0 is off. NeckFX and the own field of view are kept.
- All cars look wet in rain, traffic too: a film of water that mirrors sky, lamps and road over darker paint.
- The chase camera looks over tall cars such as SUVs, and stays further back under braking.
- The back of cars can be seen at night.
- Default sliders follow the author's own settings, with less lamp glow.

Checked offline on Magione, Shutoko and No Hesi 110 at 60 FPS, up to about 225 km/h in the chase view and 150 km/h in the cockpit. Not checked online yet.

### 3.3.0 beta, 24 December 2026

- New chase camera with weight: the car pulls away when it accelerates and comes back under braking, the view opens up with speed, corners show the side of the car, gear changes are felt, and there is a light shake at high speed. Slider "Chase camera", 0 is a fixed one. It only moves the view.
- Dark cars and cabins keep their shape in shade.
- Ambient light fits the car: doors, dashboard and floor are measured with rays, typical positions are used where nothing is found.
- Rain: drops on cars are no longer hard white dots, wet roads far away no longer break up into dashes, lamps keep their colour on wet roads, and the own car throws up less spray.
- Clouds are never bent any more. By day they stand still, at dusk and night they drift, gather and dissolve.
- Tunnels are treated as night at any time of day.
- A low sun no longer washes out the whole picture, mist no longer draws streaks across buildings, trees are calmer under grey skies.
- Default sliders follow the author's own settings.

Checked offline on Shutoko, No Hesi 110 and Magione, with three cars, by day, at sunrise, dusk and night and in rain. The graphics load in night rain on No Hesi 110 is about the same as with 3.2. Not checked in tunnels, at very high speed or online yet.

### 3.2.0 beta, 24 December 2026

The picture now looks filmed. Until 3.1 it was tuned to look the way eyes see: shade was lifted and bright lights held back.

- Camera look: shade goes to black, lamps and sunlit concrete burn out, colours are stronger, light is warmer. It adapts to how bright it is all around. Slider "Camera look", 0 is the look of 3.1.
- Lamps slide over the paint of all cars, the own one too. Slider "Car shine".
- Small stars around single street lamps, and faint lens spots across from a low sun. Slider "Lamp stars".
- Darker, greyer asphalt with single stones close to the camera. Lane markings send headlights back.
- Halos of lamps keep a bright middle.
- Slow white balance under orange street light. Slider "White balance".
- New evening mood: blue hour. Haze in the distance takes the colour of the evening.
- Motion blur is about twice as strong.
- Moving clouds no longer show ghosts of bridge cables.
- Default sliders follow the author's own settings.

Checked offline on Shutoko, No Hesi 110 and Magione by day, at dusk, at night and in rain, at 60 FPS. The heaviest scene, night rain on No Hesi 110, draws about as much power as with 3.1. Not checked in a tunnel or online yet.

### 3.1.0 beta, 24 December 2026

- Living clouds, by day, at dusk and at night: they travel, change shape, build up and thin out within minutes. Banks of two photographs form and dissolve in the same sky. Slider "Living clouds", 0 holds them still.
- Places under bridges, decks and roofs stay dry and free of snow, and lightning does not reach them. A map of the track from above finds them. It is drawn again every 50 metres, only in wet, snowy or stormy weather.
- Dotted lines of bright pixels along barriers are smoothed.
- Trees are dark shapes at sunset, they were bright green. Low sunlight on walls is softer, it still had red patches in 3.0.
- Stronger spray, brighter snow at night, more clouds on clear nights, lit rooms no longer show up in trees.

Checked offline on No Hesi 110 and 415, Shutoko and Magione. The heaviest scene, night rain on No Hesi 110, draws about 2 W more than 3.0 and holds 60 FPS. Falling rain and snow under roofs belong to the game and are not changed. Not checked inside a long tunnel or online yet.

### 3.0.0 beta, 24 December 2026

Sky
- Mirrors and car paint show the same photographed sky as the windscreen. Up to 16 cars get full paint and shade, it was 8.
- Evening moods: as photographed, pink haze, deep red, purple storm and amber. By chance each session, or pick one.
- Sunrises are paler and cooler than sunsets and use other photographs. Clouds drift, and come and go on clear nights.
- The moon lights the clouds around it and has a faint ring. Rainbow after rain. Rays of a low sun between buildings and trees.
- Lightning lights clouds and road in thunderstorms.

Road and city
- Spray behind cars in the wet, lit by their lamps. Rings of drops in puddles. Tyres leave drier tracks behind cars.
- Cracks, repairs and oil on asphalt. Snow settles on roads, barriers and cars, and tyres clear it.
- Leaves glow against the sun. Lit rooms in distant dark buildings, and neon signs that breathe.
- Single bright pixels along edges of reflections are filtered.

Cabin
- Metal, lacquer and leather reflect differently. Pillars and the steering wheel cast soft shadows from the light of the windows.
- Screens dim at night, the dashboard shows in the windscreen, and each car keeps its own ambient light.
- Coloured skies tint the cabin less than they did.

Also new
- Presets: Natural, Dreamy, Tokyo Night and Cinematic. They work on top of your sliders.
- Noctis Wipers, a small app: wipers of your car follow the rain. Turn them by hand and it leaves them alone until the rain has stopped.
- Low sunlight on walls at sunset is orange again, it was bright red in patches.

Checked offline by day, at sunrise, sunset and night, in rain, a thunderstorm and snow, parked and driving, at 60 FPS. In night rain the graphics card draws as much power as with 2.1. Not checked online yet.

### 2.1.0 beta, 24 December 2026

- Cabin: light of the windows shapes it, so passing lamps and sunsets move over the dashboard, with shade in seams and footwells. Coloured ambient light at dusk and night, and traces of dust and wipers on the windscreen that catch lamps.
- Other cars: protected cars of other players lost their paint and turned blue, because their full model was not loaded. It is now, except in the performance profile. This needs more video memory, 2 GB with 34 different cars.
- Paint of other cars falls off on curves, mirrors the horizon with buildings and street lamps, and gets darker towards the ground.
- Low mist that lamps light, film halation, fine grain, shooting stars.
- Asphalt is found once per frame in place of three times, real mirrors are only drawn in the cockpit, and in full rain a second pass of road reflections is skipped.
- Settings are reset once.
- Checked in the game offline, parked: Shutoko and No Hesi 110 by day, at sunset, at night and in rain. Not checked while driving or online.

### 2.0.0 beta, 24 December 2026

- Bounced light: sunlit walls, tail lights and signs light what is next to them.
- Cars: shade on the ground below the eight nearest ones, paint mirrors the sky of dusk and night, and traffic cars get a clear coat.
- Asphalt and concrete have grain, relief, stains and streaks on any map. No map or car files are changed.
- Natural daylight: no yellow tint, less of the sharpened look.
- Four more skies, eight in all. Each session picks one of two for each kind.
- Reflections on wet roads are softer close to the car.
- Settings are reset once.
- Checked in the game offline with six cars: Shutoko by day, at sunset, at night and in rain, No Hesi 110 by day, No Hesi 415 in rain, and driving on Magione. Not checked online.

### 1.3.2 beta, 24 December 2026

- Paint keeps its own shade: red cars turned wine red under the cool tint of shade, and shade by day was too dark. Checked on captured frames, not in the game yet.

### 1.3.1 beta, 24 December 2026

- Roads are dry unless it rains. They get wet within half a minute of rain and dry over about four minutes. Not checked in the game yet.

### 1.3.0 beta, 24 December 2026

- Dusk and night skies are photographs of real skies now, in place of drawn clouds: gold while the sun goes down, rose and violet after it, a clear night with stars and a cloudy one for rain. They turn a different way each session. Photographs: Poly Haven, public domain (CC0), prepared by tools/make_skies.py.
- Nights are dark. Distant hills and buildings fade into the colour of the sky, they used to be grey blocks.
- Paint and concrete under street lamps are a lot less bright and keep their shading.
- Checked in the game while parked, on No Hesi 415: sunset, after sunset, clear night, rain and snow with aurora, 60 FPS with the limit at 60. Not checked while driving or online.

### 1.2.1 beta, 24 December 2026

- Painted clouds have their fine detail. Channels of the noise texture were mixed up, so they looked like an oil painting.
- Paint and concrete under street lamps keep their shading at night, they were pushed into one flat bright colour.
- Night sky is less purple. With "Aurora every night" the aurora shows in rain too.

### 1.2.0 beta, 24 December 2026

- New sky for dusk and night: layered clouds lit from the side of the sun, with colours that change with height from gold and coral over rose and violet to deep blue, and stars. Rain and overcast nights have heavier clouds. Wet roads, haze and distant buildings take its light. By day Pure's photographs stay, with only a touch of pink.
- Aurora at night while it snows, with a slider, or every night with a checkbox.
- Edges of lane markings, roads and grass no longer sparkle or get dry outlines on wet roads.
- Bright paint under street lamps keeps its shape in place of turning into one flat colour.
- Checked on captured frames, not in the game yet.

### 1.1.3 beta, 24 December 2026

- Night clouds are bright enough to be seen, lit from below by the city, with indigo between them in place of an even pink. Checked on captured frames with raised cloud light, not in the game yet.

### 1.1.2 beta, 24 December 2026

- Wet roads mirror the world all the way to the horizon. From about 20 m on asphalt mirrored only itself, so it looked dry there and wetness filled in while driving.

### 1.1.1 beta, 24 December 2026

- Defaults updated once more.

### 1.1.0 beta, 24 December 2026

- Dreamy sky: pink light on clouds, violet and blue overhead, rose and gold near the horizon and towards the sun, magenta over the city at night. Haze and wet roads take the same colours. New slider. Checked on captured frames, not in the game yet.
- Overcast, rain and snow get storm clouds with sunset, twilight and night versions in place of one flat grey sky. Night clouds no longer go black without a moon.
- At night only dark areas get lifted, lamp-lit roads stay as they were.
- New defaults for most sliders, set while driving. Saved settings are reset once.

### 1.0.3 beta, 24 December 2026

- Reflections on damp asphalt stretch into streaks and keep part of their sharpness. They no longer jump between blurry discs and a clear image at the edge of each puddle. Checked on captured frames, not in motion yet.
- Drops on the windscreen no longer show up as sparks on the road.

### 1.0.2 beta, 24 December 2026

- Rainy and overcast days are no longer as dark as night. Roads, walls and black cars keep their shape at night too, also with the Contrast slider turned up.
- Snow in front of a lit night sky should no longer turn into black specks. Checked on captured frames without snow only.

### 1.0.1 beta, 23 December 2026

- Photographed clouds were treated as land. At night they turned into flat shapes with hard edges, by day and at sunset they missed most of the sky look.
- Night clouds catch the light of the city, amber in place of pink. One coloured lamp no longer tints the whole sky.
- Glow around the sun, with its own slider. A full moon at dusk keeps its texture.
- Wetter roads at night and sunset, nearly dry ones in the midday sun. No more broken bits of paint in reflections under cars.
- Lighter ground in daytime rain, calmer concrete at noon, less neon in paint and blue lamps, more reflections on paint at night.

### 1.0.0 beta, 23 December 2026

- Wet look: damp asphalt with puddles that mirror cars, lamps, buildings and sky, in any weather and more in rain. It is a picture effect, grip does not change. New slider.
- Photographed skies of Pure in place of calculated clouds. Clear weather gets clouds too, with their own sunset, twilight and night versions.
- Bolder film look: golden light, cool shade, deeper contrast and sky.
- Motion blur at a moderate strength. The cabin stays sharp.
- Sliders have a much wider range and a stronger effect.
- In outside views the road right in front of the camera is treated as road, not as cabin.

### 0.9.1 alpha, 23 December 2026

- Gauges and screens no longer flood the cabin with coloured light, which was strongest in daylight. New slider: Screen light in cabin.

### 0.9.0 alpha, 23 December 2026

- From a live check at night, in tunnels and at dawn: values set in the game are the new defaults for lamp glow, city glow, local contrast and cabin light.
- Tail lights on asphalt are no longer taken for red paint, which drew solid red patches on roads.
- No more straight edges in the wide glow around lamps.
- Pure blue cars are less neon.
- Screen space lighting runs at half resolution, for more room at 60 FPS in night traffic.

### 0.8.2 alpha, 23 December 2026

- The paint correction compares surfaces with the light of the whole view, so walls and lamps in orange tunnels are no longer taken for paint.

### 0.8.1 alpha, 23 December 2026

- Yellow, orange and red paint keep their colour under headlights and street lamps. The game adds white shine to paint there, measured at about 30% of the light, and the scene pass takes it off.

### 0.8.0 alpha, 23 December 2026

- Tuned on real light and depth captured in the game, with the exact film curve of Pure in the preview tool.
- Shade under bridges and in cabins stays readable by day. Dusk and rain are brighter.
- Glow around lamps is about a tenth of what it was, and small glints no longer get a halo.
- Mood now makes the picture darker above 1 and brighter below 1.
- Detailed rain maps are back in the balanced profile. They were lowered in 0.5.1, which made water on cars and roads coarser.
- `tools/preview_frame.py` renders a captured frame with plain Pure and with Noctis.

### 0.7.0 alpha, 23 December 2026

- Natural colour: the boost of car paint, signs and tunnel walls is gone, tints are a lot weaker.
- Dry roads look dry. Reflections of lamps are a trace on them and grow with rain.
- Cars stand on the road: ambient occlusion at full strength with a wider radius, and no more even light added to the night.
- Lamps are the brightest thing in the picture again.
- Capture frame for tuning: saves a frame with real light and depth on your PC, for tuning without guesswork.

### 0.6.0 alpha, 23 December 2026

- Atmosphere: distance fades into the light around it, by day and by night, thicker with weather. New slider.
- City light: amber horizon and violet sky at night, clouds lit from below, distant buildings standing in haze. New City glow slider.
- Halos around street lamps, headlights and tail lights, made from the scene itself so small lamps do not flicker. New Lamp glow slider.
- Film shoulder for highlights: sunlit concrete, clouds and white cars keep texture where they used to burn out.
- Cool shade against warm light by day and night, deeper sky by day, brighter roads at night.
- Road reflections rebuilt: mostly wide and soft, broken up by the grain of the asphalt, fading out towards the camera. Fixes hard cut streaks.
- Native headlight beams are stronger, and the script writes their state to the CSP log.

### 0.5.2 alpha, 23 December 2026

- Car paint keeps its colour under lamps and headlights: yellow no longer turns beige. New Paint colour slider.
- Paint and concrete in headlights burn out to white later.
- Nights are no longer pure black: light of the city on sky, roads and dark sides of cars. Less green in lamp light.
- Road reflections are softer and longer, and no longer end with a hard edge in front of the camera.
- Default SSLR tracing of CSP in place of Hi-Z, aimed at dotted patterns on bonnets and dark cars.
- The Running line shows native volumetrics again. Fixed a warning of Pure PP about the diffraction ring.

### 0.5.1 alpha, 23 December 2026

- New mood: dark charcoal road and cars under a dramatic, saturated sky, strongest at sunset. New Mood slider.
- Colour, contrast and tints now reach the screen at full strength. Pure's film curve used to flatten most of them.
- Roads no longer turn lavender under an orange sky.
- Stronger glow around lamps.
- Balanced profile is a lot lighter on CPU and GPU: one mirror and one cubemap face per frame, HBAO, cheaper reflections and clouds, fewer lit cars. The old balanced settings are close to the quality profile.
- Road reflections are skipped by day, where they were invisible.

### 0.5.0 alpha, 23 December 2026

- New architecture: a PP filter and script for Pure 3.59 LCS on CSP 0.3.2-preview67, in place of the own weather style.
- Sky, clouds, weather, light, exposure and film curve come from Pure. Bloom and post-processing come from the CSP engine.
- Road sheen, local contrast and colour work are kept, now as a scene pass before Pure's exposure.
- Pure's settings move with time and weather. Native sun shafts, headlight beams, fog blur and heat shimmer follow the weather.
- The in-game app is gone. Settings are in the Pure PP app.
- The installer can install Pure from your own zip. New dlaa profile.
- Not yet verified in the game.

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
