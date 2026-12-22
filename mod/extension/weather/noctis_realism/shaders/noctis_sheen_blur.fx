// Tall blur for road sheen: hides ray noise and turns reflections into streaks. Stays on the road.
float4 main(PS_IN pin) {
  float mask = txInput.SampleLevel(samPointClamp, pin.Tex, 0).w;
  [branch]
  if (mask < 0.01) return 0;
  float3 sum = 0;
  float weights = 0;
  [unroll]
  for (int i = -7; i <= 7; ++i) {
    float w = exp(-0.5 * i * i / (3.2 * 3.2));
    float side = (i & 1) ? 0.75 : -0.75; // alternating sides cover the horizontal direction for free
    float4 c = txInput.SampleLevel(samLinearClamp, pin.Tex + float2(side, i) * gTexel.xy, 0);
    sum += c.rgb * w;
    weights += w * saturate(c.w * 4);
  }
  return float4(sum / max(weights, 1e-3) * mask, mask);
}
