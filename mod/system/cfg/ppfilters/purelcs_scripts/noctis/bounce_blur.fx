// Takes the noise pattern out of bounce.fx without blurring over edges. gParams.x: distance between taps
float4 main(PS_IN pin) {
  float4 s = txSurface.SampleLevel(samPointClamp, pin.Tex, 0);
  [branch]
  if (s.a <= 0) return 0;
  float4 sum = 0;
  [unroll]
  for (int y = -2; y <= 2; ++y) {
    [unroll]
    for (int x = -2; x <= 2; ++x) {
      float2 uv = pin.Tex + float2(x, y) * gTexel.xy * gParams.x;
      float4 o = txSurface.SampleLevel(samPointClamp, uv, 0);
      float w = saturate(1 - abs(o.a - s.a) / (0.06 * s.a + 0.1)) * saturate(dot(o.rgb, s.rgb) * 2 - 0.6) * (o.a > 0 ? 1 : 0) + (x == 0 && y == 0 ? 0.01 : 0);
      sum += float4(txInput.SampleLevel(samPointClamp, uv, 0).rgb, 1) * w;
    }
  }
  return float4(sum.rgb / sum.a, s.a);
}
