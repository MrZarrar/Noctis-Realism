// The cabin, seen from inside. Everything here is cheap: light of the windows comes ready from cabin_light.fx, shade in seams and light
// bounced by displays from bounce.fx.
// gCabin: x shape and shade, y light of the windows, z film on the windscreen, w 1 in a cabin. gCabS, gCabU, gCabL: axes of the car in view
// space (side, up, look), w: position of the camera in the car. gAmbient: colour of the ambient light, w: side of the passenger

float3 __nr_inCar(float3 v) { return float3(dot(v, gCabS.xyz), dot(v, gCabU.xyz), dot(v, gCabL.xyz)); }

// Normals are in half resolution. Takes those of the four closest texels that lie on the same thing
float3 __nr_cabinNormal(float2 uv, float z) {
  float2 texel = gTexel.xy * 2, at = uv / texel - 0.5, f = frac(at);
  float2 first = (floor(at) + 0.5) * texel;
  float3 sum = 0;
  [unroll]
  for (int i = 0; i < 4; ++i) {
    float2 o = float2(i & 1, i >> 1);
    float4 s = txSurface.SampleLevel(samPointClamp, first + o * texel, 0);
    float2 w = lerp(1 - f, f, o);
    sum += s.rgb * (s.a < 0 ? w.x * w.y * exp(-abs(s.a + z) * 40) + 1e-5 : 0);
  }
  return sum / max(length(sum), 1e-9);
}

// Light of a thin strip between two points. p and n in the space of the car
float __nr_strip(float3 p, float3 n, float3 a, float3 b) {
  float3 ab = b - a, v = a + ab * saturate(dot(p - a, ab) / dot(ab, ab)) - p;
  float d2 = dot(v, v);
  return saturate(dot(n, v) / sqrt(d2 + 1e-4) * 0.7 + 0.3) / (1 + d2 * 60 + d2 * d2 * 220); // a strip of light reaches half a metre, not the roof
}

float3 __nr_cabin(float3 c, float2 uv, float3 here, float z) {
  static const float3 WEIGHTS = float3(0.2126, 0.7152, 0.0722);
  float3 n = __nr_cabinNormal(uv, z);
  float4 around = lerp(float4(0, 0, 0, 1), txBounce.SampleLevel(samLinearClamp, uv, 0), gBudget.y); // a: 1 open, 0 deep in a seam
  float luma = dot(c, WEIGHTS);
  float plain = 1 - smoothstep(0.3, 1.2, luma);                // displays, mirrors and what the sun hits stay as they are

  // Grain of leather, stitches and carbon as they are in the textures, a bit clearer
  float3 near = 0;
  float uneven = 0;
  [unroll]
  for (int i = 0; i < 4; ++i) {
    float3 tap = max(txInput.SampleLevel(samLinearClamp, uv + float2(i & 1 ? 2 : -2, i & 2 ? 2 : -2) * gTexel.xy, 0).rgb, 0);
    near += tap;
    uneven = max(uneven, abs(dot(tap, WEIGHTS) * gScale - luma) / (luma + 0.002));
  }
  float fine = luma / (dot(near, WEIGHTS) * 0.25 * gScale + 1e-5);
  c *= lerp(1, clamp(fine, 0.8, 1.3), 0.4 * saturate(gCabin.x));

  // The game lights a cabin nearly evenly. Real light comes from the windows, so what faces them is brighter and the footwell is dark
  float3 average = txCabinLight.Load(int3(0, 0, 0)).rgb, x = txCabinLight.Load(int3(1, 0, 0)).rgb, y = txCabinLight.Load(int3(2, 0, 0)).rgb, l = txCabinLight.Load(int3(3, 0, 0)).rgb;
  float3 window = max(average + x * n.x + y * n.y + l * n.z, 0);
  // Eyes get used to coloured light, and a red sky does not paint black leather pink
  window = lerp(dot(window, WEIGHTS), window, 0.5);
  float height = dot(here, gUp.xyz), reach = smoothstep(-1.15, -0.25, height);
  float shape = clamp(dot(window, WEIGHTS) / max(dot(average, WEIGHTS), 1e-5), 0.55, 1.55) * lerp(0.6, 1.08, reach);
  c *= lerp(1, shape * lerp(0.25, 1, around.a), saturate(gCabin.x * 0.62) * plain);

  // What it is made of, guessed from the picture: fabric and grained leather are uneven and matt, carbon and piano black are dark, even and
  // glossy, metal is grey, bright and mirrors in its own colour
  near *= 0.25 * gScale;
  float even = 1 - smoothstep(0.2, 0.9, uneven), grey = 1 - smoothstep(0.08, 0.3, 1 - min(near.r, min(near.g, near.b)) / (max(near.r, max(near.g, near.b)) + 1e-5));
  float metal = even * grey * smoothstep(0.05, 0.2, dot(near, WEIGHTS)) * plain, lacquer = even * (1 - smoothstep(0.004, 0.03, luma));
  float shadow = txCabinShadow.SampleLevel(samLinearClamp, uv, 0).r;
  window *= lerp(1, shadow, saturate(gCabin.x));
  c *= lerp(1, lerp(0.72, 1, shadow), saturate(gCabin.x) * plain);
  float3 own = 0.035 + 0.45 * c / (c + 0.03);
  float open = reach * lerp(0.3, 1, around.a);
  float3 view = here / max(length(here), 1e-5), mirrored = reflect(view, n);
  float3 gloss = lerp(1, near / (dot(near, WEIGHTS) + 1e-5), metal * 0.8) * max(average + 1.5 * (x * mirrored.x + y * mirrored.y + l * mirrored.z), 0);
  float flat_ = pow(1 - saturate(-dot(view, n)), 5);
  c += (own * window + gloss * (0.012 + 0.02 * lacquer + 0.22 * metal + (0.13 + 0.09 * lacquer) * flat_)) * (gCabin.y * open);
  c += around.rgb * own * (0.8 * gCabin.x);

  // Ambient light: strips below the edge of the dashboard and in both doors, lamps in the footwells
  [branch]
  if (dot(gAmbient.rgb, 1) > 0.0001) {
    float3 p = __nr_inCar(here), m = __nr_inCar(n);
    float s = gAmbient.w;
    p.x *= s; m.x *= s;                                         // x now goes from the driver to the passenger
    p += float3(gCabS.w, gCabU.w, gCabL.w);                     // from the eyes of the driver, also when the head moves
    // gFit: both doors, dashboard and floor of this car, measured
    float left = gFit.x, right = gFit.y, dash = gFit.z, floor_ = gFit.w;
    float light = __nr_strip(p, m, float3(left, -0.40, dash), float3(right, -0.40, dash)) + 0.8 * __nr_strip(p, m, float3(left + 0.03, -0.42, -0.2), float3(left + 0.03, -0.36, dash - 0.1))
      + 0.8 * __nr_strip(p, m, float3(right - 0.03, -0.42, -0.2), float3(right - 0.03, -0.36, dash - 0.1)) + 1.3 * __nr_strip(p, m, float3(left + 0.3, floor_, dash), float3(left + 0.7, floor_, dash))
      + 1.3 * __nr_strip(p, m, float3(right - 0.6, floor_, dash), float3(right - 0.25, floor_, dash));
    c += gAmbient.rgb * (2.8 * light * lerp(0.35, 1, around.a) * smoothstep(0.25, -0.25, height)) * (0.2 + own + 0.4 * flat_) * plain;
  }
  return c;
}

// Dust and what wipers leave behind: arcs around two pivots. Only seen where a lamp or the sun shines through
float __nr_film(float3 dir) {
  float3 d = __nr_inCar(dir);
  float2 p = d.xy / max(d.z, 0.25) * 0.8;
  float film = 0;
  [unroll]
  for (int i = 0; i < 2; ++i) {
    float2 q = p - float2(i ? 0.55 : -0.25, -0.42);
    float r = length(q);
    float arcs = txNoise3D.SampleLevel(samLinearSimple, float3(r * 5.3, 0.31 + 0.4 * i, atan2(q.y, q.x) * 0.22), 0).z;
    film += smoothstep(0.52, 0.8, arcs) * smoothstep(0.75, 0.6, r);
  }
  float dust = txNoise3D.SampleLevel(samLinearSimple, float3(p.x * 2.1, 0.83, p.y * 2.1), 0).x * txNoise3D.SampleLevel(samLinearSimple, float3(p.x * 9, 0.13, p.y * 9), 0).z;
  return (film * 0.7 + dust * 1.1) * smoothstep(0.1, 0.4, d.z);
}
