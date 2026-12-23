#include "pp_tonemapping.hlsl"
#include "noctis_grade.hlsl"
#include "noctis_road.hlsl"
// Shader cache does not notice changes in included files, so change this line with any change of noctis_grade.hlsl or noctis_road.hlsl: r6

float __wfxfn_noise(float t) {
  return txNoise.SampleLevel(samLinear, float2(t, 0) / 32, 0).x;
}

float __wfxfn_computeSunAura(float2 uv, float2 pos) {
  float2 main = (uv - pos);  
  float ang = atan2(main.y, main.x);
  float distB = length(main); 
  float distN = distB; 
  if (USE_LINEAR_COLOR_SPACE) {
    distB = pow(distB, 4);
  }
  #ifdef VR_MODE 
    distB *= 100;
  #endif
  return (16 + distN * 8 * sin(__wfxfn_noise(sin(ang * 2 + pos.x) * 4.0 - cos(ang * 3 + pos.y)) * 16)) / (distB * 48 + 1);  
}

float __wfxfn_dot2(float2 v){
  return dot(v, v);
}

bool __wfxfn_lensFlareFits(float2 pos, float distance){
  return __wfxfn_dot2(pos) < distance;
}

float3 __wfxfn_computeLensFlare(float2 uv, float2 pos) {  
  float2 uvd = uv * length(uv);

  float3 r2 = 0, r4 = 0, r5 = 0, r6 = 0;
  
  {
    float3 f2 = float3(__wfxfn_dot2(uvd + 0.8 * pos), __wfxfn_dot2(uvd + 0.85 * pos), __wfxfn_dot2(uvd + 0.9 * pos));
    r2 = saturate(1 / (1 + 32 * f2)) * float3(0.25, 0.23, 0.21);
  }
  
  float2 uvx = lerp(uv, uvd, -0.5);  
  [branch]
  if (__wfxfn_lensFlareFits(uvx + 0.45 * pos, 0.2)) {
    float3 f4 = float3(__wfxfn_dot2(uvx + 0.4 * pos), __wfxfn_dot2(uvx + 0.45 * pos), __wfxfn_dot2(uvx + 0.5 * pos));
    r4 = saturate(0.022 - f4) * 0.48 * float3(6, 5, 3);
  }
  
  uvx = lerp(uv, uvd, -0.4);  
  [branch]
  if (__wfxfn_lensFlareFits(uvx + 0.25 * pos, 0.7)) {
    float3 f5 = float3(__wfxfn_dot2(uvx + 0.2 * pos), __wfxfn_dot2(uvx + 0.4 * pos), __wfxfn_dot2(uvx + 0.6 * pos));
    r5 = saturate(0.035 - pow(f5, 2)) * 0.6;
  }
  
  uvx = lerp(uv, uvd, -0.5);  
  [branch]
  if (__wfxfn_lensFlareFits(uvx - 0.325 * pos, 0.025)) {
    float3 f6 = float3(__wfxfn_dot2(uvx - 0.3 * pos), __wfxfn_dot2(uvx - 0.325 * pos), __wfxfn_dot2(uvx - 0.35 * pos));
    r6 = saturate(0.003 - f6) * float3(18, 9, 15);
  }

  return r2 + r4 + r5 + r6;
}

float3 __wfxfn_sampleGrain3(float2 uv){
  float4 noise = txNoise.SampleLevel(samLinearSimple, uv.xy / 1024, 0);
  float timeAdjusted = gTime + noise.x * 0.1;
  float timeInput = timeAdjusted * 20;
  float transition = frac(timeInput);
  float3 frame1 = txGrain.SampleLevel(samLinearSimple, (uv / 256 + ((int)(timeInput) & 15)) * float2(1, 1. / 16) + floor(timeAdjusted) * 0.2, 0).rgb;
  float3 frame2 = txGrain.SampleLevel(samLinearSimple, (uv / 256 + ((int)(timeInput + 1) & 15)) * float2(1, 1. / 16) + floor(timeAdjusted) * 0.2, 0).rgb;
  return lerp(frame1, frame2, transition);
}

float2 __wfxfn_lensDistortion(float2 uv) {
  return (uv - 0.5) * (1 + __wfxfn_dot2(uv - 0.5) * gLensDistortion) / (1 + gLensDistortion / 4) + 0.5;
}

float3 __wfxfn_hsv2rgb(float3 c) {
  float4 K = float4(1.0, 2.0 / 3.0, 1.0 / 3.0, 3.0);
  float3 p = abs(frac(c.xxx + K.xyz) * 6.0 - K.www);
  return c.z * lerp(K.xxx, clamp(p - K.xxx, 0.0, 1.0), c.y);
}

float3 __wfxfn_toSrgb(float3 linearRGB) {  
	bool3 cutoff = linearRGB < 0.0031308;
	float3 higher = 1.055 * pow(max(linearRGB, 0), 1. / 2.4) - 0.055;
	float3 lower = linearRGB * 12.92;
	return lerp(higher, lower, cutoff ? 1 : 0);
}

// Upscales road sheen from a quarter of resolution. Prefers texels at a similar distance. Edges come from the road mask, which is
// computed for each screen pixel, so nothing gets blocky and nothing leaks onto cars
float3 __nr_sheen(float2 uv, float z) {
  float2 p = uv * gNrSheen.zw - 0.5;
  int2 base = (int2)floor(p);
  float2 f = p - base;
  float3 sum = 0;
  float weights = 0;
  [unroll]
  for (int i = 0; i < 4; ++i) {
    int2 o = int2(i & 1, i >> 1);
    float4 c = txSheen.Load(int3(clamp(base + o, 0, (int2)gNrSheen.zw - 1), 0));
    float w = (o.x ? f.x : 1 - f.x) * (o.y ? f.y : 1 - f.y) * (c.w > 0 ? (abs(c.w - z) < 0.1 * z + 0.3 ? 1 : 0.01) : 0);
    sum += c.rgb * w;
    weights += w;
  }
  return sum / max(weights, 1e-4);
}

float4 main(PS_IN pin){
  float2 lensRatio;
  if (FEATURE_USE_LENS_DISTORTION) {
    lensRatio = gVignetteRatio.x > gVignetteRatio.y 
      ? float2(1, gVignetteRatio.y / gVignetteRatio.x)
      : float2(gVignetteRatio.x / gVignetteRatio.y, 1);
    pin.Tex = ((pin.Tex * 2 - 1) * lensRatio) * 0.5 + 0.5;
    pin.Tex = __wfxfn_lensDistortion(pin.Tex);
    pin.Tex = ((pin.Tex * 2 - 1) / lensRatio) * 0.5 + 0.5;
  }
  
  float2 uvPos = (pin.Tex * 2 - 1) * gVignetteRatio;
  float4 col = txInput.SampleLevel(samLinearSimple, pin.Tex, 0);

  if (FEATURE_USE_CHROMATIC_ABERRATION) {
    col.r = txInput.SampleLevel(samPointClamp, pin.Tex + uvPos * gChromaticAberrationLateral + gChromaticAberrationUniform, 0).r;
    col.b = txInput.SampleLevel(samPointClamp, pin.Tex - uvPos * gChromaticAberrationLateral - gChromaticAberrationUniform, 0).b;
  }

  float3 lensDirtMult = 1 + (smoothstep(0, 1, txDirty.SampleLevel(samLinearSimple, pin.Tex, 0).rgb) - 0.5) * gDirty;

  float haloMult = 1;
  float cabin = 0;
  float sky = 0;
  if (FEATURE_USE_NOCTIS_EFFECTS) {
    float depth = txDepth.SampleLevel(samPointClamp, pin.Tex, 0);
    float z = depth >= 1 ? 1e6 : gNrView.z / (gNrUp.w - depth * gNrView.w);
    bool outside = z > 3.5;
    haloMult = outside ? 1 : gNrSheen.y;
    cabin = outside ? 0 : 1;
    sky = depth >= 1 ? 1 : 0;

    [branch]
    if (outside && z < 280) {
      float road = __nr_roadMask(pin.Tex, 0.25 / gNrSheen.zw, __nr_viewDir(pin.Tex, gNrView) * z, gNrView, gNrUp);
      [branch]
      if (road > 0.01) col.rgb += __nr_sheen(pin.Tex, z) * (road * gNrSheen.x);
    }

    // Air catches light of everything around it: distance fades into glow of the city instead of black
    float4 air = txAir.SampleLevel(samLinearClamp, pin.Tex, 0);
    air.rgb /= max(air.w, 0.15);
    air.rgb = lerp(dot(air.rgb, float3(0.2126, 0.7152, 0.0722)), air.rgb, 0.6) * gNrAir.z;
    col.rgb = lerp(col.rgb, air.rgb, outside ? (1 - exp(-min(z, 900) * gNrAir.y)) * gNrAir.x : 0);
  }

  if (FEATURE_USE_GLARE) {
    float4 blur2 = txBlur2.SampleLevel(samLinearSimple, pin.Tex, 0);
    if (FEATURE_USE_GLARE_CHROMATIC_ABERRATION) {
      blur2.r = txBlur2.SampleLevel(samLinearClamp, pin.Tex + uvPos * 0.004, 0).r;
      blur2.b = txBlur2.SampleLevel(samLinearClamp, pin.Tex - uvPos * 0.004, 0).b;
    }
    col.rgb += blur2.rgb * gGlareLuminance * lensDirtMult * haloMult;
  }

  // For testing tonemapping functions:
  // col.rgb = __wfxfn_hsv2rgb(float3(pin.Tex.y * 2, 1, 1)) * pow(pin.Tex.x, 4) * 1e3;

  if (FEATURE_USE_SUN_RAYS) {
    float2 sunPos = (gSunPosition * 2 - 1) * gVignetteRatio;

    float raysMask = txSunRaysMask.SampleLevel(samLinearBorder0, pin.Tex, 0);
    if (raysMask > (USE_LINEAR_COLOR_SPACE ? 0.0001 : 0.01)) {
      float sunAura = __wfxfn_computeSunAura(uvPos, sunPos) * 0.5;
      col.rgb += gSunColor * (sunAura * raysMask);
    }

    #ifndef VR_MODE
      float flareMult = saturate((1 - __wfxfn_dot2(sunPos)) * 2);
      [branch]
      if (flareMult > 0.01) {
        float flareMask = flareMult * txMask.SampleLevel(samLinearBorder0, gSunPosition, 0);
        if (flareMask > 0.01) {
          float3 flare = __wfxfn_computeLensFlare(uvPos, sunPos);
          col.rgb += gSunColor * flare * flareMask * lensDirtMult; 
        }
      }
    #endif
  }

  if (FEATURE_USE_LENS_DISTORTION) {
    float2 uvRel = abs(pin.Tex * 2 - 1);
    float pad = gLensDistortionRoundness;
    uvRel = (uvRel - 1) * float2(pad * lensRatio.x / lensRatio.y, pad) + 1;
    uvRel = pow(max(uvRel, 0), 2);
    col *= saturate(smoothstep(0, 1, (1 - length(uvRel)) * gLensDistortionSmoothness));
  }

  if (FEATURE_USE_VIGNETTE) {
    if (gVignette > 0){
      col *= lerp(1, 1 - length((pin.Tex * 2 - 1) * gVignetteRatio), gVignette);
    } 
  }

  // #ifdef FEATURE_USE_VIGNETTE
  //   #if FEATURE_USE_VIGNETTE == 1
  //     col.r = 0.001;
  //   #else
  //     col.g = 0.001;
  //   #endif
  // #endif

  // return col * gGammaFixBrightnessOffset;

  if (FEATURE_USE_NOCTIS_EFFECTS) {
    // Local contrast in stops, limited to avoid halos along the cabin
    float detail = log2(dot(col.rgb, float3(0.2126, 0.7152, 0.0722)) * gGammaFixBrightnessOffset + 0.001)
      - txLocalBase.SampleLevel(samLinearClamp, pin.Tex, 0);
    col.rgb *= exp2(clamp(detail, -1.5, 1.5) * gNrAir.w);
  }

  if (FEATURE_USE_NOCTIS) {
    col.rgb = __nr_process(col.rgb * gGammaFixBrightnessOffset, gMatHDR, FEATURE_USE_NOCTIS_GRADE, cabin, sky);
  } else {
  if (USE_LINEAR_COLOR_SPACE) {
    col.rgb = __wfxfn_toSrgb(col.rgb * gGammaFixBrightnessOffset);
  }
  
  // if (dot(abs(col.rgb - float3(200, 100, 0)), 1) < 10) return float4(0, 0, 1, 1);
  // if (col.r > 180) return float4(0, 0, 1, 1);

  float4 adj = mul(float4(col.rgb, 1), gMatHDR);
  col.rgb = max(0, adj.rgb / adj.w);
  col.rgb *= gExposure; 
  col.rgb = __wfxfn_applyTonemapping(col.rgb, pin.Tex);
  }
  col.rgb = pow(max(col.rgb, 0), gGamma);
  col.rgb = mul(float4(col.rgb, 1), gMatLDR).rgb;

  // col.rgb = float3(raysMask, 1 - raysMask, 0);

  if (FEATURE_USE_COLOR_GRADING) {
    if (gColorGrading > 0) {
      col.rgb = lerp(col.rgb, txColorGrading.SampleLevel(samLinearClamp, saturate(col.rgb), 0).rgb, gColorGrading);
    }
  }

  if (FEATURE_USE_FILM_GRAIN) {
    float3 noise = __wfxfn_sampleGrain3(pin.PosH.xy);
    float response = saturate(1 - dot(col.rgb, 1/3.));
    col.rgb *= lerp(1, 2 * noise.rgb, gFilmGrain * pow(response, 12));
  }
  
  col.w = 1;
  if (FEATURE_USE_LDR) {
    col.rgb = saturate(col.rgb) + pin.GetDithering(); 
  }
  return col;
}
