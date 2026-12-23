"""Static checks: compiles the edited shaders with fxc against stubs of what CSP provides, parses all Lua, checks that
ac.* / ui.* calls exist in the installed SDK, and verifies the film grade numerically. Never starts the game.
Usage: python tools/check_static.py"""
import glob, math, os, re, shutil, subprocess, sys, tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
WFX = os.path.join(ROOT, 'mod', 'extension', 'weather', 'noctis_realism')
APP = os.path.join(ROOT, 'mod', 'apps', 'lua', 'NoctisRealism')
SDK = r'C:\Program Files (x86)\Steam\steamapps\common\assettocorsa\extension\internal\lua-sdk'
failed = []

def report(name, ok, detail=''):
    print(('ok    ' if ok else 'FAIL  ') + name + ('' if ok else '\n' + detail.strip()))
    if not ok: failed.append(name)

# ---- shaders
STUB = '''
SamplerState samLinear, samLinearSimple, samLinearClamp, samLinearBorder0, samPointClamp;
struct PS_IN { float4 PosH : SV_POSITION; float2 Tex : TEXCOORD0; float3 PosC : TEXCOORD1;
  float4 ApplyFog(float4 c) { return c; } float3 GetDithering() { return 0; } };
Texture2D<float4> txNoise;
cbuffer cb : register(b0) {
  float4 gNrWhite, gNrCurve, gNrTone, gNrLook, gNrShadowTint, gNrHighlightTint, gNrResponse, gNrResponse2, gNrAir, gNrSheen, gNrView, gNrUp, gView, gUp, gParams, gTexel; float gThreshold; float2 gTexSizeInv;
  float4x4 gMatHDR, gMatLDR, gTexToCamera; float4 gMappingData;
  float gColorGrading, gVignette, gExposure, gGamma, gMappingFactor, gGlareLuminance, gLensDistortion, gLensDistortionRoundness,
    gLensDistortionSmoothness, gTime, gGammaFixBrightnessOffset, gDirty, gFilmGrain, gWindMix;
  float2 gVignetteRatio, gSunPosition, gChromaticAberrationLateral, gChromaticAberrationUniform, gWindOffset, gMaskOffset,
    gWindShift00, gWindShift01, gWindShift10, gWindShift11, gWindShiftAlt00, gWindShiftAlt01, gWindShiftAlt10, gWindShiftAlt11;
  float4 gToWorldX, gToWorldZ, gGlow, gOffset, gDusk; float3 gDuskLow, gDuskAway, gDuskMid, gDuskTop, gSunColor, gCameraPosition, gSunDir, gAmbientTop, gAmbientBottom; float gCover, gMix, gOpacity, gBrightness;
}
'''
TEX = {
    'pp_final.fx': 'Texture2D txInput, txBlur2, txDirty, txGrain; Texture2D txSheen, txAir; Texture2D<float> txMask, txSunRaysMask, txDepth, txLocalBase; Texture3D txColorGrading;',
    'pp_virtual_mirror.fx': 'Texture2D txInput;',
    'noctis_clouds.fx': 'Texture3D txNoise3D;',
    'noctis_clouds_apply.fx': 'Texture2D txPrevious, txCurrent;',
    'noctis_sheen.fx': 'Texture2D txInput; Texture2D<float> txDepth; Texture3D txNoise3D;',
    'noctis_sheen_blur.fx': 'Texture2D txInput;',
    'noctis_source.fx': 'Texture2D txInput; Texture2D<float> txDepth;',
    'noctis_wide.fx': 'Texture2D txInput; Texture2D<float> txDepth;',
    'pp_bloom_downsample.fx': 'Texture2D txInput; Texture2D<float> txLimit;',
}
FEATURES = ['SUN_RAYS', 'GLARE', 'COLOR_GRADING', 'VIGNETTE', 'LENS_DISTORTION', 'CHROMATIC_ABERRATION', 'FILM_GRAIN',
            'GLARE_CHROMATIC_ABERRATION', 'LDR', 'NOCTIS', 'NOCTIS_GRADE', 'NOCTIS_EFFECTS']

def compile_shader(fxc, name, on, main_pass=1, extra=()):
    src = open(os.path.join(WFX, 'shaders', name), encoding='utf-8-sig').read()
    entry = 'main'
    if name == 'pp_virtual_mirror.fx':
        src += '\nfloat4 entry(PS_IN pin) : SV_TARGET { return main(txInput.SampleLevel(samLinear, pin.Tex, 0), pin.Tex); }'
        entry = 'entry'
    else:
        src = re.sub(r'float4 main\(PS_IN pin\)\s*\{', 'float4 main(PS_IN pin) : SV_TARGET {', src)
    with tempfile.NamedTemporaryFile('w', suffix='.fx', delete=False, encoding='ascii', errors='replace') as f:
        f.write(STUB + TEX[name] + '\n' + src)
    args = [fxc, '/nologo', '/T', 'ps_5_0', '/E', entry, '/I', os.path.join(WFX, 'shaders'), '/D', 'TONEMAP_FN=2',
            '/D', 'USE_LINEAR_COLOR_SPACE=1', '/D', 'MAIN_PASS=%d' % main_pass]
    for e in extra: args += ['/D', e]
    for f_ in FEATURES: args += ['/D', 'FEATURE_USE_%s=%d' % (f_, 1 if f_ in on else 0)]
    p = subprocess.run(args + [f.name], capture_output=True, text=True)
    os.unlink(f.name)
    slots = re.search(r'Approximately (\d+) instruction', p.stdout)
    report('shader %s [%s]%s' % (name, '+'.join([*on, *extra]) or 'none', ' ~%s instructions' % slots.group(1) if slots else ''),
           p.returncode == 0, p.stderr)

fxcs = sorted(glob.glob(r'C:\Program Files (x86)\Windows Kits\10\bin\*\x64\fxc.exe'))
if fxcs:
    live = ['SUN_RAYS', 'GLARE', 'LDR', 'NOCTIS']
    for shader in ('pp_final.fx', 'pp_virtual_mirror.fx'):
        for on in (live + ['NOCTIS_GRADE', 'NOCTIS_EFFECTS'], live + ['NOCTIS_GRADE'], live, ['LDR'], FEATURES):
            compile_shader(fxcs[-1], shader, on)
    for shader in ('noctis_clouds.fx', 'noctis_clouds_apply.fx'): compile_shader(fxcs[-1], shader, [])
    for shader in ('noctis_source.fx', 'noctis_sheen.fx', 'noctis_sheen_blur.fx'): compile_shader(fxcs[-1], shader, [])
    for mode in (0, 1): compile_shader(fxcs[-1], 'noctis_wide.fx', [], extra=['MODE=%d' % mode])
    for extra in (['PASS_INDEX=1', 'NOCTIS=1'], ['PASS_INDEX=1'], []): compile_shader(fxcs[-1], 'pp_bloom_downsample.fx', [], extra=extra)
else:
    report('fxc present', False, 'Windows SDK not found, shaders were not compiled')

# ---- Lua
lua_files = glob.glob(WFX + '/**/*.lua', recursive=True) + glob.glob(APP + '/**/*.lua', recursive=True)
js = '''const p=require(process.argv[1]),fs=require('fs');let bad=0;
for(const f of process.argv.slice(2)){try{p.parse(fs.readFileSync(f,'utf8').replace(/^\\uFEFF/,''),{luaVersion:'LuaJIT'})}
catch(e){bad=1;console.log(f+': '+e.message)}}process.exit(bad)'''
cache = os.path.join(tempfile.gettempdir(), 'nr-luaparse')
if not os.path.isdir(os.path.join(cache, 'node_modules', 'fengari')):
    os.makedirs(cache, exist_ok=True)
    subprocess.run([shutil.which('npm'), 'install', '--silent', '--no-save', '--prefix', cache, 'luaparse', 'fengari'])
p = subprocess.run(['node', '-e', js, os.path.join(cache, 'node_modules', 'luaparse')] + lua_files, capture_output=True, text=True)
report('Lua syntax, %d files' % len(lua_files), p.returncode == 0, p.stdout + p.stderr)

p = subprocess.run(['node', os.path.join(ROOT, 'tools', 'check_state.js'), cache], capture_output=True, text=True)
report('look state in a Lua VM', p.returncode == 0, p.stderr)
print(p.stdout.rstrip())
p = subprocess.run(['node', os.path.join(ROOT, 'tools', 'check_clouds.js'), cache], capture_output=True, text=True, cwd=ROOT)
report('cloud panorama scheduling in a Lua VM', p.returncode == 0, p.stderr)

def api_check(files, lib):
    text = open(os.path.join(SDK, lib, 'lib.lua'), encoding='utf-8', errors='replace').read()
    # Stock WeatherFX uses a few calls missing from SDK definitions, those are fine
    for f in glob.glob(os.path.join(SDK, '..', '..', 'weather', 'base', '**', '*.lua'), recursive=True):
        text += open(f, encoding='utf-8-sig').read()
    missing = set()
    for f in files:
        code = re.sub(r'--\[\[.*?\]\]', '', open(f, encoding='utf-8-sig').read(), flags=re.S)
        code = re.sub(r'--[^\n]*', '', code)
        for ns, fn in re.findall(r'\b(ac|ui|render|physics)\.([A-Za-z_]\w*)', code):
            if not re.search(r'\b%s\.%s\b' % (ns, fn), text): missing.add('%s.%s (%s)' % (ns, fn, os.path.basename(f)))
    return missing
m = api_check([f for f in lua_files if f.startswith(WFX)], 'ac_wfx_impl')
report('weather API names exist in SDK', not m, '\n'.join(sorted(m)))
m = api_check([f for f in lua_files if f.startswith(APP)], 'ac_apps')
report('app API names exist in SDK', not m, '\n'.join(sorted(m)))

# ---- shared structure has to be the same on both sides
def layout(path):
    s = open(path, encoding='utf-8-sig').read()
    return re.findall(r"key\('([^']+)'\)", s) + re.findall(r'(\w+)\s*=\s*ac\.StructItem\.(\w+)\(', s)
app_main = os.path.join(APP, 'NoctisRealism.lua')
if os.path.exists(app_main):
    a, b = layout(os.path.join(WFX, 'src', 'noctis_state.lua')), layout(app_main)
    report('shared layout matches, %d entries' % len(a), a == b, 'renderer %s\napp %s' % (a, b))

# ---- film grade, a Python mirror of noctis_grade.hlsl for neutral colours
def curve_params(a, d, hdr, mi, mo):
    ad = a * d; den = (hdr ** ad - mi ** ad) * mo
    return a, ad, (hdr ** a * mo - mi ** a) / den, (hdr ** ad * mi ** a - hdr ** a * mi ** ad * mo) / den
A, AD, B, C = curve_params(1.2, 0.96, 9, 0.18, 0.18)
T = lambda x: min(1, x ** A / (x ** AD * B + C))
def smooth(a, b, x): t = min(max((x - a) / (b - a), 0), 1); return t * t * (3 - 2 * t)
def grey(x, lift, contrast):
    x *= 1 + lift * 0.012 / (0.012 + x)
    return T(x * (x / 0.18) ** (contrast - 1))
report('curve keeps middle grey', abs(T(0.18) - 0.18) < 1e-6)
report('curve reaches white at 9', abs(T(9) - 1) < 1e-6)
xs = [2 ** (i / 16) for i in range(-16 * 14, 16 * 4)]
for lift in (0, 1.4, 6.5, 13):
    for con in (0.8, 1, 1.31):
        v = [grey(x, lift, con) for x in xs]
        report('grade is monotonic, lift %.2f contrast %.2f' % (lift, con), all(q >= p - 1e-9 for p, q in zip(v, v[1:])))

print('\n%s' % ('ALL PASSED' if not failed else '%d FAILED' % len(failed)))
sys.exit(bool(failed))
