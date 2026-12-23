// Draws the cloud panorama into the sky: main view, reflections and mirrors all share the same clouds.
#define PI 3.14159265

float4 samplePanorama(float2 uv) {
  return lerp(txPrevious.SampleLevel(samLinearSimple, uv, 0), txCurrent.SampleLevel(samLinearSimple, uv, 0), gMix);
}

float4 main(PS_IN pin) {
  float3 dir = normalize(mul(float4(pin.Tex, 1, 1), gTexToCamera).xyz);
  clip(dir.y);
  float2 uv = float2(atan2(dir.x, dir.z) / (2 * PI) + 0.5, sqrt(asin(saturate(dir.y)) / (PI / 2)));
  uv.y = clamp(uv.y, 1.5 * gTexel.y, 1 - 1.5 * gTexel.y);

  // Four taps hide marching noise
  float2 o = gTexel.xy * 0.5;
  float4 a = samplePanorama(uv + o), b = samplePanorama(uv - o);
  float4 c = samplePanorama(uv + float2(o.x, -o.y)), d = samplePanorama(uv + float2(-o.x, o.y));
  float alpha = (a.w + b.w + c.w + d.w) / 4;
  float3 color = (a.rgb * a.w + b.rgb * b.w + c.rgb * c.w + d.rgb * d.w) / max(4 * alpha, 1e-4);
  alpha *= gOpacity * saturate(dir.y * 60);
  clip(alpha - 0.0005);

  // Raw output, the way stock aurora and meteors do it. Haze is already a part of the panorama
  return float4(color * gBrightness, alpha);
}
