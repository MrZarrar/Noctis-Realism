#include "road.hlsl"
#include "cars.hlsl"
// Included shader cache tag for road.hlsl and cars.hlsl: m1

// Same snapped depth sample as surface.fx. Reuse the raw normal target
// after smoothing. Ground has no body height, so negative alpha stores tracks.
float4 main(PS_IN pin) {
  float4 surface = txSurface.SampleLevel(samPointClamp, pin.Tex, 0);
  float z = surface.a;
  [branch] if (z <= gWet.z * 0.7 || z >= 130) return 0;
  float3 pos = __nr_viewDir(__nr_snap(pin.Tex, gTexel.xy), gView) * z;
  float4 car = __nr_cars(pos, surface.rgb);
  [branch] if (gTrailCount > 0 && z < 90 && car.x < 0.01 && dot(surface.rgb, gUp.xyz) > 0.5)
    car.w = -__nr_tracks(pos);
  return car;
}
