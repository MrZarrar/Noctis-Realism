#include "road.hlsl"
// Shader cache does not notice changes in included files, so change this line with any change of road.hlsl: s1

// Rays of a low sun between buildings and trees, 1/8 of resolution. How much open sky there is on the way from a pixel to the sun
float4 main(PS_IN pin) {
  [branch]
  if (gSun.z < 0.05) return 0;
  float2 to = float2(gSun.x / (gSun.z * gView.x) * 0.5 + 0.5, 0.5 - gSun.y / (gSun.z * gView.y) * 0.5);
  float turn = frac(52.9829189 * frac(dot(floor(pin.PosH.xy), float2(0.06711056, 0.00583715))));
  float3 sum = 0;
  float weights = 0, w = 1;
  [loop]
  for (int i = 0; i < 26; ++i) {
    float2 uv = lerp(pin.Tex, to, (i + turn) / 26);
    if (any(uv < 0 || uv > 1)) break;
    float near = saturate(1 - length((uv - to) * float2(gView.x / gView.y, 1)) * 1.1);
    if (txDepth.SampleLevel(samPointClamp, uv, 0) >= SKY_DEPTH) sum += min(max(txInput.SampleLevel(samLinearClamp, uv, 0).rgb, 0) * gScale, 3) * (w * near * near);
    weights += w;
    w *= 0.975;
  }
  // Fades while the sun leaves the screen
  float2 edge = saturate(1.35 - abs(to * 2 - 1) * 0.9);
  return float4(sum / max(weights, 1) * (edge.x * edge.y * smoothstep(0.05, 0.3, gSun.z)), 1);
}
