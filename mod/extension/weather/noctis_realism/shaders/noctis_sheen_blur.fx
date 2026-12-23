// Asphalt scatters light sideways as well, just a lot less than along the view. Also spreads the result a bit past the edges of
// the road, so that each full resolution pixel along those edges has something to use. Depth is kept in alpha.
float4 main(PS_IN pin) {
  int3 pixel = int3(pin.PosH.xy, 0);
  float4 sum = 0;
  float weights = 0;
  [unroll]
  for (int y = -1; y <= 1; ++y) {
    [unroll]
    for (int x = -6; x <= 6; ++x) {
      float4 c = txInput.Load(pixel + int3(x, y, 0));
      float w = exp(-0.5 * x * x / (2.1 * 2.1)) * (y == 0 ? 1 : 0.35) * (c.w > 0 ? 1 : 0);
      sum += c * w;
      weights += w;
    }
  }
  return weights > 0.001 ? sum / weights : 0;
}
