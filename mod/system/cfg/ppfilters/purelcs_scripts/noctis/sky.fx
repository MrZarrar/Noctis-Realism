// Sky of dusk and night, put into the HDR picture before anything else sees it, so haze, wet roads and glow all take its colours. Four
// photographs of real skies, public domain (CC0) from Poly Haven, prepared by tools/make_skies.py. Stars and aurora are drawn.
// Alpha of the result: how much of a pixel is replaced, scene.fx leaves its grading off there.
// gMix: share of each photograph. gParams: x amount, z stars, w aurora. gTexel: x, y size of a pixel, z time in seconds, w share of the
// old sky that stays on top (rain, snow, smoke and lamps in front of a black sky). gSunset: saturation
static const float SKY_DEPTH = 0.9999995;

// The texture is stored as BGRA. In this order x is the finest noise and w the smoothest
float4 noise(float x, float y, float z) { return txNoise3D.SampleLevel(samLinearSimple, float3(x, z, y), 0).zyxw; }

// Photographs cover -3 to 90 degrees of elevation. Colours are stored as (value / 1.5) ^ (1 / 3), alpha is the share of clouds
float4 photo(Texture2D tx, float2 uv) {
  float4 v = tx.SampleLevel(samLinearSimple, uv, 0);
  return float4(v.rgb * v.rgb * v.rgb * 1.5, v.a);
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
  float up = dot(dir, gUp.xyz), h = max(up, 0);
  float2 level = float2(dot(dir, gToWorldX.xyz), dot(dir, gToWorldZ.xyz));
  float2 sun = float2(dot(gSun.xyz, gToWorldX.xyz), dot(gSun.xyz, gToWorldZ.xyz));
  float az = atan2(level.x, level.y);
  // Skies of dusk turn with the sun, so their glow is where it went down. gTurn: x side, y turn at night, both by chance
  float turn = (az - atan2(sun.x, sun.y)) / 6.2831853 * gTurn.x, free = az / 6.2831853 * gTurn.x + gTurn.y;
  float v = clamp((90 - degrees(asin(clamp(up, -1, 1)))) / 93, 0.0005, 0.9995);
  float4 mixed = 0;
  [branch] if (gMix.x > 0.003) mixed += photo(txDuskGold, float2(turn + 0.596, v)) * gMix.x;
  [branch] if (gMix.y > 0.003) mixed += photo(txDuskRose, float2(turn + 0.605, v)) * gMix.y;
  [branch] if (gMix.z > 0.003) mixed += photo(txNightClear, float2(free, v)) * gMix.z;
  [branch] if (gMix.w > 0.003) mixed += photo(txNightClouds, float2(free, v)) * gMix.w;
  float3 sky = mixed.rgb;
  float alpha = saturate(mixed.a);

  [branch]
  if (gParams.z > 0.01)
    sky += (1 - alpha) * (stars(az, h, 170, 0.982, 100) * 0.45 + stars(az, h, 80, 0.988, 169) * 0.9) * smoothstep(0.03, 0.3, h) * gParams.z * 0.6 * float3(0.85, 0.93, 1.1);
  [branch]
  if (gParams.w > 0.01) {
    float3 a = (aurora(az, h, 0, 0.10, 0.42) * 0.22 + aurora(az, h, 0.37, 0.30, 0.36) * 0.13) * gParams.w;
    sky += a * (1 - 0.8 * alpha);
  }
  // A shooting star every now and then
  [branch]
  if (gParams.z > 0.3) {
    float turnOf = floor(gTexel.z / 41), since = gTexel.z - turnOf * 41 - 40 * hash(turnOf.xx, 1.3);
    if (since > 0 && since < 0.9) {
      float2 from = float2(hash(turnOf.xx, 2.1) * 6.2832 - 3.1416, 0.35 + 0.4 * hash(turnOf.xx, 3.7)), to = float2(hash(turnOf.xx, 4.9) - 0.5, -0.32) * 0.9;
      float2 q = float2(az, asin(min(h, 1))) - from;
      float along = dot(q, to) / dot(to, to), head = since / 0.7;
      float2 side = (q - to * along) * float2(sqrt(max(1 - h * h, 0.01)), 1);
      sky += float3(0.85, 0.95, 1.1) * (exp(-dot(side, side) * 9e5) * smoothstep(head - 0.45, head, along) * (along < head ? 1 : 0) * saturate(along * 8) * saturate((0.9 - since) * 5) * (1 - alpha) * 0.7);
    }
  }
  float3 c = max(sky, 1e-5);
  c = max(lerp(dot(c, float3(0.2126, 0.7152, 0.0722)), c, gSunset), 1e-5);
  // Banding shows on such dark and smooth colours
  c *= 1 + (frac(52.9829189 * frac(dot(pin.PosH.xy, float2(0.06711056, 0.00583715)))) - 0.5) * 0.035;
  c = 0.18 * pow(c / 0.18, 1 / 0.61) / gScale;
  float amount = gParams.x * cover;
  return float4(max(input + (c - old * (1 - gTexel.w)) * amount, 0), amount);
}
