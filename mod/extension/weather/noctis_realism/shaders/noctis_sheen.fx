// Road sheen, half resolution. Night asphalt is never fully matte: at grazing angles it mirrors lamps, tail lights and walls as
// tall streaks. Traces a few rays with varied surface tilt through scene depth. Anything further away than the march can reach
// is looked up by direction alone, which is what brings in distant street lights and glow of the sky.
// Only road-like pixels do any work: flat, below the camera, outside of the cabin.

#define RAYS 5
#define STEPS 14
#define CABIN 3.5

// gView: tan of half FOV by X and Y, near * far, far - near. gUp: world up in view space, far plane. gParams: tilt, sample cap
float viewZ(float d) {
  return d >= 1 ? 1e6 : gView.z / (gUp.w - d * gView.w);
}

float sampleZ(float2 uv) {
  return viewZ(txDepth.SampleLevel(samPointClamp, uv, 0));
}

float3 viewDir(float2 uv) {
  return float3((uv.x * 2 - 1) * gView.x, (1 - uv.y * 2) * gView.y, 1);
}

float3 viewPos(float2 uv) {
  return viewDir(uv) * min(sampleZ(uv), 1e4);
}

float2 project(float3 p) {
  return float2(p.x / (p.z * gView.x) * 0.5 + 0.5, 0.5 - p.y / (p.z * gView.y) * 0.5);
}

bool onScreen(float2 uv) {
  return all(uv > 0 && uv < 1);
}

float3 sampleScene(float2 uv) {
  float3 c = txInput.SampleLevel(samLinearClamp, uv, 0).rgb;
  // Written this way to get rid of NaN as well
  return c.r + c.g + c.b >= 0 ? min(c, gParams.y) : 0;
}

float3 closest(float3 a, float3 center, float3 b) {
  float3 f = b - center, r = center - a;
  return abs(f.z) < abs(r.z) ? f : r;
}

float4 main(PS_IN pin) {
  float z = sampleZ(pin.Tex);
  float3 view = viewDir(pin.Tex);
  float3 pos = view * z;
  float3 up = gUp.xyz;
  [branch]
  if (z < CABIN || z > 400 || dot(pos, up) > -0.5) return 0;

  float2 px = gTexel.xy;
  float3 dx = closest(viewPos(pin.Tex - float2(px.x, 0)), pos, viewPos(pin.Tex + float2(px.x, 0)));
  float3 dy = closest(viewPos(pin.Tex - float2(0, px.y)), pos, viewPos(pin.Tex + float2(0, px.y)));
  float mask = smoothstep(0.95, 0.99, abs(dot(normalize(cross(dx, dy)), up)));
  [branch]
  if (mask < 0.01) return 0;

  view = normalize(view);
  float fresnel = 0.03 + 0.97 * pow(1 - saturate(-dot(view, up)), 5);
  float noise = frac(52.9829189 * frac(dot(floor(pin.PosH.xy), float2(0.06711056, 0.00583715))));

  float3 total = 0;
  [loop]
  for (int i = 0; i < RAYS; ++i) {
    float tilt = ((i + noise) / RAYS - 0.35) * gParams.x;
    float3 ray = reflect(view, normalize(up - float3(0, 0, tilt)));
    float dist = max(z, 1) * 0.06 * (0.6 + 0.8 * noise);
    float3 color = 0;
    bool found = false;

    [loop]
    for (int s = 0; s < STEPS; ++s) {
      float3 p = pos + ray * dist;
      if (p.z < 0.5) break;
      float2 uv = project(p);
      if (!onScreen(uv)) break;
      float sceneZ = sampleZ(uv);
      float behind = p.z - sceneZ;
      if (behind > 0 && behind < dist * 0.6 + 0.3 && sceneZ > CABIN) {
        color = sampleScene(uv);
        found = true;
        break;
      }
      dist *= 1.45;
    }

    if (!found && ray.z > 0.001) {
      float2 uv = project(ray);
      if (onScreen(uv) && sampleZ(uv) > max(z, 20)) color = sampleScene(uv);
    }
    total += color;
  }

  return float4(total * (mask * fresnel / RAYS), mask);
}
