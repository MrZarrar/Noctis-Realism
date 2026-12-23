# Settings

Balanced is the default for an RTX 5070 at native 2560 × 1440. All profiles target an existing 60 FPS cap on Shutoko. Frame times still need an in-game measurement.

| Setting | Balanced | Quality | Performance | Cost |
| --- | --- | --- | --- | --- |
| Main view and AA | Native 1440p, 4× MSAA, CMAA 2.0 extra sharp | Adds custom MSAA kernel | Same as Balanced | MSAA increases color and depth bandwidth. The custom kernel adds resolve work. |
| Cockpit mirrors | 2048 px, every mirror every frame, compact color | Full color precision | Compact color, mirror smoke off | Each mirror draws another view. Full precision increases bandwidth. Smoke adds transparent drawing. |
| Mirror projection | Accurate, also with the virtual mirror on | Same as Balanced | Same as Balanced | With the virtual mirror on, cockpit mirrors are drawn in addition to it. Hiding the virtual mirror saves that view. |
| Cubemap reflections | 1024 px, 2 faces per frame, reprojection | Same as Balanced | 512 px, 1 face per frame, reprojection | Larger faces use more memory and shading. Updating more faces increases scene rendering per frame. |
| Local reflections | Hi-Z, 80 steps, full resolution | 120 steps, full resolution | 60 steps, 75% resolution | More ray steps and pixels increase GPU time. All three keep wet-road speculars. |
| Shadow cascades | 4096 px, 250 m, sharp interior | Same as Balanced | 4096 px, 200 m, sharp interior | Large maps use bandwidth and memory. Longer cascades can draw more objects. |
| Night lighting | 12 light-casting cars, tree lighting on | 16 cars, tree lighting on | 8 cars, tree lighting off | Overlapping light volumes add shading. All profiles keep dynamic lights in mirrors and reflections. |
| Volumetric headlights | 20% resolution | 28% resolution | 12% resolution | Higher resolution reveals finer beam detail and shades more pixels. |
| Ambient occlusion | HBAO on | Same as Balanced | Same as Balanced | HBAO adds a screen-space pass for contact shading. |
