// Boxes around the nearest cars, camera at the origin, axes of the view. For car i: A centre and half width, B direction and half
// length, C up and half height, D 1 for traffic, whose paint hardly mirrors anything, less for cars of other players, 0 for the own one. Half width 0: no car.
#define NR_CARS(DO) DO(0) DO(1) DO(2) DO(3) DO(4) DO(5) DO(6) DO(7)

// x: 1 inside of a car, y: how much of the light from the sky a car takes from the ground next to and below it, z: x times D, w: height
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
    if (inside > 0.5) r.w = low;
    float2 away = max(q.xz - size + float2(0.25, 0.35), 0);
    r.y = max(r.y, exp(-dot(away, away) * 5.5) * (1 - smoothstep(0.25, 0.55, abs(low))));
  }
}

float4 __nr_cars(float3 pos, float3 normal) {
  float4 r = 0;
#define NR_CAR(i) __nr_car(pos, normal, gCarA##i, gCarB##i, gCarC##i, gCarD##i, r);
  NR_CARS(NR_CAR)
  return r;
}
