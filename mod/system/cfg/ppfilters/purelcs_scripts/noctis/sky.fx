#include "sky.hlsl"
// Shader cache does not notice changes in included files, so change this line with any change of sky.hlsl: w3

// Puts the sky of dusk and night into the HDR picture before anything else sees it, so haze, wet roads and glow all take its colours.
// Alpha of the result: how much of a pixel is replaced, scene.fx leaves its grading off there.
// gParams: x amount. gTexel: x, y size of a pixel, w share of the old sky that stays on top (rain, snow, smoke and lamps in front of a
// black sky). gSunset: saturation
static const float SKY_DEPTH = 0.9999995;

float3 toWorld(float3 v) { return float3(dot(v, gToWorldX.xyz), dot(v, gUp.xyz), dot(v, gToWorldZ.xyz)); }

float4 main(PS_IN pin) {
  float3 input = txInput.SampleLevel(samPointClamp, pin.Tex, 0).rgb;
  // Edges of trees and poles are a mix of both, so the new sky goes into them by the same share
  float cover = txDepth.SampleLevel(samPointClamp, pin.Tex, 0) >= SKY_DEPTH ? 1 : 0;
  float3 old = input * cover;
  [unroll]
  for (int i = 0; i < 4; ++i) {
    float2 uv = pin.Tex + float2(i & 1 ? 0.8 : -0.8, i & 2 ? 0.8 : -0.8) * gTexel.xy;
    float s = txDepth.SampleLevel(samPointClamp, uv, 0) >= SKY_DEPTH ? 1 : 0;
    cover += s;
    old += txInput.SampleLevel(samPointClamp, uv, 0).rgb * s;
  }
  [branch]
  if (cover == 0) return float4(input, 0);
  old = cover == 5 ? input : old / cover;
  cover /= 5;

  float3 dir = normalize(float3((pin.Tex.x * 2 - 1) * gView.x, (1 - pin.Tex.y * 2) * gView.y, 1));
  float3 c = __nr_sky(toWorld(dir), toWorld(gSun.xyz), toWorld(gMoon.xyz)).rgb;
  // Banding shows on such dark and smooth colours
  c *= 1 + (frac(52.9829189 * frac(dot(pin.PosH.xy, float2(0.06711056, 0.00583715)))) - 0.5) * 0.035;
  c = 0.18 * pow(c / 0.18, 1 / 0.61) / gScale;
  float amount = gParams.x * cover;
  // Mist and drops on a windscreen belong in front of the new sky: colour times cover, from the app that draws them
  float4 veil = txVeil.SampleLevel(samLinearClamp, pin.Tex, 0);
  return float4(max(input + (c * (1 - saturate(veil.a)) - max(old - veil.rgb, 0) * (1 - gTexel.w)) * amount, 0), amount * (1 - saturate(veil.a)));
}
