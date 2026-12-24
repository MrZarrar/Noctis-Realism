#include "road.hlsl"
// Shader cache does not notice changes in included files, so change this line with any change of road.hlsl: s1

// Shadows of pillars, steering wheel and hands from the light of the windows, quarter resolution. A ray goes from each place in the cabin
// towards where most of the light comes from. As a lamp passes, they move over the dashboard. 1: lit
float4 main(PS_IN pin) {
  float4 s = txSurface.SampleLevel(samPointClamp, pin.Tex, 0);
  [branch]
  if (s.a >= 0) return 1;
  static const float3 WEIGHTS = float3(0.2126, 0.7152, 0.0722);
  float3 from = float3(dot(txCabinLight.Load(int3(1, 0, 0)).rgb, WEIGHTS), dot(txCabinLight.Load(int3(2, 0, 0)).rgb, WEIGHTS), dot(txCabinLight.Load(int3(3, 0, 0)).rgb, WEIGHTS));
  float average = dot(txCabinLight.Load(int3(0, 0, 0)).rgb, WEIGHTS), strength = length(from);
  if (strength < 1e-6) return 1;
  // Light through a windscreen comes from ahead. Bent up and to its side a bit, or it would run along the dashboard
  float3 dir = normalize(from / strength + gUp.xyz * 0.55 - float3(0, 0, 0.35));
  float3 pos = __nr_viewDir(pin.Tex, gView) * -s.a + s.rgb * 0.008;
  float turn = frac(52.9829189 * frac(dot(floor(pin.PosH.xy), float2(0.06711056, 0.00583715)))), shade = 0;
  [loop]
  for (int i = 0; i < 14; ++i) {
    float t = 0.012 + 0.6 * pow((i + turn) / 14, 1.6);
    float3 p = pos + dir * t;
    if (p.z < 0.06) break;
    float2 uv = float2(p.x / (p.z * gView.x) * 0.5 + 0.5, 0.5 - p.y / (p.z * gView.y) * 0.5);
    if (any(uv < 0 || uv > 1)) break;
    float behind = p.z - __nr_viewZ(uv, gView, gUp);
    if (behind > 0.006 + 0.03 * t && behind < 0.22) { shade = saturate(1.25 - t * 1.5); break; }
  }
  return 1 - shade * saturate(strength / max(average, 1e-6) * 0.9);
}
