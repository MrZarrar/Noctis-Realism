"""Development probe: saves full scene frames (linear HDR colour, view depth in alpha, 1280x720 float DDS) plus the camera from the
running game, for developing effects offline. Works like probe_hdr.py: temporary edit of the installed renderer, then restore.
Usage: python tools/capture_frame.py <output folder> [frames] [seconds between frames]"""
import glob, os, sys, time

TARGET = (r'C:\Program Files (x86)\Steam\steamapps\common\assettocorsa\extension\weather\noctis_realism'
          r'\src\render_postprocessing.lua')

LUA = r'''
local capCanvas = ui.ExtraCanvas(vec2(1280, 720), 1, render.TextureFormat.R32G32B32A32.Float)
local capNext, capIndex = os.preciseClock() + 3, 0
function NoctisCapture(params)
  if capIndex >= @FRAMES@ or os.preciseClock() < capNext then return end
  capNext, capIndex = os.preciseClock() + @GAP@, capIndex + 1
  local n, f = params.cameraNearPlane, params.cameraFarPlane
  capCanvas:updateWithShader({
    textures = {txInput = 'dynamic::pp::hdr', ['txDepth.1'] = 'dynamic::pp::depth'},
    values = {gNear = n, gFar = f},
    shader = [[float4 main(PS_IN pin) {
      float d = txDepth.SampleLevel(samPointClamp, pin.Tex, 0);
      return float4(txInput.SampleLevel(samPointClamp, pin.Tex, 0).rgb, d >= 1 ? 1e6 : gNear * gFar / (gFar - d * (gFar - gNear)));
    }]]
  })
  local p, u, s, w = ac.getCameraPosition(), ac.getCameraUp(), ac.getCameraSide(), ac.getCameraForward()
  local meta = string.format('{"near":%.6g,"far":%.6g,"fov":%.6g,"pos":[%.6g,%.6g,%.6g],"up":[%.6g,%.6g,%.6g],"side":[%.6g,%.6g,%.6g],"look":[%.6g,%.6g,%.6g],"ground":%.6g,"night":%.4g,"twilight":%.4g,"clear":%.4g,"clouds":%.4g,"bm":%.5g,"interior":%s,"exposure":%.5g,"sunY":%.4g,"humidity":%.3g,"pollution":%.4g,"light":[%.5g,%.5g,%.5g],"lightDir":[%.5g,%.5g,%.5g],"skyTop":[%.5g,%.5g,%.5g],"fog":%.4g,"density":%.4g,"rain":%.4g,"wet":%.4g,"offset":%.5g}',
    n, f, params.cameraVerticalFOVRad, p.x, p.y, p.z, u.x, u.y, u.z, s.x, s.y, s.z, w.x, w.y, w.z, ac.getGroundYApproximation(), NightK,
    NoctisMood.twilight, CurrentConditions.clear, CurrentConditions.clouds, BrightnessMultApplied, tostring(Sim.isFocusedOnInterior),
    params.tonemapExposure, SunDir.y, Sim.weatherConditions.humidity, LightPollutionValue,
    CloudsLightColor.r, CloudsLightColor.g, CloudsLightColor.b, CloudsLightDirection.x, CloudsLightDirection.y, CloudsLightDirection.z,
    CloudMaterials.Main.ambientColor.r, CloudMaterials.Main.ambientColor.g, CloudMaterials.Main.ambientColor.b,
    FinalFog, CurrentConditions.cloudsDensity, CurrentConditions.rain, CurrentConditions.wetness, GammaFixBrightnessOffset)
  local index, data = capIndex, capCanvas:encode()
  if not data then ac.log('Noctis capture failed') return end
  io.saveAsync(@OUT@..'/cap'..index..'.dds', data, function () io.save(@OUT@..'/cap'..index..'.json', meta) end)
end
'''

if __name__ == '__main__':
    out = os.path.abspath(sys.argv[1]); frames = int(sys.argv[2]) if len(sys.argv) > 2 else 3
    gap = float(sys.argv[3]) if len(sys.argv) > 3 else 10
    os.makedirs(out, exist_ok=True)
    for old in glob.glob(out + '/cap*'): os.remove(old)
    lua = LUA.replace('@FRAMES@', str(frames)).replace('@GAP@', str(gap)).replace('@OUT@', "'%s'" % out.replace('\\', '/'))
    original = open(TARGET, 'rb').read(); text = original.decode('utf-8')
    hook, start = '  render.fullscreenPass(data.pass2Params)', 'ac.onPostProcessing(function (params'
    assert text.count(hook) == 1 and text.count(start) == 1 and 'NoctisCapture' not in text
    text = text.replace(start, lua + '\n' + start).replace(hook, '  if mainPass then NoctisCapture(params) end\n' + hook)
    try:
        with open(TARGET, 'wb') as f: f.write(text.encode('utf-8'))
        end = time.time() + 20 + frames * (gap + 1)
        while time.time() < end and len(glob.glob(out + '/cap*.json')) < frames: time.sleep(.5)
    finally:
        with open(TARGET, 'wb') as f: f.write(original)
    print('restored', open(TARGET, 'rb').read() == original, sorted(map(os.path.basename, glob.glob(out + '/cap*'))))
