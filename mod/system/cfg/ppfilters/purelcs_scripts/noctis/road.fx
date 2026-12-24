#include "road.hlsl"
// Shader cache does not notice changes in included files, so change this line with any change of road.hlsl: p5

// Where asphalt is, half resolution. Found once and used by reflections, materials and paint
float4 main(PS_IN pin) {
  float3 pos = __nr_viewPos(pin.Tex, gView, gUp);
  return __nr_roadMask(pin.Tex, gTexel.xy * 0.5, pos, gView, gUp);
}
