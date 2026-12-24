// The scene in 1/8 of resolution, all pixels averaged, so light bounced by small lamps is steady. Cabin and sky are left out
float4 main(PS_IN pin) {
  float4 sum = 0;
  [unroll]
  for (int y = 0; y < 4; ++y) {
    [unroll]
    for (int x = 0; x < 4; ++x) {
      float2 uv = pin.Tex + (float2(x, y) - 1.5) * 0.25 * gTexel.xy;
      float d = txDepth.SampleLevel(samPointClamp, uv, 0);
      float z = gView.z / (gUp.w - d * gView.w);
      sum += float4(min(max(txInput.SampleLevel(samLinearClamp, uv, 0).rgb, 0) * gScale, 6), 1) * (z > gWet.z && z < 600 ? 1 : 0);
    }
  }
  return float4(sum.rgb / max(sum.a, 1), sum.a / 16);
}
