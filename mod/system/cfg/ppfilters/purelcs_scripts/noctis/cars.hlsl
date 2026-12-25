// Boxes around the nearest cars, camera at the origin, axes of the view. For car i: A centre and half width, B direction and half
// length, C up and half height. Half width 0: no car. E: x spray it throws up, y how much its way bends, z 1 for traffic, whose paint hardly
// mirrors anything, less for cars of other players, 0 for the own one
#define NR_CARS(DO, COUNT) \
  [branch] if (COUNT > 0)  { DO(0) DO(1) DO(2) DO(3) } \
  [branch] if (COUNT > 4)  { DO(4) DO(5) DO(6) DO(7) } \
  [branch] if (COUNT > 8)  { DO(8) DO(9) DO(10) DO(11) } \
  [branch] if (COUNT > 12) { DO(12) DO(13) DO(14) DO(15) }

// x: 1 inside of a car, y: contact shade on ground or tyre likelihood on body, z: x times E.z, w: height
// over the ground
void __nr_car(float3 pos, float3 normal, float4 a, float4 b, float4 c, float plain, inout float4 r) {
  float3 d = pos - a.xyz;
  if (a.w > 0 && dot(d, d) < 64) {
    float3 q = abs(float3(dot(d, cross(b.xyz, c.xyz)), dot(d, c.xyz), dot(d, b.xyz)));
    float low = dot(d, c.xyz) + c.w; // height over the ground the car stands on
    float2 size = float2(a.w, b.w);
    float inside = saturate((size.x + 0.12 - q.x) * 20) * saturate((size.y + 0.12 - q.z) * 20) * saturate((c.w + 0.1 - q.y) * 20) * saturate((low - 0.1) * 20);
    // Ground below a car is not a part of it, also where it is not quite level
    inside *= 1 - saturate(dot(normal, c.xyz) * 10 - 8.5) * (1 - saturate((low - 0.4) * 10));
    r.x = max(r.x, inside);
    r.z = max(r.z, inside * plain);
    if (inside > 0.5) {
      r.w = low;
      // Dark sidewalls near either axle. Estimate from car-local position,
      // so a low bumper or the bottom of a door keeps its coat.
      float2 wheel = (float2(q.z, low) - float2(b.w * 0.61, 0.32)) / float2(0.44, 0.38);
      r.y = smoothstep(0.65, 0.9, q.x / a.w) * (1 - smoothstep(0.65, 1.2, dot(wheel, wheel)));
    }
    float2 away = max(q.xz - size + float2(0.25, 0.35), 0);
    float2 tyre = (q.xz - size * float2(0.82, 0.61)) * float2(6.8, 4.6);
    float contact = max(0.65 * exp(-dot(away, away) * 12), exp(-dot(tyre, tyre)));
    if (r.x <= 0.5) r.y = max(r.y, contact * (1 - smoothstep(0.10, 0.32, abs(low))));
  }
}

float4 __nr_cars(float3 pos, float3 normal) {
  float4 r = 0;
#define NR_CAR(i) __nr_car(pos, normal, gCarA##i, gCarB##i, gCarC##i, gCarE##i.z, r);
  NR_CARS(NR_CAR, gCarCount)
  return r;
}

// Where tyres of cars have just been: 1 in the middle of a track. They push water and snow aside
float __nr_track(float3 pos, float4 a, float4 b, float4 c, float bend) {
  float3 d = pos - a.xyz;
  float back = -dot(d, b.xyz) - b.w * 0.6;
  if (a.w <= 0 || back < 0 || back > 45) return 0;
  float side = abs(dot(d, cross(b.xyz, c.xyz)) - bend * back * back * 0.5);
  return smoothstep(0.24, 0.10, abs(side - a.w * 0.82)) * (1 - smoothstep(12, 45, back)) * (abs(dot(d, c.xyz) + c.w) < 0.6 ? 1 : 0);
}

float __nr_tracks(float3 pos) {
  float r = 0;
#define NR_TRACK(i) r = max(r, __nr_track(pos, gCarA##i, gCarB##i, gCarC##i, gCarE##i.y));
  NR_CARS(NR_TRACK, gTrailCount)
  return r;
}

// Position in the car a place belongs to, and its normal there: x sideways, y up, z ahead. Marks fixed to these stay on the paint
void __nr_onCar(float3 pos, float3 normal, float4 a, float4 b, float4 c, inout float3 at, inout float3 n) {
  float3 d = pos - a.xyz, side = cross(b.xyz, c.xyz), q = float3(dot(d, side), dot(d, c.xyz), dot(d, b.xyz));
  if (a.w > 0 && all(abs(q) < float3(a.w, c.w, b.w) + 0.12)) { at = q; n = float3(dot(normal, side), dot(normal, c.xyz), dot(normal, b.xyz)); }
}

void __nr_carPlace(float3 pos, float3 normal, out float3 at, out float3 n) {
  at = 0; n = float3(0, 1, 0);
#define NR_PLACE(i) __nr_onCar(pos, normal, gCarA##i, gCarB##i, gCarC##i, at, n);
  NR_CARS(NR_PLACE, gCarCount)
}
