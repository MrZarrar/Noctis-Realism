#include "road.hlsl"
// Shader cache does not notice changes in included files, so change this line with any change of road.hlsl: q4

// Mirror image in wet asphalt, 3/8 resolution. Each road pixel sends a ray along the mirrored view direction through the depth of the
// scene and takes the colour of what it hits: cars, lamps, walls, buildings. Rays that hit nothing see the sky. Result is
// premultiplied by the road mask, so it can be blurred without mixing in anything that is not road.
// gParams: x tilt by ripples, y brightest colour allowed, z rain, w time
// Rings of drops: one drop per cell, its ring grows and fades. Returns tilt
float2 rings(float2 p, float time, float rain) {
  float2 cell = floor(p), at = frac(p) - 0.5;
  float h = frac(sin(dot(cell, float2(127.1, 311.7))) * 4375.85);
  float turn = time * (0.9 + 0.5 * h) + h * 17, age = frac(turn);
  float2 k = float2(frac(sin(floor(turn) * 7.7 + h * 91) * 437.5), frac(sin(floor(turn) * 3.1 + h * 57) * 941.3));
  if (k.x * 0.9 + 0.1 > rain) return 0;
  at -= (k - 0.5) * 0.45;
  float r = length(at), wave = (r - age * 0.42) * 34;
  return at / max(r, 1e-3) * sin(wave) * exp(-wave * wave * 0.16) * (1 - age) * (1 - age);
}

float2 project(float3 p) {
  return float2(p.x / (p.z * gView.x) * 0.5 + 0.5, 0.5 - p.y / (p.z * gView.y) * 0.5);
}

float4 main(PS_IN pin) {
  float3 pos = __nr_viewPos(__nr_snap(pin.Tex, gTexel.xy), gView, gUp);
  [branch]
  if (pos.z < gWet.z || pos.z > 280) return 0;
  float road = txRoad.SampleLevel(samPointClamp, pin.Tex, 0).r;
  [branch]
  if (road < 0.01) return 0;

  float3 view = normalize(pos);
  float2 world = float2(dot(pos, gToWorldX.xyz) + gToWorldX.w, dot(pos, gToWorldZ.xyz) + gToWorldZ.w);
  float2 ripple = txNoise3D.SampleLevel(samLinearSimple, float3(world.x / 2.3, 0.4, world.y / 2.3), 0).xy - 0.5;
  [branch]
  if (gBudget.z > 0 && gParams.z > 0.02 && pos.z < 24) {
    float2 drops = rings(world / 0.31, gParams.w, gParams.z) + rings(world / 0.47 + 3.7, gParams.w * 0.8 + 5, gParams.z);
    ripple += drops * gBudget.z * (1.5 * (1 - smoothstep(9, 24, pos.z)));
  }
  // World axes, so rings stay round in every direction
  float3 side = normalize(gToWorldX.xyz - gUp.xyz * dot(gToWorldX.xyz, gUp.xyz)), along = normalize(gToWorldZ.xyz - gUp.xyz * dot(gToWorldZ.xyz, gUp.xyz));
  float3 n = normalize(gUp.xyz + side * (ripple.x * gParams.x) + along * (ripple.y * gParams.x * 0.7));
  float3 dir = reflect(view, n);

  float t = 0.12, before = 0;
  float2 uv = pin.Tex;
  float3 colour = -1;
  bool under = false;
  [loop]
  for (int i = 0; i < 32; ++i) {
    float3 p = pos + dir * t;
    uv = project(p);
    if (p.z < 0.5 || any(uv < 0.002 || uv > 0.998)) break;
    float sceneZ = __nr_viewZ(uv, gView, gUp);
    float behind = p.z - sceneZ;
    // Far ahead one pixel covers metres of road, so a ray always seems to be behind the very spot it starts from. Road is not something
    // to hit, or it mirrors only itself from about 20 m on and wetness appears to fill in while driving
    bool ground = dot(__nr_viewDir(uv, gView) * sceneZ - pos, gUp.xyz) < min(0.004 * pos.z, 0.3) + 0.02 * max(sceneZ - pos.z, 0);
    if (!ground && behind > 0 && behind < 0.35 + (t - before) * 1.2) {
      float a = before, b = t;
      [unroll]
      for (int j = 0; j < 3; ++j) {
        float m = (a + b) * 0.5;
        p = pos + dir * m;
        uv = project(p);
        if (p.z > __nr_viewZ(uv, gView, gUp)) b = m; else a = m;
      }
      if (__nr_viewZ(uv, gView, gUp) > gWet.z) colour = txInput.SampleLevel(samLinearClamp, uv, 0).rgb;
      // Drops on the windscreen are part of the picture, and each would show up as a spark on the road
      [branch]
      if (gWet.z > 2 && colour.r >= 0) {
        float3 around = 0;
        [unroll]
        for (int k = 0; k < 4; ++k) around += txInput.SampleLevel(samLinearClamp, uv + float2(k & 1 ? 5 : -5, k & 2 ? 5 : -5) * gTexel.xy, 0).rgb;
        colour = min(colour, around * 0.75);
      }
      break;
    }
    // Close behind something thick: the underside of a car, which the screen does not show. It is dark there
    under = under || !ground && behind > 0 && t < 2.5 && p.z - behind > gWet.z;
    before = t;
    t *= 1.27;
  }
  if (colour.r < 0) {
    // Sky, or something outside of the screen: average light from around the edge the ray left through
    float2 far = dir.z > 0.01 ? project(dir) : float2(0.5, 0);
    colour = all(far > 0.002 && far < 0.998) && __nr_viewZ(far, gView, gUp) >= 9999 ? txInput.SampleLevel(samLinearClamp, far, 0).rgb
      : txAir.SampleLevel(samLinearClamp, saturate(far), 0).rgb / max(txAir.SampleLevel(samLinearClamp, saturate(far), 0).a, 0.05) / gScale;
    if (under) colour = min(colour, txAir.SampleLevel(samLinearClamp, pin.Tex, 0).rgb / max(txAir.SampleLevel(samLinearClamp, pin.Tex, 0).a, 0.05) / gScale) * 0.12;
  }
  return float4(clamp(colour, 0, gParams.y), 1) * road;
}
