#include "road.hlsl"
// Shader cache does not notice changes in included files, so change this line with any change of road.hlsl: p1

// Noctis scene pass. Works on the linear HDR picture before Pure exposes and tonemaps it. Values are scaled by gScale first, which
// puts middle grey of the final picture near 0.18, and are scaled back at the end. Exposure and film curve stay with Pure.
// Tints are neutral in luminance, so this pass changes colour, depth and highlights, never the overall brightness.

static const float3 LUMA = float3(0.2126, 0.7152, 0.0722);

// Upscales road sheen from a quarter of resolution, preferring texels at a similar distance. Edges come from the road mask, which
// is computed for each screen pixel, so nothing gets blocky and nothing leaks onto cars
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
  return sum / max(weights, 1e-4);
}

float4 main(PS_IN pin) {
  float3 c = max(txInput.SampleLevel(samPointClamp, pin.Tex, 0).rgb, 0);
  float depth = txDepth.SampleLevel(samPointClamp, pin.Tex, 0);
  float z = depth >= 1 ? 1e6 : gView.z / (gUp.w - depth * gView.w);
  float outside = smoothstep(2.5, 4, z);
  float sky = depth >= 1 ? 1 : 0;

  [branch]
  if (gSheen.x > 0 && outside >= 1 && z < 280) {
    float road = __nr_roadMask(pin.Tex, 0.25 / gSheen.zw, __nr_viewDir(pin.Tex, gView) * z, gView, gUp);
    [branch]
    if (road > 0.01) c += sheenAt(pin.Tex, z) * (road * gSheen.x);
  }

  c = c * (gScale * gWhite.rgb) + 1e-7;
  float luma = dot(c, LUMA);

  // Local contrast: gives asphalt, concrete and clouds their depth back. Limited on both sides, so there are no outlines
  float detail = log2(luma) - txBase.SampleLevel(samLinearClamp, pin.Tex, 0);
  c *= exp2(gTone.y * detail / (1 + abs(detail)) * lerp(0.3, 1, outside));

  // Foliage: game greens are far too emerald, real leaves reflect plenty of red. Bright greens such as lamps are left alone
  float green = saturate((c.g - max(c.r, c.b)) / c.g * 3.2 - 0.08) * gLook.x * saturate(1.6 - luma);
  c.r = lerp(c.r, c.g * 0.93, green * 0.62);
  c.g *= 1 - 0.07 * green;
  c.b *= 1 - 0.12 * green;

  // Cool shade, warm light. Spread over eleven stops, so there is no visible border between the two
  luma = dot(c, LUMA);
  c *= lerp(gLow.rgb, gHigh.rgb, smoothstep(-7, 4, log2(luma / 0.18)));

  // Shade is lit by blue sky, but eyes adapt to that. Without this shadows on a road turn lavender
  luma = dot(c, LUMA);
  float blue = saturate((c.b - c.r) / c.b * 3) * (1 - smoothstep(0.02, 0.3, luma)) * outside * (1 - sky);
  c = lerp(c, luma, gLook.y * blue);

  // Night vision: colours fade in what is barely lit, lamps and lit surfaces keep theirs
  c = lerp(c, luma * float3(0.965, 1.0, 1.07), gLook.z * saturate(1 - luma / 0.01));

  // Colour. What is already vivid gets less of it, so brake lights and paint do not turn neon
  luma = dot(c, LUMA);
  float peak = max(c.r, max(c.g, c.b));
  float vivid = 1 - min(c.r, min(c.g, c.b)) / peak;
  c = max(lerp(luma, c, 1 + (gTone.z - 1) * (1 - 0.7 * vivid)), 1e-7);

  // Contrast around middle grey, on luminance so it would not push saturation. Range is limited: deep shade must not close up and
  // lamps must not explode. Then some light for the cabin
  luma = dot(c, LUMA);
  c *= pow(clamp(luma, 0.18 / 32, 0.18 * 16) / 0.18, (gTone.x - 1) * lerp(0.4, 1, outside));
  c *= 1 + gTone.w * (1 - outside) * 0.03 / (0.03 + luma);

  // Highlights: film shoulder for lamps and the sun, before glare. Keeps their colour and keeps white comfortable in a dark room
  peak = max(c.r, max(c.g, c.b));
  c *= peak > gHigh.w ? pow(peak / gHigh.w, -gLow.w) : 1;

  return float4(c / gScale, 1);
}
