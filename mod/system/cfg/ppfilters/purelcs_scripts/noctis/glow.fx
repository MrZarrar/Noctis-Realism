// Light sources in 1/8 of resolution. All pixels count, so small distant lamps glow steadily and do not flicker.
// gParams.x: brightness where glow starts. Screens and gauges in the cabin are left out.
float4 main(PS_IN pin) {
  float3 sum = 0;
  [unroll]
  for (int y = 0; y < 4; ++y) {
    [unroll]
    for (int x = 0; x < 4; ++x) {
      float2 uv = pin.Tex + (float2(x, y) - 1.5) * 0.25 * gTexel.xy;
      float d = txDepth.SampleLevel(samPointClamp, uv, 0);
      float3 c = max(txInput.SampleLevel(samLinearClamp, uv, 0).rgb, 0) * gScale;
      float peak = max(c.r, max(c.g, c.b));
      c *= max(peak - gParams.x, 0) / max(peak, 1e-4);
      c *= min(1, 50 / max(peak, 1e-4));
      sum += c * (d >= 1 || gView.z / (gUp.w - d * gView.w) > gWet.z * 0.7 ? 1 : 0);
    }
  }
  return float4(sum / 16, 1);
}
