#include "road.hlsl"
// Shader cache does not notice changes in included files, so change this line with any change of road.hlsl: q3

// Road sheen, quarter resolution. Night asphalt is never fully matte: at grazing angles it mirrors lamps, tail lights and walls as
// tall streaks. For each road pixel this gathers light from everything above it in its screen column, weighted by how many facets
// of rough asphalt have the slope needed to mirror that light into the camera. Sample one row per interval with a fixed spatial offset. Shape of the road is not decided here, final pass masks the result in full resolution.
// gParams.x: roughness
float4 main(PS_IN pin) {
  float2 px = gTexel.xy;
  float2 here = __nr_snap(pin.Tex, px * 0.25);
  float3 pos = __nr_viewPos(here, gView, gUp);
  float3 up = gUp.xyz;
  [branch]
  if (txRoad.SampleLevel(samLinearClamp, pin.Tex, 0).r < 0.01) return 0;

  // Real slope of the road. Measured over a wider distance to keep streaks steady
  float3 n = cross(
    __nr_viewPos(here + float2(px.x, 0), gView, gUp) - __nr_viewPos(here - float2(px.x, 0), gView, gUp),
    __nr_viewPos(here + float2(0, px.y), gView, gUp) - __nr_viewPos(here - float2(0, px.y), gView, gUp));
  n /= max(length(n), 1e-12);
  n *= dot(n, up) < 0 ? -1 : 1;
  if (dot(n, up) < 0.97) n = up;

  float3 view = normalize(pos);
  float viewN = dot(view, n);
  if (viewN > -1e-4) return 0;
  float3 forward = normalize(view - n * viewN);
  float fresnel = 0.03 + 0.97 * pow(1 - saturate(-viewN), 5);

  // Asphalt is never uniform: it holds moisture in patches. Those are smoother and mirror lights sharply, dry parts only glow
  float2 world = float2(dot(pos, gToWorldX.xyz) + gToWorldX.w, dot(pos, gToWorldZ.xyz) + gToWorldZ.w);
  float damp = smoothstep(0.46, 0.66,
    txNoise3D.SampleLevel(samLinearSimple, float3(world.x / 46, 0.3, world.y / 46), 0).w * 0.7
    + txNoise3D.SampleLevel(samLinearSimple, float3(world.x / 9, 0.6, world.y / 9), 0).x * 0.3);
  damp *= smoothstep(0.03, 0.35, gWet.x);
  float rough = gParams.x * (1 - 0.68 * damp);
  fresnel *= 0.55 + 1.1 * damp;
  float3 rowStep = float3(0, 2 * gView.y * px.y, 0);

  float3 total = 0;
  int2 pixel = int2(pin.PosH.xy);
  int steps = min(pixel.y, 64);
  float stride = pixel.y / (float)max(steps, 1);
  float jitter = frac(52.9829189 * frac(dot(float2(pixel), float2(0.06711056, 0.00583715))));
  [loop]
  for (int i = 0; i < steps; ++i) {
    int y = max(0, pixel.y - 1 - (int)((i + jitter) * stride));
    float2 uv = float2(pin.Tex.x, (y + 0.5) * px.y);
    float3 dir = __nr_viewDir(uv, gView);

    // Slope for something infinitely far. Once it is steep, rows above would need facets the asphalt does not have. Only for light that
    // comes from too high: from too low it has to go on, or streaks end with a hard edge in front of the camera
    float3 h = normalize(dir) - view;
    float slope = dot(h, forward) / max(dot(h, n), 1e-4);
    if (dot(dir, n) > 0 && slope < -5 * rough) break;

    float4 source = txInput.Load(int3(pixel.x, y, 0));
    float3 light = dir * source.w - pos;
    float3 lightNext = normalize(light + rowStep * source.w);
    light = normalize(light);
    h = light - view;
    float hN = dot(h, n);
    if (source.w < gWet.z || hN < 0.001 || dot(light, n) <= 0) continue;
    slope = dot(h, forward) / hN;
    h = lightNext - view;
    // Range of slopes covered by one row at this depth
    float width = min(abs(dot(h, forward) / max(dot(h, n), 1e-4) - slope), rough);
    slope /= rough;
    total += source.rgb * (exp(-0.5 * slope * slope) * width * stride);
  }

  return float4(total * (fresnel / (rough * 2.5066)), pos.z);
}
