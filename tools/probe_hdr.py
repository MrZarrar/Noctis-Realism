"""Development probe: temporarily adds HDR sampling to the INSTALLED renderer while the game runs (CSP reloads scripts live),
collects a few point-sampled frames of true scene values, then restores the file byte for byte.
Usage: python tools/probe_hdr.py <output folder> [frames] [seconds between frames] [Lua file with a list of variants]"""
import glob, os, shutil, sys, time

AC = r'C:\Program Files (x86)\Steam\steamapps\common\assettocorsa'
TARGET = os.path.join(AC, 'extension', 'weather', 'noctis_realism', 'src', 'render_postprocessing.lua')
out = os.path.abspath(sys.argv[1]); frames = int(sys.argv[2]) if len(sys.argv) > 2 else 5
gap = float(sys.argv[3]) if len(sys.argv) > 3 else 8
variants = open(sys.argv[4], encoding='utf-8').read() if len(sys.argv) > 4 else '{}'
os.makedirs(out, exist_ok=True)

PROBE = r'''
local probeVariants = @VARIANTS@
local probeCanvas = ui.ExtraCanvas(vec2(288, 54), 1, render.TextureFormat.R32.Float)
local probeNext, probeIndex = os.preciseClock() + 4, 0
function NoctisProbe(params, finalExposure)
  local variant = probeVariants[probeIndex + 1]
  if variant then variant() end
  if probeIndex >= @FRAMES@ or os.preciseClock() < probeNext then return end
  probeNext, probeIndex = os.preciseClock() + @GAP@, probeIndex + 1
  local index, cc = probeIndex, CurrentConditions
  local head = string.format('{"bm":%.5g,"exposure":%.5g,"sunY":%.4f,"night":%.4f,"fog":%.4f,"clear":%.3f,"clouds":%.3f,"density":%.3f,"rain":%.3f,"wet":%.3f,"twilight":%.3f,"light":[%.4g,%.4g,%.4g],"pollution":[%.4g,%.4g,%.4g],"gamma":%.3f,"gammaFix":%s,"interior":%s,"white":%.4g,"ae":%.4g,"data":[',
    BrightnessMultApplied, finalExposure, SunDir.y, NightK, FinalFog, cc.clear, cc.clouds, cc.cloudsDensity, cc.rain, cc.wetness, NoctisMood.twilight,
    CloudsLightColor.r, CloudsLightColor.g, CloudsLightColor.b, LightPollutionColor.r, LightPollutionColor.g, LightPollutionColor.b,
    params.tonemapGamma, tostring(UseGammaFix), tostring(Sim.isFocusedOnInterior), NoctisUniforms.gNrWhite.w, ac.getAutoExposure())
  probeCanvas:updateWithShader({
    textures = {txInput = 'dynamic::pp::hdr'},
    shader = [[float main(PS_IN pin) {
      int2 p = int2(pin.PosH.xy);
      float3 c = txInput.SampleLevel(samPointClamp, float2((p.x / 3 + 0.5) / 96, (p.y + 0.5) / 54), 0).rgb;
      return p.x % 3 == 0 ? c.r : p.x % 3 == 1 ? c.g : c.b;
    }]]
  })
  probeCanvas:accessData(function (err, data)
    if not data then ac.log('Noctis probe: '..tostring(err)) return end
    local t = {}
    for y = 0, 53 do for x = 0, 287 do t[#t + 1] = string.format('%.5g', data:floatValue(x, y)) end end
    data:dispose()
    io.save(@OUT@..'/frame'..index..'.json', head..table.concat(t, ',')..']}')
    ac.log('Noctis probe: frame '..index)
  end)
end
'''.replace('@VARIANTS@', variants).replace('@FRAMES@', str(frames)).replace('@GAP@', str(gap)).replace('@OUT@', "'%s'" % out.replace('\\', '/'))

original = open(TARGET, 'rb').read()
shutil.copyfile(TARGET, os.path.join(out, 'original.lua'))
text = original.decode('utf-8')
hook = '  render.fullscreenPass(data.pass2Params)'
assert text.count(hook) == 1 and 'NoctisProbe' not in text
text = text.replace('ac.onPostProcessing(function (params', PROBE + '\nac.onPostProcessing(function (params', 1)
text = text.replace(hook, '  if mainPass then NoctisProbe(params, finalExposure) end\n' + hook)
try:
    with open(TARGET, 'wb') as f: f.write(text.encode('utf-8'))
    end = time.time() + 20 + frames * (gap + 1)
    while time.time() < end and len(glob.glob(out + '/frame*.json')) < frames: time.sleep(1)
finally:
    with open(TARGET, 'wb') as f: f.write(original)
print('restored', open(TARGET, 'rb').read() == original, sorted(os.path.basename(f) for f in glob.glob(out + '/*.json')))
