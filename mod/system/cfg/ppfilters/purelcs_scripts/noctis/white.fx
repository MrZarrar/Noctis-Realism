// Colour of the light all around, one pixel. Each part of the view counts the same however bright it is. It follows slowly, the way eyes
// and cameras get used to orange street lamps. gParams.x: share of the new value
float4 main(PS_IN pin) {
  float3 light = 0;
  [unroll]
  for (int i = 0; i < 12; ++i) {
    float4 part = txInput.SampleLevel(samLinearClamp, float2((i % 4) * 0.25 + 0.125, (i / 4) / 3. + 0.1667), 0);
    light += part.rgb / (max(part.r, max(part.g, part.b)) + 1e-5) * saturate(part.a * 4);
  }
  light = max(light / max(max(light.r, max(light.g, light.b)), 1e-6), 0.02);
  float4 before = txBefore.Load(int3(0, 0, 0));
  return float4(before.a > 0.5 ? lerp(before.rgb, light, gParams.x) : light, 1);
}
