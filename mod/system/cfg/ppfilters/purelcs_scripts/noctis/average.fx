// The scene in 1/8 of resolution, all pixels averaged, so light bounced by small lamps is steady. The sky is left out. In the
// cabin it is the cabin that is averaged, so displays and what the sun hits light what is next to them
float4 main(PS_IN pin) {
  float4 sum = 0, cabin = 0;
  [unroll]
  for (int y = 0; y < 4; ++y) {
    [unroll]
    for (int x = 0; x < 4; ++x) {
      float2 uv = pin.Tex + (float2(x, y) - 1.5) * 0.25 * gTexel.xy;
      float d = txDepth.SampleLevel(samPointClamp, uv, 0);
      float z = gView.z / (gUp.w - d * gView.w);
      float4 c = float4(min(max(txInput.SampleLevel(samLinearClamp, uv, 0).rgb, 0) * gScale, 6), 1);
      sum += c * (z > gWet.z && z < 600 ? 1 : 0);
      cabin += c * (z < gWet.z ? 1 : 0);
    }
  }
  if (cabin.a > sum.a) sum = cabin;
  return float4(sum.rgb / max(sum.a, 1), sum.a / 16);
}
