// Colour of the light all around, one pixel. Each part of the view counts the same however bright it is. It follows slowly, the way eyes
// and cameras get used to orange street lamps. Alpha: how bright it is all around. gParams.x: share of the new value
float4 main(PS_IN pin) {
  float3 light = 0;
  float bright = 0, count = 1e-4;
  [unroll]
  for (int i = 0; i < 12; ++i) {
    float4 part = txInput.SampleLevel(samLinearClamp, float2((i % 4) * 0.25 + 0.125, (i / 4) / 3. + 0.1667), 0);
    light += part.rgb / (max(part.r, max(part.g, part.b)) + 1e-5) * saturate(part.a * 4);
    bright += log2(dot(part.rgb, float3(0.2126, 0.7152, 0.0722)) / max(part.a, 0.05) + 1e-4) * saturate(part.a * 4);
    count += saturate(part.a * 4);
  }
  light = max(light / max(max(light.r, max(light.g, light.b)), 1e-6), 0.02);
  float4 before = txBefore.Load(int3(0, 0, 0));
  float4 now = float4(light, exp2(bright / count));
  return before.a > 0 ? lerp(before, now, gParams.x) : now;
}
