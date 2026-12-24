// Rounds normals of surface.fx: triangles of cars would show up in reflections otherwise. Edges stay.
float4 main(PS_IN pin) {
  float4 c = txSurface.SampleLevel(samPointClamp, pin.Tex, 0);
  [branch]
  if (c.a == 0) return 0;
  float z = abs(c.a), limit = c.a < 0 ? 0.01 + 0.015 * z : 0.12 + 0.02 * z;
  float radius = clamp((c.a < 0 ? 0.003 : 0.045) / (z * gView.y), gTexel.y * 1.5, gTexel.y * 16);
  float3 sum = c.rgb;
  [unroll]
  for (int i = 0; i < 16; ++i) {
    float a = i * 2.39996, r = sqrt((i + 0.5) / 16);
    float4 s = txSurface.SampleLevel(samPointClamp, pin.Tex + float2(cos(a) * gTexel.x / gTexel.y, sin(a)) * r * radius, 0);
    sum += s.rgb * (s.a * c.a > 0 ? saturate(1 - abs(s.a - c.a) / limit) * smoothstep(0.55, 0.85, dot(s.rgb, c.rgb)) : 0);
  }
  return float4(normalize(sum), c.a);
}
