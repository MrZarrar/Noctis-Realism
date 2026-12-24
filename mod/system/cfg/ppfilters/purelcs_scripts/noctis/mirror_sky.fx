#include "sky.hlsl"
// Shader cache does not notice changes in included files, so change this line with any change of sky.hlsl: t4

// The same sky for mirrors. Drawn by CSP while it draws a mirror, behind everything
float4 main(PS_IN pin) {
  float3 dir = normalize(mul(float4(pin.Tex, 1, 1), gTexToCamera).xyz);
  float3 c = __nr_sky(dir, gSunWorld.xyz, gMoonWorld.xyz).rgb;
  return float4(0.18 * pow(c / 0.18, 1 / 0.61) / gScale, gParams.x);
}
