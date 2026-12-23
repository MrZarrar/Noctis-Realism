// Volumetric clouds, raymarched into a panorama of the upper hemisphere. A narrow slice of it is computed each frame, which allows
// for a lot more steps than a direct effect could have. Result: rgb is light coming from clouds, w is opacity.
// Mirrored by tools/preview_clouds.py. Noise volume is original, made by tools/make_cloud_noise.py.
// X of panorama is azimuth, Y is square root of elevation: more detail close to horizon.

#define PI 3.14159265
#define BOTTOM 1100.
#define TOP 3300.
#define EARTH 6.36e6
#define SIGMA 0.034
#define STEPS 144

float remap(float x, float a, float b) {
  return saturate((x - a) / max(b - a, 1e-4));
}

float4 noise(float3 p) {
  return txNoise3D.SampleLevel(samLinearSimple, p, 0);
}

float density(float3 p, bool detail) {
  float h = (p.y - BOTTOM + dot(p.xz, p.xz) / (2 * EARTH)) / (TOP - BOTTOM);
  if (h <= 0 || h >= 1) return 0;
  p.xz += gOffset.xy;
  float big = noise(float3(p.x / 38000, 0.37, p.z / 38000)).w;
  float mid = noise(float3(p.x / 9000, 0.71, p.z / 9000)).w;
  float amount = saturate(big * 0.55 + mid * 0.45 + gCover - 0.5 + (gCover - 0.5) * 0.5);
  if (amount < 0.02) return 0;
  float tall = 0.35 + 0.65 * remap(amount, 0.4, 0.9);
  float profile = saturate(h / 0.07) * saturate((tall - h) / (tall * 0.75));
  float shape = noise(p / float3(5200, 4200, 5200)).x;
  float d = remap(shape * profile, 1 - amount, 1 - amount + 0.55 * (1 - 0.4 * amount)) * saturate(amount * 4);
  if (detail && d > 0) {
    float e = noise(p / 1300 + gOffset.z).y * 0.62 + noise(p / 520 - gOffset.z).z * 0.38;
    d = remap(d, (1 - e) * 0.42 * (1 - d * 0.6), 1);
  }
  return d;
}

float hg(float c, float g) {
  return (1 - g * g) / (4 * PI * pow(1 + g * g - 2 * g * c, 1.5));
}

// Distance to a shell around Earth
float enter(float y, float height) {
  return EARTH * (-y + sqrt(y * y + 2 * height / EARTH));
}

// Sky at dusk: bright horizon under the sun fading to the other side, warm middle, blue above
float3 duskSky(float3 dir) {
  float up = dir.y;
  float2 flat2 = normalize(gSunDir.xz);
  float side = pow(saturate(dot(dir.xz, flat2) / sqrt(max(1 - up * up, 1e-4)) * 0.5 + 0.5), 1.6);
  float3 low = lerp(gDuskAway, gDuskLow, side);
  float3 mid = lerp(gDuskAway * 0.75, gDuskMid, 0.25 + 0.75 * side);
  float3 c = lerp(gDuskTop, mid, exp(-pow(up / 0.42, 1.3)));
  c = lerp(c, low, exp(-pow(up / 0.13, 1.2)));
  c *= 0.55 + 0.45 * saturate(up / 0.05); // dust above the ground
  return c + gDuskLow * (0.55 * pow(saturate(dot(dir, gSunDir)), 14));
}

// Thin streaks of ice clouds high above, a single flat layer
float4 cirrus(float3 dir) {
  float t = enter(max(dir.y, 0.02), 7600);
  float2 p = dir.xz * t + gOffset.xy * 0.6;
  float n = noise(float3(p.x / 30000, 0.13, p.y / 9000)).w * 0.6 + noise(float3(p.x / 9500, 0.57, p.y / 3100)).y * 0.28
    + noise(float3(p.x / 3300, 0.83, p.y / 1500)).z * 0.12;
  float alpha = pow(saturate((n - 0.6 + gCover * 0.16) / 0.26), 1.4) * 0.6 * exp(-t / 90000) * saturate(gCover * 4);
  return float4(gSunColor * (0.62 * (0.55 + 0.8 * pow(saturate(dot(dir, gSunDir)), 5))) + gAmbientTop, alpha);
}

void cover(inout float4 base, float3 color, float alpha) {
  base = float4(base.rgb * (1 - alpha) + color * alpha, base.w + alpha * (1 - base.w));
}

float4 main(PS_IN pin) {
  float elevation = pin.Tex.y * pin.Tex.y * PI / 2;
  float azimuth = (pin.Tex.x - 0.5) * 2 * PI;
  float3 dir = float3(sin(azimuth) * cos(elevation), sin(elevation), cos(azimuth) * cos(elevation));

  float y = max(dir.y, 0.012);
  float t0 = enter(y, BOTTOM);
  float dt = (min(enter(y, TOP), 60000) - t0) / STEPS;
  float jitter = 0.5 + 0.7 * (frac(52.9829189 * frac(dot(pin.PosH.xy, float2(0.06711056, 0.00583715)))) - 0.5);
  float cosSun = dot(dir, gSunDir);

  float transmittance = 1, weight = 0, distance = 0;
  float3 color = 0;
  [loop]
  for (int i = 0; i < STEPS; ++i) {
    float t = t0 + dt * (i + jitter);
    float3 p = dir * t;
    float d = density(p, true);
    if (d < 0.001) continue;

    // How much cloud is between here and the sun
    float depth = 0, s = 60;
    float3 q = p;
    [unroll]
    for (int j = 0; j < 6; ++j) {
      q += gSunDir * s;
      depth += density(q, false) * s;
      s *= 1.75;
    }
    depth *= SIGMA * gDusk.y;

    // Light scattered more than once, approximated with three octaves of the same formula
    float light = 0, a = 1, b = 1, g = 1;
    [unroll]
    for (int o = 0; o < 3; ++o) {
      light += a * exp(-depth * b) * (0.7 * hg(cosSun, 0.75 * g) + 0.3 * hg(cosSun, -0.25 * g));
      a *= 0.62;
      b *= 0.28;
      g *= 0.5;
    }
    light *= 4 * PI * 0.62 * (1 - 0.55 * exp(-d * 9));

    float h = saturate((p.y - BOTTOM) / (TOP - BOTTOM));
    float3 ambient = lerp(gAmbientBottom, gAmbientTop, pow(h, 0.6)) * (0.32 + 0.5 * h);
    float through = exp(-d * SIGMA * dt);
    float w = transmittance * (1 - through);
    color += w * (gSunColor * light + ambient);
    weight += w;
    distance += w * t;
    transmittance *= through;
    if (transmittance < 0.01) break;
  }

  float alpha = 1 - transmittance;
  color /= max(alpha, 1e-3);
  // Distant clouds sink into the sky
  alpha *= exp(-distance / max(weight, 1e-4) / 26000);

  // From back to front: dusk sky, city lights caught by haze above horizon, ice clouds, clouds
  float4 result = 0;
  if (gDusk.x > 0) cover(result, duskSky(dir), gDusk.x);
  cover(result, gGlow.rgb, gGlow.w * exp(-dir.y * 7));
  float4 high = cirrus(dir);
  cover(result, high.rgb, high.w);
  cover(result, color, alpha);
  return float4(result.rgb / max(result.w, 1e-4), result.w);
}
