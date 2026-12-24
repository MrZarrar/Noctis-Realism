#include "road.hlsl"
// Shader cache does not notice changes in included files, so change this line with any change of road.hlsl: q3

// Where asphalt is, half resolution. Found once and used by reflections, materials and paint
float4 main(PS_IN pin) {
  float2 uv = __nr_snap(pin.Tex, gTexel.xy * 0.5);
  float3 pos = __nr_viewPos(uv, gView, gUp);
  return __nr_roadMask(uv, gTexel.xy * 0.5, pos, gView, gUp);
}
