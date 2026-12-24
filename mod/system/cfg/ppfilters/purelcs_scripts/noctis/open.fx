// Share of open sky, 1/16 of resolution. Gets blurred, so clouds stop moving gently near buildings and cables
float4 main(PS_IN pin) {
  float sum = 0;
  [unroll]
  for (int i = 0; i < 16; ++i) sum += txDepth.SampleLevel(samPointClamp, pin.Tex + (float2(i % 4, i / 4) - 1.5) * 0.25 * gTexel.xy, 0) >= 0.9999995 ? 1. / 16 : 0;
  return sum;
}
