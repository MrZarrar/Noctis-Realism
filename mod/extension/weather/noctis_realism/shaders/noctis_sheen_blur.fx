// Asphalt scatters light sideways as well, just a lot less than along the view. Stays on the road, keeps its depth in alpha.
float4 main(PS_IN pin) {
  int3 pixel = int3(pin.PosH.xy, 0);
  float z = txInput.Load(pixel).w;
  [branch]
  if (z <= 0) return 0;
  float3 sum = 0;
  float weights = 0;
  [unroll]
  for (int i = -6; i <= 6; ++i) {
    float4 c = txInput.Load(pixel + int3(i, 0, 0));
    float w = exp(-0.5 * i * i / (2.1 * 2.1)) * (c.w > 0 && abs(c.w - z) < 0.15 * z ? 1 : 0);
    sum += c.rgb * w;
    weights += w;
  }
  return float4(sum / max(weights, 1e-3), z);
}
