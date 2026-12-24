#include "road.hlsl"
// Shader cache does not notice changes in included files, so change this line with any change of road.hlsl: p5

// Light bounced between surfaces, quarter resolution: a sunlit wall lights the side of a car, tail lights and shop windows light the road.
// Each pixel gathers light of 14 places around it, weighted by how both surfaces face each other. gParams.x: radius in metres
// Alpha: in the cabin how open a place is, 0 deep in a seam
float4 main(PS_IN pin) {
  float4 s = txSurface.SampleLevel(samPointClamp, pin.Tex, 0);
  [branch]
  if (s.a == 0 || s.a > 160) return float4(0, 0, 0, 1);
  bool cabin = s.a < 0;
  float z = abs(s.a), shade = 0;
  float3 pos = __nr_viewDir(pin.Tex, gView) * z;
  float radius = clamp((cabin ? 0.25 : gParams.x) / (z * gView.y) * 0.5, 0.03, 0.33);
  float turn = frac(52.9829189 * frac(dot(floor(pin.PosH.xy), float2(0.06711056, 0.00583715))));
  float3 sum = 0;
  [unroll]
  for (int i = 0; i < 14; ++i) {
    float a = (i + turn) * 2.39996, r = (i + 0.4 + turn * 0.6) / 14;
    float2 uv = pin.Tex + float2(cos(a) * gView.y / gView.x, sin(a)) * r * radius;
    float4 o = txSurface.SampleLevel(samPointClamp, uv, 0);
    o.a *= cabin ? -1 : 1;
    float3 v = __nr_viewDir(uv, gView) * o.a - pos;
    float d2 = dot(v, v) + (cabin ? 0.0004 : 0.05);
    v /= sqrt(d2);
    float form = saturate(dot(s.rgb, v)) * saturate(dot(o.rgb, -v) + 0.15);
    // Area a tap stands for, in square metres
    float area = r * pow(radius * 2 * o.a * gView.y, 2) * 6.2832 / 14;
    bool valid = o.a > 0 && all(uv > 0) && all(uv < 1);
    if (cabin && valid) shade += saturate(dot(s.rgb, v) - 0.12) * saturate(1 - d2 / 0.03);
    sum += txAverage.SampleLevel(samLinearClamp, uv, 0).rgb * (valid ? form * min(area / (d2 * 3.1416), 0.35) : 0);
  }
  return float4(min(sum, 3), cabin ? saturate(1 - shade * 0.24) : 1);
}
