// Light that comes in through the windows, four texels: x 0 its average, x 1 to 3 its direction by axis of the view. A street lamp that
// passes, the neon of a shop or a low sun move it, so they sweep over the dashboard. txInput: what is outside, blurred and multiplied by
// coverage. txBefore: result of the frame before. gParams.x: share of the new one
static const int COLUMNS = 24, ROWS = 12;

float4 main(PS_IN pin) {
  int axis = (int)pin.PosH.x;
  float3 sum = 0;
  [loop]
  for (int y = 0; y < ROWS; ++y) {
    [loop]
    for (int x = 0; x < COLUMNS; ++x) {
      float2 uv = float2((x + 0.5) / COLUMNS, (y + 0.5) / ROWS);
      float3 v = float3((uv.x * 2 - 1) * gView.x, (1 - uv.y * 2) * gView.y, 1);
      float inverse = 1 / length(v);
      // Lamps leave at the edges of the screen, without this the light would jump
      float2 edge = smoothstep(0, 0.12, uv) * smoothstep(0, 0.12, 1 - uv);
      float3 light = txInput.SampleLevel(samLinearClamp, uv, 0).rgb * (inverse * inverse * inverse * edge.x * edge.y);
      v *= inverse;
      sum += axis == 0 ? light : light * (axis == 1 ? v.x : axis == 2 ? v.y : v.z);
    }
  }
  sum *= 4 * gView.x * gView.y / (COLUMNS * ROWS) * (axis == 0 ? 0.0796 : 0.159);
  return float4(lerp(txBefore.Load(int3(axis, 0, 0)).rgb, sum, gParams.x), 1);
}
