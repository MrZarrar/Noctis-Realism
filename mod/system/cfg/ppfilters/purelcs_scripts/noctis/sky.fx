// Sky of dusk and night, painted into the HDR picture before anything else sees it, so haze, wet roads and glow all take its colours.
// Colours change with height in five steps, separately for clear sky, lit clouds and their shade. Clouds are a flat layer lit from the
// side of the sun and from below. Alpha: how much of a pixel is painted, scene.fx leaves its grading off there.
// gParams: x amount, y share of clouds, z stars, w aurora. gTexel: x, y size of a pixel, z time in seconds, w share of the old sky that
// stays on top (rain, snow, smoke and lamps in front of a black sky). gSunset: saturation
static const float SKY_DEPTH = 0.9999995;

// The texture is stored as BGRA. In this order x is the finest noise and w the smoothest
float4 noise(float x, float y, float z) { return txNoise3D.SampleLevel(samLinearSimple, float3(x, z, y), 0).zyxw; }

float3 ramp(float h, float3 a, float3 b, float3 c, float3 d, float3 e) {
  float3 r = lerp(a, b, smoothstep(0, 0.07, h));
  r = lerp(r, c, smoothstep(0.07, 0.2, h));
  r = lerp(r, d, smoothstep(0.2, 0.45, h));
  return lerp(r, e, smoothstep(0.45, 0.9, h));
}

float density(float2 p) {
  float2 w = p + (float2(noise(p.x * 0.21, p.y * 0.21, 0.35).z, noise(p.x * 0.21, p.y * 0.21, 0.75).z) - 0.5) * 0.45;
  return noise(w.x * 0.07, w.y * 0.10, 0.1).w * 0.36 + noise(w.x * 0.15, w.y * 0.24, 0.3).z * 0.27 + noise(w.x * 0.36, w.y * 0.55, 0.5).y * 0.21
    + noise(w.x * 0.62, w.y * 0.95, 0.7).x * 0.11 + noise(w.x * 1.9, w.y * 2.7, 0.9).x * 0.05
    + (noise(w.x * 4.7, w.y * 6.1, 0.2).x - 0.5) * 0.025;
}

float hash(float2 p, float k) { return frac(abs(sin(dot(p, float2(127.1, 311.7)) + k * 74.7)) * 4375.8545); }

float stars(float az, float h, float size, float rare, float sharp) {
  float2 u = float2(az, asin(min(h, 1))) * size;
  float2 cell = floor(u);
  float2 d = (u - cell - float2(hash(cell, 1), hash(cell, 2)) * 0.6 - 0.2) * float2(sqrt(max(1 - h * h, 0.01)), 1);
  float twinkle = 0.75 + 0.25 * sin(gTexel.z * (2 + 5 * hash(cell, 5)) + 40 * hash(cell, 6));
  return hash(cell, 3) > rare ? exp(-dot(d, d) * sharp) * (0.3 + 0.7 * hash(cell, 4)) * twinkle : 0;
}

float3 aurora(float az, float h, float off, float base, float height) {
  float t = gTexel.z;
  float turns = az / 6.2831853; // whole repeats around the horizon, so there is no seam behind
  float wave = (noise(turns + off, t * 0.0011, 0.2 + off).w - 0.5) * 0.62 + (noise(turns * 3 + off, t * 0.0022, 0.6).z - 0.5) * 0.10;
  float v = h - base - wave;
  float rays = 0.35 + 1.235 * pow(noise(turns * 16 + v * 0.55 + off, t * 0.004, 0.4).y, 1.5);
  rays *= 0.45 + 0.825 * noise(turns * 44 + v * 0.9 + off, t * 0.007, 0.8).z;
  float band = smoothstep(-0.012, 0.03, v) * exp(-max(v, 0) / height * 3.9) * smoothstep(0.35, 0.7, noise(turns * 2 + off * 2, t * 0.0009 + 0.5, 0.9).w);
  float3 colour = lerp(lerp(float3(0.16, 1, 0.42), float3(0.1, 0.8, 0.66), smoothstep(0.05, 0.22, v)), float3(0.75, 0.18, 0.75), smoothstep(0.1, 0.36, v));
  return colour * (band * rays);
}

float4 main(PS_IN pin) {
  float3 input = txInput.SampleLevel(samPointClamp, pin.Tex, 0).rgb;
  // Edges of trees and poles are a mix of both, so the new sky goes into them by the same share
  float cover = txDepth.SampleLevel(samPointClamp, pin.Tex, 0) >= SKY_DEPTH ? 1 : 0;
  float3 old = input * cover;
  [unroll]
  for (int i = 0; i < 4; ++i) {
    float2 uv = pin.Tex + float2(i & 1 ? 0.8 : -0.8, i & 2 ? 0.8 : -0.8) * gTexel.xy;
    float s = txDepth.SampleLevel(samPointClamp, uv, 0) >= SKY_DEPTH ? 1 : 0;
    cover += s;
    old += txInput.SampleLevel(samPointClamp, uv, 0).rgb * s;
  }
  [branch]
  if (cover == 0) return float4(input, 0);
  old = cover == 5 ? input : old / cover;
  cover /= 5;

  float3 dir = normalize(float3((pin.Tex.x * 2 - 1) * gView.x, (1 - pin.Tex.y * 2) * gView.y, 1));
  float h = max(dot(dir, gUp.xyz), 0);
  float2 level = float2(dot(dir, gToWorldX.xyz), dot(dir, gToWorldZ.xyz));
  float2 sun = normalize(float2(dot(gSun.xyz, gToWorldX.xyz), dot(gSun.xyz, gToWorldZ.xyz)) + 1e-4);
  float toward = dot(level / max(length(level), 1e-4), sun) * 0.5 + 0.5;
  float az = atan2(level.x, level.y);

  float2 p = level / (h + 0.09) + gTexel.z * float2(0.0016, 0.0007);
  float d = density(p), from = 1 - gParams.y;
  float alpha = smoothstep(from - 0.05, from + 0.10, d) * smoothstep(0, 0.05, h + 0.012);
  float thick = smoothstep(from + 0.02, from + 0.26, d);
  float edge = saturate((d - density(p + sun * 0.22)) * 7 + 0.55) * (1 - 0.72 * thick);
  float hs = h * lerp(1.35, 0.8, toward);
  float3 sky = ramp(hs, gA0.rgb, gA1.rgb, gA2.rgb, gA3.rgb, gA4.rgb) * lerp(0.62, 1.08, toward);
  float3 cloud = lerp(ramp(hs, gC0.rgb, gC1.rgb, gC2.rgb, gC3.rgb, gC4.rgb), ramp(hs, gB0.rgb, gB1.rgb, gB2.rgb, gB3.rgb, gB4.rgb), edge)
    * lerp(0.72, 1.08, toward);

  [branch]
  if (gParams.z > 0.01)
    sky += (stars(az, h, 170, 0.982, 100) * 0.45 + stars(az, h, 80, 0.988, 169) * 0.9) * smoothstep(0.03, 0.3, h) * gParams.z * 0.6 * float3(0.85, 0.93, 1.1);
  [branch]
  if (gParams.w > 0.01) {
    float3 a = (aurora(az, h, 0, 0.10, 0.42) * 0.22 + aurora(az, h, 0.37, 0.30, 0.36) * 0.13) * gParams.w;
    sky += a;
    cloud += a * 0.35;
  }
  float3 c = max(lerp(sky, cloud, alpha * 0.93), 1e-5);
  c = max(lerp(dot(c, float3(0.2126, 0.7152, 0.0722)), c, gSunset), 1e-5);
  // Banding shows on such dark and smooth colours
  c *= 1 + (frac(52.9829189 * frac(dot(pin.PosH.xy, float2(0.06711056, 0.00583715)))) - 0.5) * 0.035;
  c = 0.18 * pow(c / 0.18, 1 / 0.61) / gScale;
  float amount = gParams.x * cover;
  return float4(max(input + (c - old * (1 - gTexel.w)) * amount, 0), amount);
}
