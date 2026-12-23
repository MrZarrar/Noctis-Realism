// Quarter resolution scene for road sheen: averaged light, plus depth of the brightest part of each block, so that thin lamps in
// front of the sky keep their real distance. Averaging makes sure that even a lamp of a single pixel gets reflected.
float4 main(PS_IN pin) {
  float3 sum = 0;
  float best = -1, bestZ = 0;
  [unroll]
  for (int i = 0; i < 4; ++i) {
    float2 uv = pin.Tex + (float2(i & 1, i >> 1) - 0.5) * 0.5 * gTexel.xy;
    float3 c = txInput.SampleLevel(samLinearClamp, uv, 0).rgb;
    c = c.r + c.g + c.b >= 0 ? min(c, gParams.y) : 0;
    sum += c;
    float luma = dot(c, float3(0.2126, 0.7152, 0.0722));
    if (luma > best) {
      float d = txDepth.SampleLevel(samPointClamp, uv, 0);
      best = luma;
      bestZ = d >= 1 ? 3000 : min(gView.z / (gUp.w - d * gView.w), 3000);
    }
  }
  return float4(sum / 4, bestZ);
}
