#include "road.hlsl"
#include "cars.hlsl"
// Shader cache does not notice changes in included files, so change this line with any change of road.hlsl or cars.hlsl: s6

// Spray that cars throw up on wet roads, and powder on snow. Quarter resolution, how much of it a view ray goes through. Colour is added by
// scene.fx, from the light around. A plume is four soft balls behind a car, wider and thinner with distance. The own car throws up less, or it
// drives in fog of its own. gParams.x: time
float4 main(PS_IN pin) {
  float3 dir = normalize(__nr_viewDir(pin.Tex, gView));
  float z = __nr_viewZ(__nr_snap(pin.Tex, gTexel.xy * 0.25), gView, gUp), way = z / dir.z, amount = 0;
#define NR_PLUME(i) [branch] if (gCarA##i.w > 0 && gCarE##i.x > 0.02) { \
    for (int k = 0; k < 4; ++k) { \
      float far = gCarB##i.w + 0.6 + k * 3.2, r = 0.9 + 0.62 * k; \
      float3 at = gCarA##i.xyz - gCarB##i.xyz * far + cross(gCarB##i.xyz, gCarC##i.xyz) * (gCarE##i.y * far * far * 0.5) - gCarC##i.xyz * (gCarC##i.w - 0.45 - 0.22 * k); \
      float t = dot(at, dir); \
      float d2 = max(dot(at, at) - t * t, 0); \
      amount += gCarE##i.x * (gCarE##i.z > 0 ? 1 : 0.38) * (1.1 - 0.22 * k) * exp(-d2 / (r * r)) * saturate((way - t) / r * 0.5 + 0.5) * saturate(t + 1); \
    } }
  NR_CARS(NR_PLUME, gCarCount)
  // Water thrown up right behind all four wheels, low and dense
#define NR_WHEELS(i) [branch] if (gCarA##i.w > 0 && gCarE##i.x > 0.02) {     float3 side = cross(gCarB##i.xyz, gCarC##i.xyz);     for (int k = 0; k < 6; ++k) {       float back = k < 2 ? -0.35 : 0.72 + (k / 2 - 1) * 0.55, r = 0.30 + 0.13 * (k / 2);       float3 at = gCarA##i.xyz - gCarB##i.xyz * gCarB##i.w * back + side * gCarA##i.w * (k % 2 ? 0.88 : -0.88) - gCarC##i.xyz * (gCarC##i.w - 0.22 - 0.1 * (k / 2));       float t = dot(at, dir), d2 = max(dot(at, at) - t * t, 0);       amount += gCarE##i.x * (gCarE##i.z > 0 ? 1.1 : 0.6) * exp(-d2 / (r * r)) * saturate((way - t) / r * 0.5 + 0.6) * saturate(t + 1);     } }
  // Keep the long plume. Fade the six small tyre jets before skipping
  // their loop for the entire screen on a busy wet junction.
  [branch] if (gBudget.y > 0) {
    float plume = amount;
    NR_CARS(NR_WHEELS, gCarCount)
    amount = lerp(plume, amount, gBudget.y);
  }
  [branch]
  if (amount < 0.004) return 0;
  float2 swirl = pin.Tex * float2(gView.x / gView.y, 1);
  float n = txNoise3D.SampleLevel(samLinearSimple, float3(swirl.x * 1.7, gParams.x * 0.11, swirl.y * 1.7 + gParams.x * 0.13), 0).y * 0.6
    + txNoise3D.SampleLevel(samLinearSimple, float3(swirl.x * 4.3 + gParams.x * 0.21, gParams.x * 0.17, swirl.y * 4.3), 0).z * 0.4;
  return 1 - exp(-amount * lerp(0.45, 1.5, n));
}
