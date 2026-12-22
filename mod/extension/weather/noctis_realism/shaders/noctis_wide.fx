// Small versions of the scene. MODE 0: light outside of the cabin (premultiplied by coverage), later blurred and used as light
// scattered in the air. MODE 1: logarithm of luminance, a base for local contrast.
float4 main(PS_IN pin) {
  float4 sum = 0;
  [unroll]
  for (int y = 0; y < 4; ++y) {
    [unroll]
    for (int x = 0; x < 4; ++x) {
      float2 uv = pin.Tex + (float2(x, y) - 1.5) * 0.25 * gTexel.xy;
      float3 c = txInput.SampleLevel(samLinearClamp, uv, 0).rgb;
      c = c.r + c.g + c.b >= 0 ? c : 0;
      #if MODE == 0
        float d = txDepth.SampleLevel(samPointClamp, uv, 0);
        float outside = d >= 1 || gView.z / (gUp.w - d * gView.w) > 3.5;
        sum += float4(min(c, gParams.y), 1) * outside;
      #else
        sum += log2(dot(c, float3(0.2126, 0.7152, 0.0722)) * gParams.x + 0.001);
      #endif
    }
  }
  return sum / 16;
}
