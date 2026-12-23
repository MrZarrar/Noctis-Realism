// Road sheen, quarter resolution. Night asphalt is never fully matte: at grazing angles it mirrors lamps, tail lights and walls as
// tall streaks. For each road pixel this gathers light from everything above it in its screen column, weighted by how many facets
// of rough asphalt have the slope needed to mirror that light into the camera. Every row counts, so there is no noise, and small
// lamps cannot be missed. (An earlier version traced a few random rays and turned lamps into rows of beads.)

// gView: tan of half FOV by X and Y, near * far, far - near. gUp: world up in view space, far plane. gParams.x: roughness
float viewZ(float d) {
  return d >= 1 ? 1e4 : min(gView.z / (gUp.w - d * gView.w), 1e4);
}

float3 viewDir(float2 uv) {
  return float3((uv.x * 2 - 1) * gView.x, (1 - uv.y * 2) * gView.y, 1);
}

float3 viewPos(float2 uv) {
  return viewDir(uv) * viewZ(txDepth.SampleLevel(samPointClamp, uv, 0));
}

float3 closest(float3 a, float3 center, float3 b) {
  float3 f = b - center, r = center - a;
  return abs(f.z) < abs(r.z) ? f : r;
}

float4 main(PS_IN pin) {
  float3 pos = viewPos(pin.Tex);
  float3 up = gUp.xyz;
  [branch]
  if (pos.z < 3.5 || pos.z > 400 || dot(pos, up) > -0.5) return 0;

  float2 px = gTexel.xy;
  float3 dx = closest(viewPos(pin.Tex - float2(px.x, 0)), pos, viewPos(pin.Tex + float2(px.x, 0)));
  float3 dy = closest(viewPos(pin.Tex - float2(0, px.y)), pos, viewPos(pin.Tex + float2(0, px.y)));
  float mask = smoothstep(0.95, 0.99, abs(dot(normalize(cross(dx, dy)), up)));
  [branch]
  if (mask < 0.01) return 0;

  float3 view = normalize(pos);
  float viewUp = dot(view, up);
  float3 forward = normalize(view - up * viewUp);
  float fresnel = 0.03 + 0.97 * pow(1 - saturate(-viewUp), 5);
  float rough = gParams.x;
  float3 rowStep = float3(0, 2 * gView.y * px.y, 0);

  float3 total = 0;
  int2 pixel = int2(pin.PosH.xy);
  [loop]
  for (int y = pixel.y - 1; y >= 0; --y) {
    float2 uv = float2(pin.Tex.x, (y + 0.5) * px.y);
    float3 dir = viewDir(uv);

    // Slope for something infinitely far. Once it is steep, rows above would need facets the asphalt does not have
    float3 h = normalize(dir) - view;
    float slope = dot(h, forward) / max(dot(h, up), 1e-4);
    if (dot(dir, up) > 0 && abs(slope) > 5 * rough) break;

    float4 source = txInput.Load(int3(pixel.x, y, 0));
    float3 light = dir * source.w - pos;
    float3 lightNext = normalize(light + rowStep * source.w);
    light = normalize(light);
    h = light - view;
    float hUp = dot(h, up);
    if (source.w < 3.5 || hUp < 0.001 || dot(light, up) <= 0) continue;
    slope = dot(h, forward) / hUp;
    h = lightNext - view;
    // Range of slopes covered by one row at this depth
    float width = min(abs(dot(h, forward) / max(dot(h, up), 1e-4) - slope), rough);
    slope /= rough;
    total += source.rgb * (exp(-0.5 * slope * slope) * width);
  }

  return float4(total * (mask * fresnel / (rough * 2.5066)), pos.z);
}
