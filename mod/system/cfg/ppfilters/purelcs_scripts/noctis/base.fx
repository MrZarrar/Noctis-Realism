// Logarithm of luminance in 1/16 of resolution. Gets blurred and becomes the base for local contrast.
float4 main(PS_IN pin) {
  float sum = 0;
  [unroll]
  for (int y = 0; y < 4; ++y) {
    [unroll]
    for (int x = 0; x < 4; ++x) {
      float3 c = txInput.SampleLevel(samLinearClamp, pin.Tex + (float2(x, y) - 1.5) * 0.25 * gTexel.xy, 0).rgb;
      sum += log2(max(dot(c, float3(0.2126, 0.7152, 0.0722)) * gScale, 0) + 1e-5);
    }
  }
  return sum / 16;
}
