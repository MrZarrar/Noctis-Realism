// Noctis Realism film grade. Everything up to the film curve happens in linear light, on exposed scene values where
// 0.18 is middle grey. Shared by the main image and the virtual mirror, so the two always match.

static const float3 __nr_luma = float3(0.2126, 0.7152, 0.0722);

float3 __nr_toLinear(float3 v) {
  v = max(v, 0);
  float3 higher = pow((v + 0.055) / 1.055, 2.4);
  float3 lower = v / 12.92;
  return lerp(higher, lower, v < 0.04045 ? 1 : 0);
}

float3 __nr_toDisplay(float3 v) {
  v = max(v, 0);
  float3 higher = 1.055 * pow(v, 1. / 2.4) - 0.055;
  float3 lower = v * 12.92;
  return lerp(higher, lower, v < 0.0031308 ? 1 : 0);
}

float3 __nr_curve(float3 x) {
  return pow(x, gNrCurve.x) / (pow(x, gNrCurve.y) * gNrCurve.z + gNrCurve.w);
}

// Two thirds per-channel, one third ratio-preserving. Per-channel alone bends deep orange skies into yellow, ratio alone gives neon
// brake lights. Bright colours still bleach towards white, like film does.
float3 __nr_film(float3 c) {
  c = max(c, 1e-6);
  float peak = max(c.r, max(c.g, c.b));
  float peakOut = saturate(__nr_curve(peak.xxx).x);
  float3 ratio = lerp(c / peak, 1, 0.3 * pow(peakOut, 6));
  return lerp(saturate(__nr_curve(c)), peakOut * ratio, gNrTone.w);
}

// `cabin`: 1 for interior of the car the camera is in, 0 for everything outside
float3 __nr_grade(float3 c, float cabin) {
  float luma = dot(c, __nr_luma);

  // Night vision: colours fade in what is barely lit, sources and lit surfaces keep theirs
  c = lerp(c, luma * float3(0.96, 1.0, 1.08), gNrLook.z * saturate(1 - luma / 0.035));

  // Foliage: game greens are far too emerald, real leaves reflect plenty of red. Bright greens such as lamps are left alone
  float green = saturate((c.g - max(c.r, c.b)) / max(c.g, 1e-5) * 3.2 - 0.08) * gNrLook.x * saturate(1.6 - luma);
  c.r = lerp(c.r, c.g * 0.93, green * 0.62);
  c.g *= 1 - 0.07 * green;
  c.b *= 1 - 0.12 * green;

  // Sky: softer, slightly teal blue instead of a saturated one
  float blue = saturate((c.b - max(c.r, c.g)) / max(c.b, 1e-5) * 2) * gNrLook.y;
  c = lerp(c, dot(c, __nr_luma), 0.22 * blue);
  c.g *= 1 + 0.035 * blue;

  // Cool shade, warm light. Spread over about seven stops, so there is no visible border between the two
  luma = max(dot(c, __nr_luma), 1e-6);
  float tone = smoothstep(-4.2, 3, log2(luma / 0.18));
  c *= lerp(gNrShadowTint.rgb, gNrHighlightTint.rgb, tone);

  // Shadow gain: strongest in deep shade, gone by middle grey. Black remains black, and order of tones is always kept
  // Cabin gets a lot of it. The world gets little: shadows on a road have to stay clearly darker than sunlit asphalt
  c *= 1 + lerp(gNrShadowTint.w, gNrTone.z, cabin) * 0.012 / (0.012 + luma);

  // Shade outside is lit by blue sky, but eyes adapt to that. Calms down blue in dark tones, or shadows turn lavender
  luma = dot(c, __nr_luma);
  float blueShade = saturate((c.b - c.r) / max(c.b, 1e-5) * 3) * (1 - smoothstep(0.05, 0.35, luma)) * (1 - cabin);
  c = lerp(c, luma, gNrHighlightTint.w * blueShade);

  // Contrast around middle grey, applied to luminance so it would not push saturation
  luma = max(dot(c, __nr_luma), 1e-6);
  c *= pow(luma / 0.18, gNrTone.x - 1);

  luma = dot(c, __nr_luma);
  return max(0, lerp(luma, c, gNrTone.y));
}

// Input: linear scene colour already scaled to the common range. `hdrMatrix` carries colour settings of a PP filter and any
// corrections added by tracks or servers, and expects gamma-encoded input.
// `sky`: 1 for open sky. It has no materials to rescue, so it keeps nearly all of its contrast and colour.
float3 __nr_process(float3 scene, float4x4 hdrMatrix, bool useGrade, float cabin, float sky) {
  float4 adj = mul(float4(__nr_toDisplay(scene), 1), hdrMatrix);
  // Material response. AC tracks carry brightness factors made for gamma-space lighting: in linear light a road ends up
  // reflecting around 0.5%, sixty times less than car paint next to it. Compressing scene contrast here brings road, cabin,
  // paint and sky back to believable ratios, the grade below then builds its contrast on top of that. Measured in game.
  float3 c = max(__nr_toLinear(adj.rgb / adj.w), 1e-9);
  float luma = dot(c, __nr_luma);
  // Mostly per channel, which also calms down paint colours, with some of the original hue kept
  float response = lerp(lerp(gNrResponse.x, gNrLook.w, cabin), gNrResponse.z, sky);
  float gain = lerp(lerp(gNrResponse.y, 1, cabin), gNrResponse.w, sky);
  c = lerp(pow(c, response), c / luma * pow(luma, response), lerp(gNrResponse2.x, 0.8, sky)) * (gain * gNrWhite.w);
  if (useGrade) c = __nr_grade(c * gNrWhite.rgb, cabin);
  return __nr_toDisplay(__nr_film(c));
}
