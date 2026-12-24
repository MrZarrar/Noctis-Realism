// Finds asphalt using nothing but depth. Used per screen pixel by scene.fx and per texel by road sheen.
// Needs txDepth and gWet.z, the distance where the world starts: 3.5 m in a cabin, less in outside views. View: tan of half FOV by X and Y, near * far, far - near. Up: world up in view space, far plane.

// Photographed clouds are drawn a hair in front of the far plane: they are sky as well
static const float SKY_DEPTH = 0.9999995;

// Centre of a texel of a smaller buffer lies between pixels of depth, and which one gets picked is up to rounding. Position and depth have to
// be of the same pixel, or surfaces get stripes. texel: size of a pixel of depth
float2 __nr_snap(float2 uv, float2 texel) { return (floor(uv / texel - 0.25) + 0.5) * texel; }

float __nr_viewZ(float2 uv, float4 view, float4 up) {
  float d = txDepth.SampleLevel(samPointClamp, uv, 0);
  return d >= SKY_DEPTH ? 1e4 : min(view.z / (up.w - d * view.w), 1e4);
}

float3 __nr_viewDir(float2 uv, float4 view) {
  return float3((uv.x * 2 - 1) * view.x, (1 - uv.y * 2) * view.y, 1);
}

float3 __nr_viewPos(float2 uv, float4 view, float4 up) {
  return __nr_viewDir(uv, view) * __nr_viewZ(uv, view, up);
}

// A raised surface has something lower next to it: ground around a car roof or a barrier
float __nr_notRaised(float3 pos, float3 normal, float3 offset, float4 view, float4 up) {
  float3 p = pos + offset;
  if (p.z < 1) return 1;
  float2 uv = float2(p.x / (p.z * view.x) * 0.5 + 0.5, 0.5 - p.y / (p.z * view.y) * 0.5);
  if (any(uv <= 0 || uv >= 1)) return 1;
  float3 s = __nr_viewPos(uv, view, up);
  if (s.z < gWet.z) return 1;
  return 1 - saturate((dot(pos - s, normal) - 0.25 - 0.004 * pos.z) / 0.2);
}

float __nr_roadMask(float2 uv, float2 texel, float3 pos, float4 view, float4 up) {
  [branch]
  if (pos.z < gWet.z || pos.z > 280 || dot(pos, up.xyz) > 0.06 * pos.z - 0.5) return 0;

  float3 l = __nr_viewPos(uv - float2(texel.x, 0), view, up);
  float3 r = __nr_viewPos(uv + float2(texel.x, 0), view, up);
  float3 t = __nr_viewPos(uv - float2(0, texel.y), view, up);
  float3 b = __nr_viewPos(uv + float2(0, texel.y), view, up);
  // At an edge only one of two neighbours is on the same surface, so the closer one gives the slope. Otherwise every lane marking,
  // which lies a bit above asphalt, gets a dry outline
  float3 across = r - l, down = b - t;
  float2 dx = abs(float2(pos.z - l.z, r.z - pos.z)), dy = abs(float2(pos.z - t.z, b.z - pos.z));
  if (max(dx.x, dx.y) > 1.6 * min(dx.x, dx.y) + 0.01) across = dx.x < dx.y ? pos - l : r - pos;
  if (max(dy.x, dy.y) > 1.6 * min(dy.x, dy.y) + 0.01) down = dy.x < dy.y ? pos - t : b - pos;
  float3 n = cross(across, down);
  n /= max(length(n), 1e-12);
  float level = dot(n, up.xyz);
  if (level < 0) { n = -n; level = -level; }

  float mask = smoothstep(0.95, 0.99, level) * (1 - smoothstep(140, 280, pos.z));
  [branch]
  if (mask < 0.01 || dot(pos, n) > -0.2) return 0;

  float3 side = normalize(float3(1, 0, 0) - up.xyz * up.x);
  float3 back = -normalize(float3(0, 0, 1) - up.xyz * up.z);
  mask *= __nr_notRaised(pos, n, side * 1.2, view, up) * __nr_notRaised(pos, n, side * -1.2, view, up)
    * __nr_notRaised(pos, n, side * 2.6, view, up) * __nr_notRaised(pos, n, side * -2.6, view, up)
    * __nr_notRaised(pos, n, back * 1.2, view, up) * __nr_notRaised(pos, n, back * 2.6, view, up);
  return mask;
}
