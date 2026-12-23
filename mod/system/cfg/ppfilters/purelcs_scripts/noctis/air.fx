// Light outside of the cabin in 1/16 of resolution, with coverage in alpha. Blurred a lot, it is what haze in the distance scatters.
float4 main(PS_IN pin) {
  float4 sum = 0;
  [unroll]
  for (int y = 0; y < 4; ++y) {
    [unroll]
    for (int x = 0; x < 4; ++x) {
      float2 uv = pin.Tex + (float2(x, y) - 1.5) * 0.25 * gTexel.xy;
      float d = txDepth.SampleLevel(samPointClamp, uv, 0);
      float3 c = max(txInput.SampleLevel(samLinearClamp, uv, 0).rgb, 0) * gScale;
      sum += float4(min(c, 4), 1) * (d >= 1 || gView.z / (gUp.w - d * gView.w) > gWet.z ? 1 : 0);
    }
  }
  return sum / 16;
}
