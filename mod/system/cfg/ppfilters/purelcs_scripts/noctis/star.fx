// Stars around small lamps, the way blades of a lens draw them. Quarter resolution. Looks along three lines through each pixel for lamps.
// Version: 2. gParams.x: brightness where a lamp starts, y: length on the screen
float3 lampAt(float2 uv) {
  float3 c = max(txInput.SampleLevel(samLinearClamp, uv, 0).rgb, 0) * gScale;
  float peak = max(c.r, max(c.g, c.b));
  [branch]
  if (peak < gParams.x || any(uv < 0 || uv > 1)) return 0;
  float d = txDepth.SampleLevel(samPointClamp, uv, 0);
  // Lamps are white or orange. Tail lights are red and get none, neither do screens in the cabin and things close by
  float lamp = smoothstep(9, 16, gView.z / (gUp.w - d * gView.w)) * (d < 1 ? 1 : 0) * smoothstep(0.12, 0.35, c.g / peak);
  return c / peak * (min(peak, 40) - gParams.x) / 40 * lamp;
}

float4 main(PS_IN pin) {
  float3 sum = 0;
  float turn = frac(52.9829189 * frac(dot(floor(pin.PosH.xy), float2(0.06711056, 0.00583715))));
  [unroll]
  for (int a = 0; a < 3; ++a) {
    float2 way = float2(sin(a * 1.0472 + 0.12), cos(a * 1.0472 + 0.12)) * gParams.y * float2(gView.y / gView.x, 1);
    [unroll]
    for (int i = -9; i <= 9; ++i) {
      float far = abs(i) / 9.;
      sum += lampAt(pin.Tex + way * (i + (turn - 0.5) * 0.7) / 9.) * ((1 - far) * (1 - far) * exp(-far * 2.2));
    }
  }
  // Only single lamps. In a row of them, or along a strip, stars run into each other and turn into fuzz
  float busy = 0;
  [unroll]
  for (int k = 0; k < 12; ++k) busy += dot(lampAt(pin.Tex + float2(cos(k * 2.4), sin(k * 2.4)) * sqrt((k + 0.5) / 12) * gParams.y * 1.3 * float2(gView.y / gView.x, 1)), 1. / 3) > 0.01 ? 1 : 0;
  return float4(sum * (1 - smoothstep(0.5, 2.5, busy)), 1);
}
