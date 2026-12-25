// Takes the noise pattern out of bounce.fx without blurring over edges. gParams.x: distance between taps
float4 main(PS_IN pin) {
  float4 s = txSurface.SampleLevel(samPointClamp, pin.Tex, 0);
  [branch]
  if (s.a == 0) return float4(0, 0, 0, 1);
  float4 sum = 0;
  float weights = 0, limit = s.a < 0 ? 0.02 - 0.03 * s.a : 0.06 * s.a + 0.1;
  [unroll]
  for (int y = -1; y <= 1; ++y) {
    [unroll]
    for (int x = -1; x <= 1; ++x) {
      float2 uv = pin.Tex + float2(x, y) * gTexel.xy * gParams.x;
      float4 o = txSurface.SampleLevel(samPointClamp, uv, 0);
      float w = saturate(1 - abs(o.a - s.a) / limit) * saturate(dot(o.rgb, s.rgb) * 2 - 0.6) * (o.a * s.a > 0 ? 1 : 0) + (x == 0 && y == 0 ? 0.01 : 0);
      sum += txInput.SampleLevel(samPointClamp, uv, 0) * w;
      weights += w;
    }
  }
  return sum / weights;
}
