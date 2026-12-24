#include "road.hlsl"
// Shader cache does not notice changes in included files, so change this line with any change of road.hlsl: q3

// Which way surfaces face, found from depth in half resolution. rgb: normal in view space, a: distance, negative in the cabin, 0 for the sky
float4 main(PS_IN pin) {
  float2 step_ = gTexel.xy * 0.5, uv = __nr_snap(pin.Tex, step_);
  float3 pos = __nr_viewPos(uv, gView, gUp);
  [branch]
  if (pos.z >= 900 || pos.z < gWet.z * 0.8 && gWet.z < 2) return 0;
  float3 l = __nr_viewPos(uv - float2(gTexel.x, 0), gView, gUp), r = __nr_viewPos(uv + float2(gTexel.x, 0), gView, gUp);
  float3 t = __nr_viewPos(uv - float2(0, gTexel.y), gView, gUp), b = __nr_viewPos(uv + float2(0, gTexel.y), gView, gUp);
  float3 across = abs(l.z - pos.z) < abs(r.z - pos.z) ? pos - l : r - pos;
  float3 down = abs(t.z - pos.z) < abs(b.z - pos.z) ? pos - t : b - pos;
  float3 n = cross(across, down);
  n /= max(length(n), 1e-9);
  return float4(dot(n, pos) > 0 ? -n : n, pos.z < gWet.z * 0.8 ? -pos.z : pos.z);
}
