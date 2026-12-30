#include "road.hlsl"
#include "cars.hlsl"
#include "sky.hlsl"
// Shader cache does not notice changes in included files, so change this line with any change of road.hlsl, cars.hlsl, sky.hlsl or cabin.hlsl: z9

// Noctis scene pass. Works on the linear HDR picture before Pure exposes and tonemaps it. Values are scaled by gScale first, which
// puts middle grey of the final picture near 0.18, and are scaled back at the end. Exposure and film curve stay with Pure.
// Tints are neutral in luminance. How much darker the world gets against the sky is a separate value, driven by the mood.

static const float3 LUMA = float3(0.2126, 0.7152, 0.0722);
static const float RESPONSE = 0.61;

// Upscales road sheen from 3/16 resolution, preferring texels at a similar distance. Edges come from the road mask, which
// is computed for each screen pixel, so nothing gets blocky and nothing leaks onto cars
// Most of it is spread wide: rough asphalt has no sharp mirror image, only a soft one
float3 sheenAt(float2 uv, float z) {
  float2 p = uv * gSheen.zw - 0.5;
  int2 base = (int2)floor(p);
  float2 f = p - base;
  float3 sum = 0;
  float weights = 0;
  [unroll]
  for (int i = 0; i < 4; ++i) {
    int2 o = int2(i & 1, i >> 1);
    float4 c = txSheen.Load(int3(clamp(base + o, 0, (int2)gSheen.zw - 1), 0));
    float w = (o.x ? f.x : 1 - f.x) * (o.y ? f.y : 1 - f.y) * (c.w > 0 ? (abs(c.w - z) < 0.1 * z + 0.3 ? 1 : 0.01) : 0);
    sum += c.rgb * w;
    weights += w;
  }
  float4 wide = txSheenWide.SampleLevel(samLinearClamp, uv, 0);
  return lerp(sum / max(weights, 1e-4), wide.rgb, 0.6);
}

float4 cells(float2 p, float layer) { return txNoise3D.SampleLevel(samLinearSimple, float3(p.x, layer, p.y), 0); }

// Grain, relief and stains of asphalt and concrete, fixed to the world, on any map. Fades where a pixel covers more than the detail.
// Returns brightness. n: which way the surface faces, world: position in metres, ground: 1 for roads, 0 for walls
float material(float3 world, float3 n, float ground, float z, float3 sun) {
  bool side = abs(n.x) > abs(n.z);
  float2 p = ground > 0.5 ? world.xz : float2(side ? world.z : world.x, world.y);
  float2 s = ground > 0.5 ? sun.xz : float2(side ? sun.z : sun.x, sun.y);
  float pixel = z * gView.y * gTexel.y * 2;
  float finest = 1 - smoothstep(0.0015, 0.007, pixel), fine = 1 - smoothstep(0.004, 0.02, pixel), coarse = 1 - smoothstep(0.02, 0.12, pixel);
  float result = 1;
  [branch]
  if (coarse > 0) {
    // Stones: height here compared to height a bit towards the sun gives light and shade
    float b = cells(p / 1.7, 0.47).z, b2 = cells((p + s * 0.03) / 1.7, 0.47).z;
    float relief = coarse * clamp((b - b2) * 0.8 + (b - 0.5) * 0.2, -0.12, 0.12);
    [branch] if (fine > 0) {
      float a = cells(p / 0.31, 0.21).z, a2 = cells((p + s * 0.006) / 0.31, 0.21).z;
      relief += fine * clamp(a - a2 + (a - 0.5) * 0.2, -0.16, 0.16);
    }
    result *= 1 + relief;
  }
  // Single stones close to the camera. Asphalt is stones with gaps, so the dark side is stronger
  [branch]
  if (finest > 0 && ground > 0.5) {
    float a = cells(p / 0.12, 0.63).x * 0.6 + cells(p / 0.21, 0.37).y * 0.4, b = cells((p + s * 0.004) / 0.12, 0.63).x * 0.6 + cells((p + s * 0.004) / 0.21, 0.37).y * 0.4;
    result *= 1 + finest * clamp((a - b) * 1.3 + (a - 0.52) * 0.75, -0.18, 0.12);
  }
  // Stains and repairs, and on walls streaks where rain runs down
  float large = cells(p / 13, 0.7).y * 0.6 + cells(p / 37, 0.1).x * 0.4;
  result *= 1 + (large - 0.5) * lerp(0.14, 0.18, ground);
  [branch]
  if (ground > 0.5) {
    // Repairs: darker areas with a sealed edge. Cracks: thin lines where a smooth noise crosses its middle, only in worn parts. Oil
    float patch_ = cells(p / 21, 0.33).w, seam = (patch_ - 0.665) * 21;
    result *= 1 - 0.07 * smoothstep(0, 0.12, seam) - 0.11 * coarse * exp(-seam * seam * 60);
    [branch] if (fine > 0) {
      float worn = smoothstep(0.52, 0.66, cells(p / 29, 0.87).y);
      float2 bent = p + (cells(p / 2.1, 0.4).xy - 0.5) * 0.7;
      float crack = min(abs(cells(bent / 11, 0.55).w - 0.5) * 11, abs(cells(bent / 6.3, 0.15).w - 0.47) * 6.3);
      result *= 1 - 0.22 * worn * fine * (1 - smoothstep(0.012, 0.04, crack));
    }
    result *= 1 - 0.12 * coarse * smoothstep(0.72, 0.86, cells(p / 3.7, 0.62).y) * smoothstep(0.5, 0.7, cells(p / 0.9, 0.12).z);
  } else {
    float streaks = cells(p / float2(2.9, 60), 0.33).z * 0.6 + cells(p / float2(11, 90), 0.9).y * 0.4;
    result *= 1 - 0.16 * smoothstep(0.5, 0.78, streaks) * (1 - smoothstep(0.05, 0.4, pixel));
    result = lerp(1, result, 0.6);
  }
  return result;
}

float3 toWorld(float3 v) { return float3(dot(v, gToWorldX.xyz), dot(v, gUp.xyz), dot(v, gToWorldZ.xyz)); }

// What a car mirrors of the sky at dusk and at night. The game only knows Pure's sky there
float3 skyTowards(float3 dir) {
  float3 world = toWorld(dir);
  return __nr_photos(float3(world.x, abs(world.y) + 0.02, world.z), toWorld(gSun.xyz), 2.5).rgb * smoothstep(0.02, 0.34, world.y);
}

// What is under a bridge, a roof or in a tunnel stays dry. The map shows the track from above, a place is covered when something lies three
// metres or more over it. Wires, masts and signs are too thin to count
float covered(float3 at) {
  float3 world = float3(dot(at, gToWorldX.xyz), dot(at, gUp.xyz), dot(at, gToWorldZ.xyz)) + gRoofAt.xyz;
  float4 p = mul(float4(world, 1), gRoof), q = mul(float4(world + float3(0, 3, 0), 1), gRoof);
  float2 uv = float2(p.x, -p.y) * 0.5 + 0.5;
  float r = 0;
  [unroll]
  for (int i = 0; i < 5; ++i) {
    float d = txRoof.SampleLevel(samLinearClamp, uv + float2(cos(i * 2.4), sin(i * 2.4)) * sqrt((i + 0.5) / 5) * gRoofAt.w, 0);
    r += smoothstep(0.75, 1.1, (d - p.z) / (q.z - p.z)) / 5;
  }
  float2 rim = saturate(min(uv, 1 - uv) * 30);
  return smoothstep(0.35, 0.8, r) * rim.x * rim.y;
}

float hash1(float2 p) { return frac(sin(dot(p, float2(127.1, 311.7))) * 43758.5453); }

// One layer of drops on paint, one in most cells. Dark on the side of the light, bright where light comes out again, like small lenses
float drops(float2 p, float size, float pixel) {
  float2 cell = floor(p / size), at = frac(p / size) - 0.5;
  float h = hash1(cell), r = lerp(0.12, 0.34, frac(h * 7.3));
  at -= (float2(frac(h * 13.1), frac(h * 29.7)) - 0.5) * (0.9 - 2 * r);
  float d = length(at) / r;
  return h > 0.3 && d < 1 ? (at.y / r * -0.9 + 0.35 * smoothstep(0.55, 0, length(at / r - float2(-0.3, 0.35)))) * (1 - d * d) * saturate(1.6 - pixel / (size * 0.3)) : 0;
}

float hash2(float2 p) { return frac(sin(dot(p, float2(127.1, 311.7))) * 43758.5453); }

#include "cabin.hlsl"

float4 main(PS_IN pin) {
  float4 input = txInput.SampleLevel(samPointClamp, pin.Tex, 0);
  float3 c = max(input.rgb, 0);
  float painted = saturate(input.a * gPaint); // share of sky.fx in this pixel, it has its final colours already
  float depth = txDepth.SampleLevel(samPointClamp, pin.Tex, 0);
  float z = depth >= SKY_DEPTH ? 1e6 : gView.z / (gUp.w - depth * gView.w);
  float outside = smoothstep(gWet.z * 0.7, gWet.z * 1.15, z);
  float sky = depth >= SKY_DEPTH ? 1 : 0;
  // Edges of leaves and poles are part sky, but their depth is that of the leaf. Lifted like land they turn into white outlines
  float rim = 0;
  [branch]
  if (sky == 0 && z > 4) {
    float bright = 0, count = 0;
    [unroll]
    for (int q = 0; q < 8; ++q) {
      float2 at = pin.Tex + float2(cos(q * 0.7854), sin(q * 0.7854)) * (q & 1 ? 1.5 : 2.5) * gTexel.xy;
      float open = txDepth.SampleLevel(samPointClamp, at, 0) >= SKY_DEPTH ? 1 : 0;
      bright += dot(max(txInput.SampleLevel(samPointClamp, at, 0).rgb, 0), LUMA) * open;
      count += open;
    }
    if (count > 0) rim = smoothstep(0.08, 0.45, dot(c, LUMA) / (bright / count + 1e-6));
    sky = rim;
  }

  // Where one thing ends in front of another or two walls meet, the game puts reflections that belong to neither: dotted lines along barriers.
  // There the picture is smoothed along the edge, never across it. Single bright dots go anywhere
  float crease = 0;
  [branch]
  if (outside > 0 && z < 55) {
    float flat_ = 0, most = 0;
    [unroll]
    for (int d = 0; d < 2; ++d) {
      float2 o = (d ? float2(1, 0) : float2(0, 1)) * gTexel.xy;
      flat_ = max(flat_, abs(z / __nr_viewZ(pin.Tex + o, gView, gUp) + z / __nr_viewZ(pin.Tex - o, gView, gUp) - 2));
      most = max(most, max(dot(max(txInput.SampleLevel(samPointClamp, pin.Tex + o, 0).rgb, 0), LUMA), dot(max(txInput.SampleLevel(samPointClamp, pin.Tex - o, 0).rgb, 0), LUMA)));
    }
    crease = smoothstep(0.0004, 0.0012, flat_) * (1 - smoothstep(25, 55, z)); // a far road is never quite flat
    [branch]
    if (flat_ > 0.0007 && gBudget.z > 0) {
      float2 slope = 0;
      [unroll]
      for (int e = 0; e < 8; ++e) {
        float2 o = float2(cos(e * 0.7854), sin(e * 0.7854));
        slope += o * log2(dot(max(txInput.SampleLevel(samLinearClamp, pin.Tex + o * 2.5 * gTexel.xy, 0).rgb, 0), LUMA) * gScale + 0.002);
      }
      float steep = length(slope);
      float2 along = float2(-slope.y, slope.x) / max(steep, 1e-4) * gTexel.xy;
      float3 line_ = c;
      [unroll]
      for (int m = 1; m <= 3; ++m) line_ += max(txInput.SampleLevel(samLinearClamp, pin.Tex + along * m * 1.7, 0).rgb, 0) + max(txInput.SampleLevel(samLinearClamp, pin.Tex - along * m * 1.7, 0).rgb, 0);
      c = lerp(c, line_ / 7, 0.9 * smoothstep(0.6, 1.6, steep) * outside * gBudget.z);
    }
    c *= lerp(1, min(1, (most * 1.08 + 1e-5) / (dot(c, LUMA) + 1e-5)), outside);
  }

  // Speed, seen from the cockpit: the world streaks away from where the car is heading, most at the edges of the view. The cabin stays
  // sharp. gSpeed: x strength, yz the point the car drives towards
  [branch]
  if (gSpeed.x > 0.001 && outside > 0) {
    float2 from = pin.Tex - gSpeed.yz;
    float reach = gSpeed.x * 0.05 * smoothstep(0.1, 0.65, length(from * float2(gView.x / gView.y, 1)));
    [branch] if (reach > 0.0001) {
      float3 sum = c;
      float n = 1;
      // Fade out alternating taps before skipping them. Keep the mean
      // displacement at half reach and retain the depth test at both costs.
      [unroll]
      for (int s_ = 1; s_ <= 7; ++s_) {
        float weight = (s_ & 1) ? gBudget.x : 1;
        [branch] if (weight > 0) {
          float t = (s_ & 1) ? s_ / 7.0 : lerp(s_ / 6.0, s_ / 7.0, gBudget.x);
          float2 at = pin.Tex - from * (reach * t);
          float here_ = __nr_viewZ(at, gView, gUp) > gWet.z ? weight : 0;
          sum += max(txInput.SampleLevel(samLinearClamp, at, 0).rgb, 0) * here_;
          n += here_;
        }
      }
      c = lerp(c, sum / n, outside);
    }
  }

  float road = 0, mirrored = 0, tracks = 0, roofed = 0;
  float4 car = 0;
  float3 here = __nr_viewDir(pin.Tex, gView) * z;
  float4 surface = z < 600 ? txSurface.SampleLevel(samLinearClamp, pin.Tex, 0) : 0;
  surface.rgb = surface.a > 0 ? normalize(surface.rgb + 1e-5) : 0;
  float bends = length(fwidth(surface.rgb));
  [branch]
  if (outside > 0 && z < 130 && max(gCarCount, gTrailCount) > 0) {
    // Point sampling keeps car identity and height intact. At silhouettes
    // try the neighbouring half texel on this pixel's side of the edge.
    float2 uv = pin.Tex;
    float dz = abs(txSurface.SampleLevel(samPointClamp, uv, 0).a - z);
    float tolerance = 0.065 + 0.012 * z + 0.001 * z * z;
    [branch] if (dz > tolerance) {
      uv += (frac(pin.PosH.xy * 0.5) - 0.5) * 4 * gTexel.xy;
      dz = abs(txSurface.SampleLevel(samPointClamp, uv, 0).a - z);
    }
    if (dz <= tolerance) car = txCarMask.SampleLevel(samPointClamp, uv, 0);
    tracks = saturate(-car.w);
    car.w = max(car.w, 0);
  }
  [branch]
  if (gRoofAt.w > 0 && surface.a > 0 && outside > 0 && z < 220 && (gTurn.z > 0.01 || max(gWet.x, gSnow.x) > 0.01 && dot(surface.rgb, gUp.xyz) > 0.5)) roofed = covered(here + surface.rgb * 0.6);

  // Snow stays on what faces up, first in patches. There is no wet road where it lies
  float white_ = 0, drift = 0;
  [branch]
  if (gSnow.x > 0.01 && surface.a > 0 && outside > 0 && z < 550) {
    float2 at = float2(dot(here, gToWorldX.xyz) + gToWorldX.w, dot(here, gToWorldZ.xyz) + gToWorldZ.w);
    drift = cells(at / 17, 0.25).w * 0.6 + cells(at / 2.3, 0.71).y * 0.4;
    white_ = smoothstep(0.62 - 0.7 * gSnow.x, 0.80 - 0.7 * gSnow.x, drift) * smoothstep(0.55, 0.85, dot(surface.rgb, gUp.xyz)) * outside * lerp(1, 0.5, car.x);
    white_ = saturate(white_ * gSnow.y) * (1 - roofed);
  }
  [branch]
  if (outside > 0 && z < 280) {
    float3 pos = __nr_viewDir(pin.Tex, gView) * z;
    // Half resolution, so it has to be about the same thing as this pixel. Far away one of its rows covers many metres
    road = txRoad.SampleLevel(samLinearClamp, pin.Tex, 0).r * saturate(1.5 - abs(surface.a - z) / (0.1 + 0.05 * z + 0.0025 * z * z));
    // What is around a pixel has a vote. Level blades of grass do not sparkle, edges of the road are smooth, and thin outlines of lane
    // markings in the middle of a road belong to it
    [branch]
    if (gWet.x > 0) {
      float around = txWetSoft.SampleLevel(samLinearClamp, pin.Tex, 0).a;
      road = max(road, smoothstep(0.78, 0.92, around)) * smoothstep(0.42, 0.8, around);
      // Far away one pixel covers metres, and single ones decide by chance
      road = lerp(road, smoothstep(0.3, 0.75, around), smoothstep(30, 70, z));
      // Edges of ledges and barriers are no road, outlines of lane markings are in the middle of one
      road *= 1 - crease * (1 - smoothstep(0.8, 0.95, around));
    }
    road *= 1 - car.x;
    tracks *= step(0.01, road);
    white_ *= 1 - 0.75 * tracks;
    road *= 1 - 0.95 * white_;
    [branch]
    if (road > 0.01) {
      // Grain of the asphalt breaks soft reflections up. They fade towards the camera, where the view gets too steep to mirror anything
      float grain = pow(clamp(dot(c, LUMA) * gScale / exp2(txBase.SampleLevel(samLinearClamp, pin.Tex, 0)), 0.2, 3), 0.8);
      if (gWet.x > 0) grain = lerp(1, clamp(grain, 0.5, 1.6), 0.35);
      if (gSheen.x > 0) c += sheenAt(pin.Tex, z) * (road * gSheen.x * smoothstep(3.5, 11, z) * (0.45 + 0.55 * grain));

      // Wet asphalt. Water darkens the stone and mirrors the world by Fresnel: hardly anything straight down, nearly all of it far
      // ahead. Puddles are smooth, the damp surface between them stretches lights towards the camera. A share of the clear image stays
      // everywhere, otherwise reflections jump between blurry and sharp while driving. Their shapes are fixed to the ground
      [branch]
      if (gWet.x > 0) {
        float2 world = float2(dot(pos, gToWorldX.xyz) + gToWorldX.w, dot(pos, gToWorldZ.xyz) + gToWorldZ.w);
        float shape = txNoise3D.SampleLevel(samLinearSimple, float3(world.x / 46, 0.3, world.y / 46), 0).w * 0.66
          + txNoise3D.SampleLevel(samLinearSimple, float3(world.x / 9, 0.6, world.y / 9), 0).x * 0.25
          + txNoise3D.SampleLevel(samLinearSimple, float3(world.x / 2.3, 0.1, world.y / 2.3), 0).y * 0.09;
        float level = lerp(0.769, 0.500, saturate(gWet.x));
        // Puddles smaller than a pixel turn into dashes, further out there is an even film of water
        float puddle = lerp(smoothstep(level - 0.09, level + 0.12, shape), 0.6 * saturate(gWet.x * 1.4), smoothstep(28, 70, z));
        float damp = saturate(gWet.x * 1.6) * lerp(0.75, 1, smoothstep(level - 0.2, level, shape));
        // Tyres push the water away, and a drying road dries there first
        damp *= 1 - 0.55 * tracks;
        puddle *= 1 - 0.6 * tracks;
        // Cars carry some water into a tunnel
        damp *= 1 - 0.88 * roofed;
        puddle *= 1 - roofed;

        float4 sharp = txWet.SampleLevel(samLinearClamp, pin.Tex, 0);
        // Same streak length at five taps. Transfer odd weights to their
        // neighbours so the premultiplied sum still integrates to one.
        float4 soft = 0;
        [unroll]
        for (int k = -4; k <= 4; ++k) {
          float w = 5 - abs(k);
          if (k & 1) w *= gBudget.x;
          else w += (1 - gBudget.x) * min(w, 4);
          [branch] if (w > 0) soft += txWetSoft.SampleLevel(samLinearClamp, pin.Tex + float2(0, k * 0.0085), 0) * (w / 25.);
        }
        float3 streak = soft.rgb / max(soft.a, 1e-3);
        float3 mirror = lerp(streak, sharp.a > 0.02 ? sharp.rgb / sharp.a : streak, lerp(lerp(0.3, 0.6, smoothstep(12, 60, z)), 1, puddle) * lerp(0.25, 1, smoothstep(5, 14, z)) * (1 - 0.85 * smoothstep(35, 90, z)));
        float facing = saturate(-dot(normalize(pos), gUp.xyz));
        float fresnel = 0.03 + 0.97 * pow(1 - facing, 4.4);
        float amount = saturate(road * fresnel * max(puddle, damp * 0.75 * (0.5 + 0.5 * grain)) * gWet.y * saturate(soft.a * 20));
        c *= lerp(1, 0.48, road * max(puddle * 0.9, saturate(gWet.x * 1.6) * 0.8 * (1 - 0.8 * roofed)) * saturate(gWet.y));
        c = lerp(c, mirror, amount);
        mirrored = amount;
      }
    }
  }

  // Drops on cars are one or two pixels wide and as bright as the sky, a cloud of hard white dots. Real ones glisten: they are allowed to be
  // a bit brighter than the paint around them. Lamps are coloured or far brighter and stay
  [branch]
  if (car.x > 0.01 && gWet.x > 0.03 && z < 60) {
    float own = dot(c, LUMA) + 1e-7, level = 0, wide = clamp(16 / z, 1.6, 7);
    [unroll]
    for (int w = 0; w < 12; ++w)
      level += log2(dot(max(txInput.SampleLevel(samLinearClamp, pin.Tex + float2(cos(w * 2.4), sin(w * 2.4)) * sqrt((w + 0.7) / 12) * wide * gTexel.xy, 0).rgb, 0), LUMA) + 1e-7) / 12;
    // Only what is brighter than its surroundings gets calmer. Dark gaps, spokes and grilles stay dark, or a car looks like clay
    float over = own / exp2(level), pure_ = 1 - min(c.r, min(c.g, c.b)) / (max(c.r, max(c.g, c.b)) + 1e-7);
    float drops = car.x * saturate(gWet.x * 4) * 0.8 * (1 - 0.7 * crease) * saturate(1.4 - bends * 3) * (1 - smoothstep(0.45, 0.75, pure_)) * (1 - smoothstep(4, 9, own * gScale));
    // Single glaring pixels along edges of a wet car: lamps mirrored in a rim thinner than a pixel, a dotted outline
    drops = max(drops, car.x * saturate(gWet.x * 4) * (1 - smoothstep(0.6, 0.85, pure_)) * smoothstep(5, 12, over));
    c *= pow(clamp(over, 1, 20), -0.5 * drops);
  }

  // Pure's gamma and film curve compress the scene by about this power on the way to the screen. Everything below works on values with
  // that already applied, so a colour or a stop here means the same on the screen, and goes back at the end
  c *= gScale;

  float film = 0;
  [branch]
  if (gCabin.w > 0) {
    if (outside < 1) c = lerp(__nr_cabin(c, pin.Tex, here, z), c, outside);
    if (outside > 0 && gCabin.z > 0) film = __nr_film(normalize(here)) * gCabin.z * outside;
  }

  // Materials: see above. Only on what is flat, grey and no car, so paint, signs, glass, trees and grass are left alone
  float facingUp = dot(surface.rgb, gUp.xyz);
  [branch]
  if (surface.a > 0 && outside > 0 && z < 160 && gMaterial.x > 0) {
    float colour = 1 - min(c.r, min(c.g, c.b)) / (max(c.r, max(c.g, c.b)) + 1e-6);
    float wall = 1 - smoothstep(0.12, 0.3, abs(facingUp));
    float amount = max(road, wall) * saturate(1 - bends * 6) * (1 - car.x) * (1 - smoothstep(0.3, 0.55, colour)) * (1 - smoothstep(2, 4, dot(c, LUMA)))
      * outside * (1 - smoothstep(90, 160, z));
    [branch]
    if (amount > 0.01) {
      float3 world = float3(dot(here, gToWorldX.xyz) + gToWorldX.w, dot(here, gUp.xyz) + gMaterial.y, dot(here, gToWorldZ.xyz) + gToWorldZ.w);
      float3 n = float3(dot(surface.rgb, gToWorldX.xyz), facingUp, dot(surface.rgb, gToWorldZ.xyz));
      float3 sun = float3(dot(gSun.xyz, gToWorldX.xyz), dot(gSun.xyz, gUp.xyz), dot(gSun.xyz, gToWorldZ.xyz));
      // At night headlights come from where the camera is, flat over the road
      if (sun.y < 0) sun = -normalize(float3(dot(here, gToWorldX.xyz), 0, dot(here, gToWorldZ.xyz)));
      c *= lerp(1, material(world, n, road > wall ? 1 : 0, z, sun), amount * gMaterial.x * lerp(1, 0.45, saturate(gWet.x * 1.3)) * (1 - 0.5 * saturate(gCamera.x)));
    }
  }

  // Dry aggregate scatters sunlight. Compress the broad grazing sheen
  // on neutral paving while leaving paint stripes and sunlit grit distinct.
  [branch] if (road > 0.01 && gBudget.w > 0 && gWet.x == 0) {
    float value = dot(c, LUMA), localMean = exp2(txBase.SampleLevel(samLinearClamp, pin.Tex, 0));
    float stone = 1 - smoothstep(1.32, 2.1, value / max(localMean, 0.001));
    float grazing = 1 - saturate(-dot(normalize(here), gUp.xyz));
    c *= 1 - 0.21 * road * gBudget.w * stone * grazing * grazing * smoothstep(0.035, 0.26, value);
  }

  // Lane markings have glass beads in them that send headlights back
  [branch]
  if (road > 0.3 && gLook.z > 0.01 && z < 75) {
    float line_ = smoothstep(1.35, 2.2, dot(c, LUMA) / exp2(txBase.SampleLevel(samLinearClamp, pin.Tex, 0))) * (1 - smoothstep(0.35, 0.6, 1 - min(c.r, min(c.g, c.b)) / (max(c.r, max(c.g, c.b)) + 1e-6) - 0.3));
    float cone = smoothstep(0.55, 0.12, abs(here.x) / z) * smoothstep(4, 11, z) * smoothstep(75, 30, z);
    c *= 1 + 0.55 * saturate(gLook.z * 2.8) * line_ * cone * road * (1 - mirrored);
  }

  // Cars stand on the ground: they take the light of the sky from it. Traffic seems to float without this
  c *= 1 - saturate(gMaterial.z * (1 + 0.30 * gBudget.w)) * car.y * (1 - car.x) * smoothstep(0.7, 0.95, facingUp);

  // Light bounced by what is around. How much of it a surface gives back is guessed from how bright it is among its surroundings, so
  // tyres and grilles stay black
  if (surface.a > 0) {
    float3 bounced = txBounce.SampleLevel(samLinearClamp, pin.Tex, 0).rgb;
    float around = exp2(txBase.SampleLevel(samLinearClamp, pin.Tex, 0));
    float3 own = c / (c + 0.8 * around + 0.012);
    c += bounced * own * 0.6 * gMaterial.w * outside * (1 - 0.5 * car.x * (1 - saturate(gWet.x * 2.5)));
  }

  // Its brightness comes from the light around it, the stone below hardly shows
  [branch]
  if (white_ > 0.01) {
    float around = exp2(txBase.SampleLevel(samLinearClamp, pin.Tex, 0)), own = dot(c, LUMA);
    white_ *= 1 - smoothstep(2, 5, own);
    float3 snow = max(max(around * 2.4, own * 1.5) * lerp(1, 0.75 + 0.5 * drift, 0.7), 0.016) * float3(0.94, 0.98, 1.06);
    c = lerp(c, snow, white_);
  }

  // Share the reflected ray and the smooth-panel test across the car layers.
  [branch] if (car.x > 0.01 && surface.a > 0) {
    float3 view = normalize(here), m = reflect(view, surface.rgb);
    float up = dot(m, gUp.xyz), facing = saturate(-dot(view, surface.rgb));
    float edge = 1 - facing, f2 = edge * edge;
    float fresnel = 0.04 + 0.96 * f2 * f2 * edge;
    float panel = saturate(1.25 - bends * 7);
    bool wetCar = gWet.x > 0;
    // Use the existing height and normal to limit shine on tyres and estimate sloped upper glass.
    float glass = smoothstep(0.85, 1.15, car.w) * smoothstep(0.15, 0.4, facingUp) * (1 - smoothstep(0.7, 0.95, facingUp));
    fresnel *= 1 + 0.18 * glass * edge;
    float daylight = wetCar ? 0 : gBudget.w;
    float value = dot(c, LUMA);
    float darkNeutral = (1 - smoothstep(0.018, 0.10, value))
      * (1 - smoothstep(0.25, 0.68, (max(c.r, max(c.g, c.b)) - min(c.r, min(c.g, c.b))) / (value + 0.001)));
    float rubber = car.y * darkNeutral;
    float trim = darkNeutral * max(1 - panel, 1 - smoothstep(0.22, 0.56, car.w));
    float matte = saturate(max(rubber, trim) * daylight);
    float pane = glass * panel * (1 - smoothstep(0.14, 0.6, value));
    c *= 1 - car.x * daylight * (0.30 * pane + 0.17 * rubber + 0.09 * trim);
    float dryPanel = panel * smoothstep(0.18, 0.45, car.w);
    [branch] if (car.z > 0.01) {
      float shiny = dot(c, LUMA);
      float4 above = txAir.SampleLevel(samLinearClamp, float2(0.5 + m.x * 0.3, 0.1), 0), level = txAir.SampleLevel(samLinearClamp, float2(0.5 + m.x * 0.4, 0.42), 0);
      float4 below = txAir.SampleLevel(samLinearClamp, float2(pin.Tex.x, 0.85), 0);
      float3 high = above.rgb / max(above.a, 0.05), middle = level.rgb / max(level.a, 0.05);
      [branch] if (!wetCar) {
        float3 groundLight = below.rgb / max(below.a, 0.05);
        float3 env = lerp(groundLight * 0.35, middle * 0.68, smoothstep(-0.35, 0.08, up));
        env = lerp(env, high, smoothstep(0.03, 0.52, up));
        float body = smoothstep(0.20, 0.56, car.w);
        float mask = car.z * panel * body * (1 - matte) * (1 - smoothstep(0.8, 2.5, shiny));
        float3 basePaint = c * lerp(0.88, 1, smoothstep(0.25, 0.95, car.w));
        // A broad, paint-coloured lobe follows the panel normal. Limit
        // reflected energy relative to the base so black stays black.
        float facingSun = saturate(dot(surface.rgb, gSun.xyz));
        float3 diffuse = basePaint * (0.88 + 0.12 * facingSun) * (1 - 0.10 * pane);
        float3 soft = env * min(1, shiny * 2.5 / (dot(env, LUMA) + 1e-5));
        float3 oldBase = lerp(basePaint, env, min(0.48, fresnel * 0.72));
        float3 newBase = lerp(diffuse, soft, (0.03 + 0.18 * f2) * (1 - pane));
        c = lerp(c, lerp(oldBase, newBase, daylight), mask);
      } else {
        // Keep the original wet base underneath the water film.
        float3 around = lerp(middle * 1.25, high, smoothstep(0.03, 0.55, up));
        // Buildings and barriers along the horizon. They move over the panels while driving
        float2 flat_ = float2(dot(m, gToWorldX.xyz), dot(m, gToWorldZ.xyz)), at = float2(dot(here, gToWorldX.xyz) + gToWorldX.w, dot(here, gToWorldZ.xyz) + gToWorldZ.w);
        float2 seen = at + flat_ / max(length(flat_), 0.05) * 45;
        float blocks = cells(seen / 61, 0.45).z * 0.7 + cells(seen / 23, 0.15).y * 0.3;
        float skyline = 0.34 * smoothstep(0.42, 0.72, blocks);
        // Street lamps, at night: one every 26 metres, 8 metres above the road, so their mirror images slide over roofs and bonnets
        float2 lamp = (frac((at + flat_ * (8 / max(up, 0.1))) / 26) - 0.5) * 26;
        around += middle * (14 * saturate(gLook.z * 2.8) * exp(-dot(lamp, lamp) * 0.55) * smoothstep(0.12, 0.3, up));
        around = lerp(middle * 0.42, around, smoothstep(skyline - 0.05, skyline + 0.05, up));
        around = lerp(below.rgb / max(below.a, 0.05) * 0.42, around, smoothstep(-0.05, 0.03, up));
        // Grilles, wheels and what is behind glass are small and dark, body panels are smooth. Black paint still mirrors some of it
        float wetPanel = saturate(1.25 - bends * 5);
        float coat = (0.05 + 0.85 * pow(1 - facing, 4.5)) * wetPanel * lerp(0.35, 1, saturate(shiny / (0.06 * dot(around, LUMA) + 1e-4)));
        float amount = car.z * (1 - smoothstep(1.5, 4, shiny));     // lamps stay as they are
        float pure_ = 1 - min(c.r, min(c.g, c.b)) / (max(c.r, max(c.g, c.b)) + 1e-6);
        float3 paint_ = lerp(c, shiny, 0.12) * lerp(1, 0.62, smoothstep(0.8, 1, pure_));
        paint_ *= lerp(0.5, 1.2, pow(facing, 1.3)) * lerp(0.55, 1, smoothstep(0.1, 0.8, car.w));
        // Flakes under the coat pick up the colour of what they face
        paint_ += paint_ / (dot(paint_, LUMA) + 0.02) * dot(around, LUMA) * 0.10 * wetPanel * pow(facing, 2);
        c = lerp(c, lerp(paint_, around, coat), amount);
      }
    }

    // Cars mirror the sky of dusk and night, most of it at flat angles. It takes the place of the game's own sky there
    [branch]
    if (gPaint * gHaze.w > 0.01) {
      float3 mirror = 0.18 * pow(max(skyTowards(m), 1e-5) / 0.18, 1 / RESPONSE);
      float amount = (0.035 + 0.7 * pow(edge, 3.6)) * saturate(1.3 - bends * 9) * car.x * gHaze.w * (1 - smoothstep(1, 3, dot(c, LUMA)));
      if (!wetCar) amount *= smoothstep(0.18, 0.45, car.w);
      // Tyres, rims and grilles are darker than any paint
      amount *= lerp(0.12, 1, saturate(dot(c, LUMA) / (0.05 * dot(mirror, LUMA) + 1e-4) - 0.15));
      // A red sky makes black paint shine red, but does not turn it into red paint
      mirror = lerp(dot(mirror, LUMA), mirror, 0.6);
      c = c * (1 - 0.6 * saturate(amount)) + mirror * amount * 0.7;
    }

    // Dark paint is seen by what it mirrors: bright sky along edges and on what faces up. By day the game gives too little of it
    [branch]
    if (gCamera.x > 0) {
      float grazing = f2 * edge;
      float extra = wetCar ? 0.012 + 0.26 * grazing * grazing : 0.002 + 0.16 * grazing * grazing;
      float residual = wetCar ? 1 - 0.9 * gPaint * gHaze.w : 1 - saturate(gPaint * gHaze.w);
      float4 above = txAir.SampleLevel(samLinearClamp, float2(0.5 + m.x * 0.3, 0.12), 0);
      float3 sky_ = above.rgb / max(above.a, 0.05);
      // Mesh and openings are darker than black paint, there is nothing that could mirror
      sky_ *= lerp(0.08, 1, smoothstep(0.0015, 0.012, dot(c, LUMA) / (dot(sky_, LUMA) + 1e-5)));
      // Use a sharp sky ray over the broad base. For directions outside
      // the view, use the measured sky colour with a narrow horizon.
      [branch] if (daylight > 0 && up > 0 && dryPanel > 0) {
        float2 uv = float2(0.5, 0.5) + float2(m.x, -m.y) / (2 * gView.xy * max(m.z, 0.01));
        float2 rim = saturate(min(uv, 1 - uv) * 12);
        float3 reflected = sky_;
        [branch] if (m.z > 0.05 && rim.x * rim.y > 0 && txDepth.SampleLevel(samPointClamp, uv, 0) >= SKY_DEPTH) {
          float3 sampleSky = clamp(txInput.SampleLevel(samLinearClamp, uv, 0).rgb * gScale, 0, 2);
          reflected = lerp(sky_, sampleSky, rim.x * rim.y);
        }
        float coat = fresnel * smoothstep(0.025, 0.14, up) * (0.32 + 0.38 * car.z + 0.26 * pane);
        coat *= dryPanel * car.x * daylight * (1 - matte) * min(1, gCamera.x) * (1 - smoothstep(0.3, 1, value));
        coat *= smoothstep(0.0003, 0.006, value / (dot(reflected, LUMA) + 1e-4));
        c = lerp(c, lerp(dot(reflected, LUMA), reflected, 0.72), min(0.42, coat));
      }
      c += sky_ * ((1 - daylight) * extra * smoothstep(-0.05, 0.45, up) * car.x * (1 - 0.7 * car.z) * (wetCar ? saturate(1.3 - bends * 7) * smoothstep(0.1, 0.4, car.w) : dryPanel)
        * min(1, gCamera.x) * residual * (1 - 0.6 * saturate(gLook.z * 2.8)) * (1 - smoothstep(0.2, 0.9, dot(c, LUMA))));
    }

    // Screen lights slide across panels. Only wet cars retain the off-screen lamp grid.
    [branch] if (gLook.w > 0.01) {
      float3 shine = 0;
      float shown = 0;
      [branch]
      if (m.z > 0.05) {
        float2 to = float2(m.x / (m.z * gView.x) * 0.5 + 0.5, 0.5 - m.y / (m.z * gView.y) * 0.5), rim = saturate(min(to, 1 - to) * 9);
        shown = rim.x * rim.y * (all(to > 0 && to < 1) ? 1 : 0);
        [branch]
        if (shown > 0) {
          [unroll]
          for (int i = 0; i < 6; ++i) {
            float2 tap = to + float2(cos(i * 2.4), sin(i * 2.4)) * sqrt((i + 0.5) / 6) * 0.006 * float2(gView.y / gView.x, 1);
            float3 seen = max(txInput.SampleLevel(samLinearClamp, tap, 0).rgb, 0) * gScale;
            float bright = dot(seen, LUMA);
            shine += seen * (saturate(bright - 0.35) * min(1, 24 / (bright + 1e-4)) * smoothstep(9, 18, __nr_viewZ(tap, gView, gUp)) / 6);
          }
          shine *= shown;
        }
      }
      [branch] if (wetCar) {
        float4 level = txAir.SampleLevel(samLinearClamp, float2(0.5 + m.x * 0.4, 0.42), 0);
        float2 way = float2(dot(m, gToWorldX.xyz), dot(m, gToWorldZ.xyz)), at = float2(dot(here, gToWorldX.xyz) + gToWorldX.w, dot(here, gToWorldZ.xyz) + gToWorldZ.w);
        float2 lamp = (frac((at + way * (8 / max(up, 0.1))) / 26) - 0.5) * 26;
        shine += level.rgb / max(level.a, 0.05) * (12 * (1 - shown) * (1 - saturate(car.z) * (1 - saturate(gWet.x * 2))) * exp(-dot(lamp, lamp) * 0.5) * smoothstep(0.12, 0.3, up));
      }
      float coat = wetCar ? 0.045 + 0.9 * pow(edge, 4.5) : fresnel;
      c += shine * (coat * (1 + 1.2 * saturate(gWet.x * 2)) * gLook.w * car.x * (wetCar ? saturate(1.3 - bends * 7) * smoothstep(0.15, 0.45, car.w) : dryPanel) * (1 - smoothstep(1.5, 4, dot(c, LUMA))));
    }
  }

  // Rain lies on every car as a film of water: the paint under it gets darker, and the water mirrors the sky, lamps and road, most where
  // it is seen at a flat angle. Traffic has no rain effect of its own and looked dry without this
  float coated = saturate(gWet.x * 2.5) * car.x * (surface.a > 0 ? 1 : 0);
  [branch]
  if (coated > 0.01) {
    float3 view = normalize(here), m = reflect(view, surface.rgb);
    float up = dot(m, gUp.xyz), flat_ = pow(1 - saturate(-dot(view, surface.rgb)), 3);
    float4 above = txAir.SampleLevel(samLinearClamp, float2(0.5 + m.x * 0.35, 0.1), 0), level = txAir.SampleLevel(samLinearClamp, float2(0.5 + m.x * 0.4, 0.45), 0);
    float3 world = lerp(level.rgb / max(level.a, 0.05) * 0.5, above.rgb / max(above.a, 0.05), smoothstep(-0.1, 0.35, up));
    // What a mirror would show of the picture itself
    [branch]
    if (m.z > 0.05) {
      float2 to = float2(m.x / (m.z * gView.x) * 0.5 + 0.5, 0.5 - m.y / (m.z * gView.y) * 0.5), rim = saturate(min(to, 1 - to) * 6);
      world = lerp(world, min(max(txInput.SampleLevel(samLinearClamp, to, 0).rgb, 0) * gScale, 3), rim.x * rim.y * 0.7);
    }
    float body = saturate(1.35 - bends * 6) * smoothstep(0.1, 0.4, car.w) * (1 - smoothstep(1.2, 3, dot(c, LUMA)));
    c *= 1 - 0.18 * coated * body;
    // The game draws no drops on traffic. car.z is 1 there
    [branch]
    if (car.z > 0.7 && z < 22) {
      float3 on, n;
      __nr_carPlace(here, surface.rgb, on, n);
      float3 way = abs(n);
      float2 p = way.y > max(way.x, way.z) ? on.xz : way.x > way.z ? on.zy : on.xy;
      float pixel = z * gView.y * gTexel.y * 2, bead = drops(p, 0.034, pixel) + drops(p + 0.31, 0.019, pixel);
      c += bead * (0.5 * c + 0.16 * world) * coated * body;
      c = max(c, 0);
    }
    c += world * ((1 + 0.6 * step(0.7, car.z)) * (0.014 + 0.7 * flat_ * flat_ + 0.12 * flat_) * coated * body);
  }

  float3 dir = normalize(__nr_viewDir(pin.Tex, gView));
  // A full moon at dusk burns out to a white ball. Dimmed, its seas can be seen
  c *= lerp(1, gMoon.w, sky * smoothstep(0.0125, 0.009, length(dir - gMoon.xyz))
    * smoothstep(1.3, 3, dot(c, LUMA) / exp2(txBase.SampleLevel(samLinearClamp, pin.Tex, 0))));

  // Paint under lamps and headlights carries a layer of white shine: measured on a yellow car, about 30% of its light at night has no
  // paint colour in it and turns it beige, while in the sun it is pure yellow. The layer is taken off, nothing gets boosted. Greys and
  // pale colours have far more of all three channels and are left alone, greens too
  float peak = max(c.r, max(c.g, c.b)) + 1e-7;
  float white = min(c.r, min(c.g, c.b));
  // Under orange tunnel lamps every wall lacks blue, so a surface is compared with the average colour of the whole view, where
  // each part counts the same however bright it is. Lamps are left out
  float3 light = txWhite.Load(int3(0, 0, 0)).rgb;
  float neutral = min(light.r, min(light.g, light.b));
  float paint = gLand.y * (1 - smoothstep(0.2, 0.75, white / peak / max(neutral, 0.05))) * (1 - smoothstep(1.5, 4, peak))
    * saturate((peak - c.g) / peak * 8) * outside * (1 - sky);
  // Tail lights shining on asphalt look just like red paint. A road never is, so flat ground is left alone
  paint *= 1 - road;
  c -= white * paint;
  paint *= smoothstep(0.03, 0.09, white / peak); // below has to act only where there was shine to remove

  // Air: distance fades into the light around it, which separates near from far
  float height = max(dot(dir, gUp.xyz), 0);
  float4 air = txAir.SampleLevel(samLinearClamp, pin.Tex, 0);
  // One coloured lamp at night does not colour all of the air
  air.rgb = lerp(air.rgb, dot(air.rgb, LUMA), saturate(gLook.z * 2) * (1 - 0.7 * gPaint));
  float haze = gAir.x * (1 - exp(-z * gAir.y)) * lerp(1, exp(-height * 9), sky) * outside;
  haze *= smoothstep(6.0, 22.0, z);
  // Under a painted sky the distance fades into its colour instead, further down: average light is grey and made hills grey blocks
  c = lerp(c, air.rgb / max(air.a, 0.05) * gAir.z, haze * saturate(air.a * 8) * (1 - gPaint * gHaze.w));

  // Glow around lamps: a tight halo and a wide one, which turns warmer the way film and wet air do it. Only a trace of it in the cabin
  float3 narrowGlow = txGlow.SampleLevel(samLinearClamp, pin.Tex, 0).rgb;
  float3 wideGlow = txGlowWide.SampleLevel(samLinearClamp, pin.Tex, 0).rgb;
  float3 halo = narrowGlow + wideGlow * float3(0.6, 0.5, 0.43);
  // Without a limit the middle of a halo is as bright as the screen can be, and lamps turn into flat discs
  halo *= gAir.w * lerp(0.12, 1, outside) * (1 + 1.3 * film);
  c += halo / (1 + 1.6 * dot(halo, LUMA));

  // Rays of a low sun between buildings
  [branch] if (gSky2.w > 0.001) {
    c += txRays.SampleLevel(samLinearClamp, pin.Tex, 0).rgb * (gSky2.w * lerp(0.15, 1, outside) * lerp(0.55 * (1 - 0.7 * car.x), 0.35, sky));
  }

  // Not where many lamps glow together: there stars run into each other
  [branch] if (gCamera.w >= 0.06 && gBudget.x > 0) {
    float crowd = dot(wideGlow, LUMA) / 0.22;
    c += txStar.SampleLevel(samLinearClamp, pin.Tex, 0).rgb * (gCamera.w * gBudget.x * lerp(0.25, 1, outside) / (1 + crowd * crowd));
  }

  // Film halation: light of lamps goes through the film, comes back from behind it and leaves a red edge
  c += narrowGlow * float3(1, 0.26, 0.07) * (gFilm.x * gAir.w * lerp(0.12, 1, outside));

  // Mist that lies on the ground in drifting patches. Lamps light it, near the camera and up on buildings there is none
  [branch]
  if (gMist.x > 0.001 && outside > 0) {
    float rise = dot(here, gUp.xyz), way = length(here);
    float cut = min(1, 260 / way);                              // for the sky, which has no distance
    rise *= cut; way *= cut;
    float top = gMist.y;                                        // height of the layer in metres
    float low = exp(-gMist.z / top), high = exp(-max(gMist.z + rise, 0) / top);
    float through = abs(rise) < 0.02 ? low * way : way * top * abs(low - high) / abs(rise);
    // Rays that go up leave the layer soon: the patch that counts is the one they leave it in
    cut *= rise > 0 ? min(1, 1.6 * top / rise) : 1;
    float2 at = float2(dot(here, gToWorldX.xyz) * cut + gToWorldX.w, dot(here, gToWorldZ.xyz) * cut + gToWorldZ.w);
    float patches = txNoise3D.SampleLevel(samLinearSimple, float3(at.x / 138 + gMist.w, 0.4 + gMist.w * 0.3, at.y / 138), 0).z * 0.65
      + txNoise3D.SampleLevel(samLinearSimple, float3(at.x / 46 - gMist.w * 2, 0.8, at.y / 46 + gMist.w), 0).y * 0.35;
    // Far away patches are too small to be seen one by one, they would turn into lines along the horizon
    patches = lerp(0.5, patches, saturate(1.3 - way * (rise > 0 ? min(1, 1.6 * top / rise) : 1) / 40));
    float amount = (1 - exp(-gMist.x * through * smoothstep(0.3, 0.75, patches))) * outside;
    float mistStart = lerp(9.0, 2.0, saturate(gWet.x * 3));
    amount *= smoothstep(mistStart, mistStart + 15.0, way);
    float3 glowing = air.rgb / max(air.a, 0.05) * 1.15 + wideGlow * (gAir.w * 2.5);
    c = lerp(c, glowing, amount * saturate(air.a * 8) * 0.85);
  }

  // Spray behind cars. It glows in tail lights and headlights
  [branch]
  if (gSnow.z > 0.01 && outside > 0) {
    float spray = txSpray.SampleLevel(samLinearClamp, pin.Tex, 0).r * outside;
    float3 lit = air.rgb / max(air.a, 0.05) * 1.25 + wideGlow * (gAir.w * 5) + narrowGlow * gAir.w * 1.5;
    c = lerp(c, lit, spray * saturate(air.a * 8) * 0.8);
  }

  c = c / 0.18 + 1e-7;
  peak = max(c.r, max(c.g, c.b));
  // Compressing each channel on its own turns yellow paint beige and red paint pink. Most of the real ratio between channels is kept,
  // with the brightest channel as the anchor, so nothing gets brighter than it was
  c = 0.18 * lerp(pow(c, RESPONSE), c / peak * pow(peak, RESPONSE), lerp(max(gLand.w, paint), 0.15, sky)) * gWhite.rgb;
  // White balance: orange street light leaves white lines, concrete and paint some colour of their own. Brightness stays
  // Only amber light is corrected. Under a red or pink sky the same correction would turn the cabin green
  float3 balance = pow(max(light, 0.12), -gLand.z * smoothstep(0.03, 0.22, (light.g - light.b) / max(light.r, 0.05)));
  c *= lerp(balance * (dot(light, LUMA) / dot(light * balance, LUMA)), 1, painted);
  float luma = dot(c, LUMA);

  // Local contrast: gives asphalt, concrete and clouds their depth back. Limited on both sides, so there are no outlines. A night sky
  // is nearly black between clouds, many stops below them: every faint cloud would turn into a flat shape with a hard edge
  float base = (txBase.SampleLevel(samLinearClamp, pin.Tex, 0) - log2(0.18)) * RESPONSE + log2(0.18);
  float detail = log2(luma) - base;
  // A camera adds its own contrast below, twice would make asphalt look like snow and dirt
  c *= exp2(gTone.y * (1 - 0.65 * saturate(gCamera.x)) * detail / (1 + abs(detail)) * lerp(lerp(0.3, 1, outside), 1.6 * saturate(luma / 0.06), sky) * (1 - painted));

  // Mood: the world gets darker against the sky, and clouds get dark cores with glowing edges. gLand.x and gSky.x are in stops
  luma = max(dot(c, LUMA), 1e-6);
  float cloud = luma;
  // At night only what is dark gets lifted, roads under lamps are bright enough
  float stops = lerp(gLand.x * outside * lerp(1, 1 - smoothstep(0.03, 0.3, luma), saturate(gLook.z * 2.8) * step(0, gLand.x)), gSky.x, sky);
  // Close under street lamps everything is near the top of the film curve, where paint turns into one flat colour. It needs room
  // Lamps themselves stay bright
  stops -= 1.5 * saturate(gLook.z * 2.8) * smoothstep(0, 1, log2(max(luma, 1e-4) / 0.035) / 4.6) * (1 - smoothstep(1.4, 3.5, luma)) * outside * (1 - sky);
  stops *= 1 - painted;
  c *= exp2(stops);
  luma *= exp2(stops);
  float contrast = lerp(lerp(1 + (gTone.x - 1) * 0.4, gTone.x, outside), gSky.y, sky);
  // Contrast stops darkening the ground a bit above black, or black cars and wet asphalt lose all shape
  // At night it does not brighten what lamps light up either: that turned paint and concrete into one flat colour
  c *= pow(clamp(luma, lerp(lerp(0.1, 0.04, saturate(gLook.z * 2.8)), 0.002, sky), lerp(1.5, 0.2, saturate(gLook.z * 2.8) * (1 - sky))) / lerp(0.18, 0.3, sky), (contrast - 1) * (1 - painted));

  c = lerp(c, gHaze.rgb, haze * gPaint * gHaze.w * (1 - sky));
  // The ground takes on some of the colour of such a sky, otherwise the sky looks pasted in
  float3 skyTint = gHaze.rgb / max(dot(gHaze.rgb, LUMA), 1e-5);
  c = lerp(c, dot(c, LUMA) * skyTint, 0.16 * gPaint * gHaze.w * outside * (1 - sky) * (0.4 + 0.6 * saturate(facingUp)) * (1 - smoothstep(0.1, 0.6, dot(c, LUMA))));

  // Snow in front of a lit sky gets the glow of what is around it, otherwise it turns into black specks
  // Light of the city: an amber band above the horizon, violet sky over it. Clouds catch more of it, distant buildings stand in it
  float catches = lerp(1, 0.45 + 1.5 * sqrt(saturate(max(cloud, 0.7 * exp2(base)) / 0.03)), sky);
  float reach = lerp(1 - exp(-z / 900), 1, sky) * outside;
  c += (gCityLow.rgb * exp(-height * 7) + gCityHigh.rgb * exp(-height * 1.3)) * (catches * reach * (1 - painted) * (1 - 0.8 * gPaint * gHaze.w));

  // Lit rooms in distant buildings that have none: only high up on dark walls, one window per room, and now and then somebody goes to bed
  [branch]
  if (gCity.x > 0.01 && z > 70 && z < 560 && surface.a > 0 && abs(facingUp) < 0.15) {
    float up = dot(here, gUp.xyz);
    float3 n = toWorld(surface.rgb);
    float2 at = float2(dot(here, gToWorldX.xyz) + gToWorldX.w, dot(here, gToWorldZ.xyz) + gToWorldZ.w);
    float2 p = float2(dot(at, normalize(float2(-n.z, n.x) + 1e-4)) / 3.3, (up + gMaterial.y) / 3.1), room_ = floor(p), inRoom = abs(frac(p) - 0.5);
    float block_ = hash2(floor(at / 61)), h = hash2(room_ + block_ * 71), pixel = z * gView.y * gTexel.y * 2 / 3.1;
    float on = step(0.80 - 0.12 * block_, frac(h + floor(gFilm.w / (90 + 200 * h)) * 0.37));
    float pane = lerp(smoothstep(0.36, 0.30, inRoom.x) * smoothstep(0.30, 0.24, inRoom.y), 0.38, saturate(pixel * 2 - 0.5));
    float dark = 1 - smoothstep(0.02, 0.06, max(dot(c, LUMA), 0.6 * exp2(base)));
    [branch] if (dark * on * pane > 0 && up > 4 && bends < 0.15) {
      // Only on walls: places two and five metres away have to lie on the same plane, which rules out trees, fences and masts
      float wall = 1;
      [unroll]
      for (int e2 = 0; e2 < 12; ++e2) {
        int e = e2 % 6;
        float2 way = float2(e < 4 ? (e & 1 ? 1 : -1) : 0, e < 4 ? (e & 2 ? 0.6 : -0.6) : (e & 1 ? 1.2 : -1.2)) * ((e2 < 6 ? 2 : 4.6) / z);
        float2 to = pin.Tex + way / gView.xy * 0.5;
        float there = __nr_viewZ(to, gView, gUp);
        wall *= smoothstep(0.5 + 0.004 * z, 0.2 + 0.001 * z, abs(dot(surface.rgb, __nr_viewDir(to, gView) * there - here)));
      }
      float3 colour = lerp(float3(1, 0.62, 0.28), float3(0.75, 0.88, 1), step(0.72, frac(h * 13.7)));
      c += colour * (on * pane * dark * gCity.x * (0.10 + 0.25 * frac(h * 7.3)) * wall * smoothstep(6, 11, up + 2) * smoothstep(70, 130, z) * saturate(1.2 - bends * 8) * (1 - smoothstep(420, 560, z)));
    }
  }
  // Neon signs breathe a bit, and some have a loose contact
  [branch]
  if (gCity.y > 0.01 && sky == 0 && z > 12 && dot(c, LUMA) > 0.35 && car.x < 0.1) {
    float bright = dot(c, LUMA), pure_ = 1 - min(c.r, min(c.g, c.b)) / max(c.r, max(c.g, c.b));
    float sign_ = smoothstep(0.35, 0.8, bright) * smoothstep(0.45, 0.75, pure_) * outside * (1 - sky);
    [branch] if (sign_ > 0) {
      float2 at = floor(float2(dot(here, gToWorldX.xyz) + gToWorldX.w, dot(here, gToWorldZ.xyz) + gToWorldZ.w) / 9);
      float h = hash2(at), beat = 0.5 + 0.5 * sin(gFilm.w * (0.5 + 1.3 * h) + h * 40);
      float loose = h > 0.9 ? step(0.12, frac(sin(floor(gFilm.w * 9) * 12.9 + h * 70) * 437.5)) : 1;
      c *= 1 - gCity.y * sign_ * (0.22 * beat + 0.35 * (1 - loose));
    }
  }

  // Lightning
  c *= 1 + gTurn.z * (1 - 0.92 * roofed) * lerp(1.6, 2.6, saturate(facingUp)) * outside * (1 - sky) * float3(0.85, 0.92, 1.1);

  // Rainbow, while the sun comes out and the air is still full of drops. 42 degrees around the point opposite of the sun, a second one is
  // fainter and the other way round
  [branch]
  if (gSnow.w > 0.001) {
    float away = degrees(acos(clamp(-dot(dir, gSun.xyz), -1, 1)));
    float3 bow = exp(-pow((away.xxx - float3(42.2, 41.2, 40.2)) / 0.75, 2)) + 0.35 * exp(-pow((away.xxx - float3(50.6, 52, 53.4)) / 1.1, 2));
    c += (bow * float3(1, 0.85, 1.1) + 0.12 * smoothstep(41, 36, away)) * (gSnow.w * smoothstep(40, 260, z) * outside * smoothstep(-0.02, 0.06, dot(dir, gUp.xyz) + 0.04));
  }

  // Light spread around the sun. It is drawn as a plain disc otherwise, a white ball. Walls and trees in front get a trace of it
  [branch] if (gSun.w > 0.001) {
    float sunAngle = acos(clamp(dot(dir, gSun.xyz), -1, 1));
    float3 sunTint = lerp(float3(1, 0.93, 0.8), float3(1, 0.68, 0.34), gSunset);
    c += (2.2 * exp(-sunAngle * 45) + 0.5 * exp(-sunAngle * 11) + 0.16 * exp(-sunAngle * 3.2)) * gSun.w * lerp(0.12 * (1 - 0.7 * car.x), 1, sky) * outside * sunTint * (1 + 0.7 * film);
    // By day it is the haze on the glass that is lit, towards the sun
    c += film * 0.018 * exp(-sunAngle * 2.2) * gSun.w * sunTint;
  }

  // Colours of the sky: rose and gold low down and towards the sun, violet overhead, pink on lit sides of clouds and mauve in their
  // shade, the way thin high cloud and haze scatter light at the best hours. Brightness stays as it was, so clouds keep all their detail.
  // Haze in front of the city and wet roads take the same colours, otherwise the sky looks pasted in
  [branch] if (gSkyLow.w > 0.001) {
    float dream = gSkyLow.w * max(sky, max(haze * 0.7, mirrored * 0.75 * saturate(1.3 - 2 * dot(c, LUMA)))) * outside * (1 - painted);
    float lit = smoothstep(-1.3, 1.1, detail);
    float3 hue = lerp(gSkyLow.rgb, gSkyHigh.rgb, smoothstep(0.02, 0.5, abs(dot(dir, gUp.xyz))));
    hue *= lerp(gSkyShade.rgb, gSkyLit.rgb, lerp(0.5, lit, sky)) * lerp(float3(0.95, 0.97, 1.12), float3(1.12, 0.98, 0.86), saturate(dot(dir, gSun.xyz) * 0.5 + 0.5));
    // By day the blue of the sky stays and is only tinted, at night there is hardly any colour to keep
    float3 tinted = lerp(dot(c, LUMA), c, gSkyHigh.w * sky) * hue;
    c = lerp(c, tinted * dot(c, LUMA) / max(dot(tinted, LUMA), 1e-6), saturate(dream));
  }

  // Foliage: game greens are far too emerald, real leaves reflect plenty of red. Bright greens such as lamps are left alone
  luma = dot(c, LUMA);
  float green = saturate((c.g - max(c.r, c.b)) / c.g * 3.2 - 0.08) * gLook.x * saturate(1.6 - luma);
  // Leaves let sunlight through: against the sun they glow yellow green
  float leaf = saturate((c.g - max(c.r, c.b)) / c.g * 4) * (1 - sky) * outside * (1 - road) * (1 - car.x);
  c += c * float3(1.25, 1.35, 0.25) * (leaf * gSky2.w * 0.9 * pow(saturate(dot(dir, gSun.xyz)), 5) + leaf * gCity.z * 0.35 * saturate(facingUp + 0.3));
  c.r = lerp(c.r, c.g * 0.93, green * 0.62);
  // Once the sun is low, trees are dark shapes in front of the sky with little colour of their own
  c = lerp(c, lerp(c, dot(c, LUMA), 0.45) * 0.5, leaf * gCity.w);
  c.g *= 1 - 0.07 * green;
  c.b *= 1 - 0.12 * green;

  // Cool shade, warm light. Spread over about seven stops, so there is no visible border between the two
  // Strong colours such as paint keep their own shade: a cool tint turned red cars into wine red
  luma = dot(c, LUMA);
  float strong = smoothstep(0.35, 0.8, 1 - min(c.r, min(c.g, c.b)) / max(c.r, max(c.g, c.b))) * (1 - sky);
  c *= lerp(lerp(gLow.rgb, gHigh.rgb, smoothstep(-4.2, 3, log2(luma / 0.18))), 1, max(0.6 * sky, 0.85 * strong));

  // Shade is lit by blue sky, but eyes adapt to that. Without this roads turn lavender under an orange sky
  luma = dot(c, LUMA);
  float blue = saturate((c.b - min(c.r, c.g)) / c.b * 4) * (1 - smoothstep(0.15, 0.6, luma)) * (1 - sky);
  c = lerp(c, luma * float3(1.02, 1, 0.985), gLook.y * blue);

  // Night vision: colours fade in what is barely lit, lamps and lit surfaces keep theirs
  c = lerp(c, luma * float3(0.965, 1.0, 1.07), gLook.z * saturate(1 - luma / 0.02) * (1 - painted));

  // Colour. What is already vivid gets less of it, so brake lights and paint do not turn neon
  luma = dot(c, LUMA);
  peak = max(c.r, max(c.g, c.b));
  float vivid = 1 - min(c.r, min(c.g, c.b)) / peak;
  c = max(lerp(luma, c, 1 + (lerp(gTone.z, gSky.z, sky) - 1) * (1 - 0.6 * vivid) * (1 - painted)), 1e-6);
  // Plants stay out of that: olive with more colour is lime. Yellow lines and signs have clearly more red than green
  float plant = smoothstep(0.88, 1, c.g / max(c.r, 1e-6)) * smoothstep(0.25, 0.5, 1 - c.b / max(c.g, 1e-6)) * smoothstep(0, 0.12, 1 - c.b / max(c.r, 1e-6))
    * saturate(1.6 - dot(c, LUMA)) * (1 - sky) * outside * (1 - road) * (1 - car.x) * saturate(gLook.x * 1.5);
  c = lerp(c, dot(c, LUMA) * float3(0.98, 1.01, 0.96), plant * 0.42);

  // Screens show pure blue far more vivid than any car paint is
  peak = max(c.r, max(c.g, c.b));
  float neon = smoothstep(0.55, 1, 1 - min(c.r, min(c.g, c.b)) / peak) * saturate((c.b - max(c.r, c.g)) / peak * 2) * outside * (1 - sky);
  c = lerp(c, peak * float3(0.14, 0.2, 0.62), 0.5 * neon);

  // Some light for the cabin
  c *= gTone.w < 0 ? exp2(gTone.w * (1 - outside)) : 1 + gTone.w * (1 - outside) * 0.012 / (0.012 + luma);

  // Highlights: film shoulder. Sunlit concrete, clouds and paint in headlights keep texture and colour in place of burning out to white,
  // and white stays comfortable in a dark room. Only real light sources get a white core
  peak = max(c.r, max(c.g, c.b));
  float room = gSky.w - gSheen.y;
  float soft = peak > gSheen.y ? gSky.w - room * exp((gSheen.y - peak) / room) : peak;
  // The sun has to stay far brighter than clouds: as bright as them it is a white ball, and glare of the game does not see it
  soft = lerp(soft, max(soft, min(peak, 4.5)), sky * smoothstep(3, 12, peak));
  c *= lerp(1, soft / peak, gHigh.w);
  c = lerp(c, max(c.r, max(c.g, c.b)), 0.35 * smoothstep(5, 50, peak));

  // Camera. Eyes even out bright and dark, a camera does not: shade goes to black, lamps and sunlit concrete burn out, colours get stronger.
  // What counts as the middle follows how bright it is around, so a dark road is not all black
  [branch]
  if (gCamera.x > 0) {
    float around = 0.18 * pow(max(txWhite.Load(int3(0, 0, 0)).a, 1e-5) / 0.18, RESPONSE);
    float middle = lerp(gCamera.y, clamp(around * 1.7, 0.034, gCamera.y * 1.8), 0.75);
    float strength = gCamera.x * lerp(0.5, 1, outside);
    luma = max(dot(c, LUMA), 1e-6);
    float x = log2(luma / middle), harder = (gCamera.z - 1) * strength;
    // Black is reached softly. Nothing gets more than one and a half stops brighter
    float dark = lerp(0.7, 1.15, saturate(gLook.z * 2.8)) * (1 - lerp(0.65, 0.3, coated) * car.x) * lerp(0.35, 1, outside) * lerp(1, 0.4, sky);
    float y = x > 0 ? min(x * (1 + harder), x + lerp(1.5, 0.35, max(road, (1 - sky) * smoothstep(250, 700, z)))) : x * (1 + harder * dark);
    // Keep the dusk and rain exposure. Dry panels rely on directional light.
    float nightCar = saturate(gLook.z * 2.8);
    float shadeBand = smoothstep(-1.2, -3.8, x) * smoothstep(-9, -5.5, x);
    float dryLift = lerp(0.46, 0.38, nightCar) * shadeBand * gSunset;
    float wetLift = 0.75 * (1 - 0.65 * coated) * shadeBand
      + 0.8 * nightCar * smoothstep(-0.8, -3, x) * smoothstep(-12, -7, x);
    y += strength * car.x * lerp(dryLift, wetLift, coated);
    // The same for the cabin, less of it
    y += 0.6 * strength * (1 - outside) * smoothstep(-0.8, -3, x) * smoothstep(-9, -5, x);
    // Clouds of the night are nearly black over a city
    y -= 0.9 * strength * painted * saturate(gLook.z * 2.8);
    // Asphalt is far darker than the game draws it, and grey
    float asphalt = strength * road * (1 - mirrored) * (1 - smoothstep(0.25, 0.6, 1 - min(c.r, min(c.g, c.b)) / max(c.r, max(c.g, c.b))));
    y -= 0.55 * asphalt;
    c = lerp(c, luma * float3(1.02, 1, 0.97), 0.55 * asphalt);
    c *= exp2(y - x);
    luma = dot(c, LUMA);
    c = max(lerp(luma, c, 1 + 0.26 * strength * (1 - gBudget.w * car.x) * lerp(0.45, 1, saturate(gLook.z * 2.8)) * (1 - 1.3 * painted) * smoothstep(0.05, 0.4, neutral)), 1e-6);
    float3 gold = lerp(float3(1.055, 1, 0.846), float3(1.025, 1, 0.93), saturate(gLook.z * 2.8));
    // Under one coloured kind of lamp everything has that colour already, more of it is neon
    c *= lerp(1, gold / dot(gold, LUMA), strength * smoothstep(0.05, 0.4, neutral) * smoothstep(-1.5, 2.5, log2(luma / 0.18)));

    // A low sun mirrors itself between the lenses: a few faint spots on the other side of the picture
    [branch]
    if (gSun.w > 0.01 && gSun.z > 0.1) {
      float2 at = float2(gSun.x / (gSun.z * gView.x), -gSun.y / (gSun.z * gView.y));
      float seen = txWhite.Load(int3(1, 0, 0)).r;
      [branch]
      if (seen > 0) {
        float2 here_ = (pin.Tex * 2 - 1) * float2(gView.x / gView.y, 1), from = at * float2(gView.x / gView.y, 1);
        float a = length(here_ + from * 0.42), b = length(here_ + from * 0.75), d = length(here_ + from * 0.2);
        c += (float3(0.05, 0.10, 0.62) * smoothstep(0.085, 0.02, a) + float3(0.30, 0.10, 0.42) * smoothstep(0.05, 0.015, b) + float3(0.10, 0.30, 0.25) * smoothstep(0.035, 0.01, d))
          * (0.11 * seen * strength * saturate(gSun.w));
      }
    }
  }

  // Fine grain, most of it in the middle tones, and lenses are a bit darker in the corners
  float grain_ = frac(sin(dot(floor(pin.PosH.xy), float2(12.9898, 78.233)) + gFilm.z * 61.7) * 43758.5453) + frac(sin(dot(floor(pin.PosH.xy), float2(39.346, 11.135)) + gFilm.z * 83.1) * 24634.6345) - 1;
  float2 corner = pin.Tex * 2 - 1;
  c *= (1 + grain_ * gFilm.y / (1 + 6 * dot(c, LUMA))) * (1 - 0.13 * saturate(gFilm.x) * smoothstep(0.5, 2, dot(corner, corner)));

  c = 0.18 * pow(c / 0.18, 1 / RESPONSE);
  return float4(c / gScale, 1);
}
