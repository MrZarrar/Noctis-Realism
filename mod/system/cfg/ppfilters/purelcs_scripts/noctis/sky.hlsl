// Sky of dusk and night, the same one for the main view, mirrors and what cars reflect. Four photographs of real skies, public domain (CC0)
// from Poly Haven, prepared by tools/make_skies.py. Stars, aurora and light around the moon are drawn. Directions are in world space, y up.
// gMix: share of each photograph: gold and rose dusk, clear and cloudy night. gTurn: x side, y turn at night, both by chance, z lightning,
// w its direction. gDrift: x, y wind, z light of the moon, w how much clouds change. gTintLow, gTintHigh: mood of the evening. gSky2: x stars, y aurora, z time

// The texture is stored as BGRA. In this order x is the finest noise and w the smoothest
float4 __nr_noise(float x, float y, float z) { return txNoise3D.SampleLevel(samLinearSimple, float3(x, z, y), 0).zyxw; }

// Photographs cover -3 to 90 degrees of elevation. Colours are stored as (value / 1.5) ^ (1 / 3), alpha is the share of clouds
float4 __nr_photo(Texture2D tx, float2 uv, float mip) {
  float4 v = tx.SampleLevel(samLinearSimple, uv, mip);
  return float4(v.rgb * v.rgb * v.rgb * 1.5, v.a);
}

// Clouds are never the same for long. They get pushed around by slow swirls, large ones and small ones, that travel with the wind and change
// themselves. xy: push, z: where clouds gather, w: where they are thick
float4 __nr_life(float3 dir) {
  float h = max(dir.y, 0);
  // The first one is for shapes. The second changes little between neighbours: a push that differs too much smears a photograph
  float2 q = dir.xz / (h + 0.22), g = dir.xz / (h + 0.7);
  float t = gSky2.z;
  float4 veil = __nr_noise(q.x * 0.045 + 0.7, q.y * 0.045 + 0.2, t * 0.0011);
  float dense = __nr_noise(q.x * 0.10, q.y * 0.10, t * 0.0026).y;
  float2 push = float2(__nr_noise(g.x * 0.08, g.y * 0.08, t * 0.0030).w, __nr_noise(g.y * 0.08 + 0.3, g.x * 0.08 + 0.6, t * 0.0030 + 0.5).w) - 0.5;
  push = push * 0.32 + (__nr_noise(g.x * 0.23 + 0.4, g.y * 0.23, t * 0.0055).wz - 0.5) * 0.028;
  return float4(push * (smoothstep(0.02, 0.3, h) * gDrift.w), smoothstep(0.36, 0.64, veil.w), smoothstep(0.32, 0.68, lerp(dense, veil.z, 0.5)));
}

float4 __nr_cloud(Texture2D tx, float2 uv, float mip, float thick) {
  float4 c = __nr_photo(tx, uv, mip);
  // Against its own soft version a cloud thins out into a veil or builds up
  [branch] if (mip < 1 && abs(thick - 1) > 0.04) c = max(lerp(__nr_photo(tx, uv, 5.5), c, thick), 0);
  return c;
}

float4 __nr_photos(float3 dir, float3 sun, float mip) {
  // Wind moves clouds the way a flat layer moves: overhead a lot, at the horizon not at all, so the glow of the sun stays in its place
  float h = max(dir.y, 0);
  dir = normalize(dir + float3(gDrift.x, 0, gDrift.y) * h);
  float4 life = __nr_life(dir);
  dir = normalize(dir + float3(life.x, 0, life.y));
  float thick = 1 + (life.w - 0.55) * 0.95 * smoothstep(0.03, 0.2, h) * min(gDrift.w, 1.4);
  // Two photographs share the sky in banks that form, travel and dissolve
  float4 mix_ = gMix;
  float2 both = float2(gMix.x + gMix.y, gMix.z + gMix.w), part = float2(gMix.y, gMix.w) / max(both, 1e-4);
  part = saturate(part + (life.z - part) * 3.6 * part * (1 - part) * min(gDrift.w, 1));
  mix_ = float4(both.x * (1 - part.x), both.x * part.x, both.y * (1 - part.y), both.y * part.y);
  float az = atan2(dir.x, dir.z), v = clamp((90 - degrees(asin(clamp(dir.y, -1, 1)))) / 93, 0.0005, 0.9995);
  // Skies of dusk turn with the sun, so their glow is where it went down
  float turn = (az - atan2(sun.x, sun.z)) / 6.2831853 * gTurn.x, free = az / 6.2831853 * gTurn.x + gTurn.y;
  float4 dusk = 0, night = 0;
  [branch] if (mix_.x > 0.003) dusk += __nr_cloud(txDuskGold, float2(turn + 0.596, v), mip, thick) * mix_.x;
  [branch] if (mix_.y > 0.003) dusk += __nr_cloud(txDuskRose, float2(turn + 0.605, v), mip, thick) * mix_.y;
  [branch] if (mix_.z > 0.003) night += __nr_cloud(txNightClear, float2(free, v), mip, thick) * mix_.z;
  [branch] if (mix_.w > 0.003) night += __nr_cloud(txNightClouds, float2(free, v), mip, thick) * mix_.w;
  // Alpha of a tint: how much of the photographed colour goes, for evenings of another colour
  dusk.rgb = lerp(dusk.rgb, dot(dusk.rgb, float3(0.2126, 0.7152, 0.0722)), lerp(gTintLow.a, gTintHigh.a, smoothstep(0.02, 0.45, h)));
  dusk.rgb *= lerp(gTintLow.rgb, gTintHigh.rgb, smoothstep(0.02, 0.45, h));
  return dusk + night;
}

float __nr_hash(float2 p, float k) { return frac(abs(sin(dot(p, float2(127.1, 311.7)) + k * 74.7)) * 4375.8545); }

float __nr_stars(float az, float h, float size, float rare, float sharp) {
  float2 u = float2(az, asin(min(h, 1))) * size;
  float2 cell = floor(u);
  float2 d = (u - cell - float2(__nr_hash(cell, 1), __nr_hash(cell, 2)) * 0.6 - 0.2) * float2(sqrt(max(1 - h * h, 0.01)), 1);
  float twinkle = 0.75 + 0.25 * sin(gSky2.z * (2 + 5 * __nr_hash(cell, 5)) + 40 * __nr_hash(cell, 6));
  return __nr_hash(cell, 3) > rare ? exp(-dot(d, d) * sharp) * (0.3 + 0.7 * __nr_hash(cell, 4)) * twinkle : 0;
}

float3 __nr_aurora(float az, float h, float off, float base, float height) {
  float t = gSky2.z;
  float turns = az / 6.2831853; // whole repeats around the horizon, so there is no seam behind
  float wave = (__nr_noise(turns + off, t * 0.0011, 0.2 + off).w - 0.5) * 0.62 + (__nr_noise(turns * 3 + off, t * 0.0022, 0.6).z - 0.5) * 0.10;
  float v = h - base - wave;
  float rays = 0.35 + 1.235 * pow(__nr_noise(turns * 16 + v * 0.55 + off, t * 0.004, 0.4).y, 1.5);
  rays *= 0.45 + 0.825 * __nr_noise(turns * 44 + v * 0.9 + off, t * 0.007, 0.8).z;
  float band = smoothstep(-0.012, 0.03, v) * exp(-max(v, 0) / height * 3.9) * smoothstep(0.35, 0.7, __nr_noise(turns * 2 + off * 2, t * 0.0009 + 0.5, 0.9).w);
  float3 colour = lerp(lerp(float3(0.16, 1, 0.42), float3(0.1, 0.8, 0.66), smoothstep(0.05, 0.22, v)), float3(0.75, 0.18, 0.75), smoothstep(0.1, 0.36, v));
  return colour * (band * rays);
}

// Brightness is the one of the screen, see RESPONSE in scene.fx. Alpha: share of clouds
float4 __nr_sky(float3 dir, float3 sun, float3 moon) {
  float4 mixed = __nr_photos(dir, sun, 0);
  float3 sky = mixed.rgb;
  float alpha = saturate(mixed.a), h = max(dir.y, 0), az = atan2(dir.x, dir.z);

  [branch]
  if (gSky2.x > 0.01)
    sky += (1 - alpha) * (__nr_stars(az, h, 170, 0.982, 100) * 0.45 + __nr_stars(az, h, 80, 0.988, 169) * 0.9) * smoothstep(0.03, 0.3, h) * gSky2.x * 0.6 * float3(0.85, 0.93, 1.1);
  [branch]
  if (gSky2.y > 0.01) {
    float3 a = (__nr_aurora(az, h, 0, 0.10, 0.42) * 0.22 + __nr_aurora(az, h, 0.37, 0.30, 0.36) * 0.13) * gSky2.y;
    sky += a * (1 - 0.8 * alpha);
  }
  // A shooting star every now and then
  [branch]
  if (gSky2.x > 0.3) {
    float turnOf = floor(gSky2.z / 41), since = gSky2.z - turnOf * 41 - 40 * __nr_hash(turnOf.xx, 1.3);
    if (since > 0 && since < 0.9) {
      float2 from = float2(__nr_hash(turnOf.xx, 2.1) * 6.2832 - 3.1416, 0.35 + 0.4 * __nr_hash(turnOf.xx, 3.7)), to = float2(__nr_hash(turnOf.xx, 4.9) - 0.5, -0.32) * 0.9;
      float2 q = float2(az, asin(min(h, 1))) - from;
      float along = dot(q, to) / dot(to, to), head = since / 0.7;
      float2 side = (q - to * along) * float2(sqrt(max(1 - h * h, 0.01)), 1);
      sky += float3(0.85, 0.95, 1.1) * (exp(-dot(side, side) * 9e5) * smoothstep(head - 0.45, head, along) * (along < head ? 1 : 0) * saturate(along * 8) * saturate((0.9 - since) * 5) * (1 - alpha) * 0.7);
    }
  }
  // The moon lights the air and clouds around it, and thin cloud draws a ring at 22 degrees
  [branch]
  if (gDrift.z > 0.001) {
    float angle = acos(clamp(dot(dir, moon), -1, 1));
    float ring = exp(-pow((angle - 0.384) * 42, 2)) * (0.25 + alpha) * 0.10;
    sky += float3(0.80, 0.90, 1.08) * (gDrift.z * ((0.20 * exp(-angle * 16) + 0.055 * exp(-angle * 4.5)) * (0.45 + 1.7 * alpha) + ring * 0.12));
  }
  // Lightning lights clouds from inside, most of it on one side
  sky += float3(0.72, 0.78, 1) * (gTurn.z * (0.05 + 0.6 * alpha * (0.4 + mixed.g * 6)) * lerp(0.22, 1, pow(saturate(dot(normalize(dir.xz + 1e-4), float2(sin(gTurn.w), cos(gTurn.w))) * 0.5 + 0.5), 4)));

  float3 c = max(sky, 1e-5);
  return float4(max(lerp(dot(c, float3(0.2126, 0.7152, 0.0722)), c, gSunset), 1e-5), alpha);
}
