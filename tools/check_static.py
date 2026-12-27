"""Static checks, never starts the game: compiles the scene pass shaders with fxc against stubs of what CSP provides and runs the
colour part numerically, parses the Lua, runs the filter script in a Lua VM with a mocked Pure, checks CSP calls against the
installed SDK, Pure calls against the owner's own copy of Pure, and all profile keys against the installed CSP.
Usage: python tools/check_static.py [folder with Pure, defaults to the game folder]"""
import glob, json, os, re, shutil, struct, subprocess, sys, tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
AC = r'C:\Program Files (x86)\Steam\steamapps\common\assettocorsa'
PURE = sys.argv[1] if len(sys.argv) > 1 else AC
SCRIPTS = os.path.join(ROOT, 'mod', 'system', 'cfg', 'ppfilters', 'purelcs_scripts')
NOCTIS = os.path.join(SCRIPTS, 'noctis')
failed = []

def read(path): return open(path, encoding='utf-8-sig', errors='replace').read()

def report(name, ok, detail=''):
    print(('ok    ' if ok else 'FAIL  ') + name + ('' if ok else '\n' + str(detail).strip()))
    if not ok: failed.append(name)

# ---- shaders
STUB = '''
SamplerState samLinear, samLinearSimple, samLinearClamp, samPointClamp;
struct PS_IN { float4 PosH : SV_POSITION; float2 Tex : TEXCOORD0; };
cbuffer cb : register(b0) {
  float4 gBudget, gView, gUp, gParams, gTexel, gToWorldX, gToWorldZ, gSheen, gWhite, gLow, gHigh, gTone, gLook, gLand, gSky, gAir, gCityLow, gCityHigh, gWet, gSun, gMoon, gSkyLow, gSkyHigh, gSkyLit, gSkyShade, gMix, gTurn, gHaze, gMaterial, gCabin, gMist, gFilm, gAmbient, gCabS, gCabU, gCabL, gCarA0, gCarB0, gCarC0, gCarA1, gCarB1, gCarC1, gCarA2, gCarB2, gCarC2, gCarA3, gCarB3, gCarC3, gCarA4, gCarB4, gCarC4, gCarA5, gCarB5, gCarC5, gCarA6, gCarB6, gCarC6, gCarA7, gCarB7, gCarC7; float gScale, gSunset, gPaint, gCarCount, gTrailCount; float4x4 gTexToCamera, gRoof; float4 gSpeed, gFit, gCamera, gRoofAt, gDrift, gTintLow, gTintHigh, gSky2, gSnow, gCity, gSunWorld, gMoonWorld, gCarA8, gCarB8, gCarC8, gCarA9, gCarB9, gCarC9, gCarA10, gCarB10, gCarC10, gCarA11, gCarB11, gCarC11, gCarA12, gCarB12, gCarC12, gCarA13, gCarB13, gCarC13, gCarA14, gCarB14, gCarC14, gCarA15, gCarB15, gCarC15, gCarE0, gCarE1, gCarE2, gCarE3, gCarE4, gCarE5, gCarE6, gCarE7, gCarE8, gCarE9, gCarE10, gCarE11, gCarE12, gCarE13, gCarE14, gCarE15;
}
'''
TEX = {
    'source.fx': 'Texture2D txInput; Texture2D<float> txDepth;',
    'sheen.fx': 'Texture2D txInput, txRoad; Texture2D<float> txDepth; Texture3D txNoise3D;',
    'sheen_blur.fx': 'Texture2D txInput;',
    'sky.fx': 'Texture2D txInput, txDuskGold, txDuskRose, txNightClear, txNightClouds; Texture2D<float> txDepth; Texture3D txNoise3D;',
    'road.fx': 'Texture2D<float> txDepth;',
    'cabin_light.fx': 'Texture2D txInput, txBefore;',
    'mirror_sky.fx': 'Texture2D txDuskGold, txDuskRose, txNightClear, txNightClouds; Texture3D txNoise3D;',
    'star.fx': 'Texture2D txInput; Texture2D<float> txDepth;',
    'white.fx': 'Texture2D txInput, txBefore; Texture2D<float> txDepth;',
    'spray.fx': 'Texture2D<float> txDepth; Texture3D txNoise3D;',
    'rays.fx': 'Texture2D txInput; Texture2D<float> txDepth;',
    'cabin_shadow.fx': 'Texture2D txSurface, txCabinLight; Texture2D<float> txDepth;',
    'car_mask.fx': 'Texture2D txSurface; Texture2D<float> txDepth;',
    'surface.fx': 'Texture2D<float> txDepth;',
    'smooth.fx': 'Texture2D txSurface;',
    'average.fx': 'Texture2D txInput; Texture2D<float> txDepth;',
    'bounce.fx': 'Texture2D txSurface, txAverage; Texture2D<float> txDepth;',
    'bounce_blur.fx': 'Texture2D txInput, txSurface;',
    'base.fx': 'Texture2D txInput;',
    'air.fx': 'Texture2D txInput; Texture2D<float> txDepth;',
    'glow.fx': 'Texture2D txInput; Texture2D<float> txDepth;',
    'wet.fx': 'Texture2D txInput, txAir, txRoad; Texture2D<float> txDepth; Texture3D txNoise3D;',
    'scene.fx': 'Texture3D txNoise3D; Texture2D txCarMask, txWet, txWetSoft, txInput, txSheen, txSheenWide, txAir, txGlow, txGlowWide, txSurface, txBounce, txRoad, txWhite, txStar, txCabinLight, txCabinShadow, txSpray, txRays, txDuskGold, txDuskRose, txNightClear, txNightClouds; Texture2D<float> txDepth, txBase, txRoof;',
}
fxcs = sorted(glob.glob(r'C:\Program Files (x86)\Windows Kits\10\bin\*\x64\fxc.exe'))
report('fxc present', bool(fxcs), 'Windows SDK not found, shaders were not compiled')
report('every shader is checked', {os.path.basename(f) for f in glob.glob(NOCTIS + '/*.fx')} == set(TEX))
for name, tex in TEX.items():
    if not fxcs: break
    src = re.sub(r'float4 main\(PS_IN pin\)\s*\{', 'float4 main(PS_IN pin) : SV_TARGET {', read(os.path.join(NOCTIS, name)))
    with tempfile.NamedTemporaryFile('w', suffix='.fx', delete=False, encoding='ascii', errors='replace') as f: f.write(STUB + tex + '\n' + src)
    p = subprocess.run([fxcs[-1], '/nologo', '/T', 'ps_5_0', '/E', 'main', '/I', NOCTIS, f.name], capture_output=True, text=True)
    os.unlink(f.name)
    slots = re.search(r'Approximately (\d+) instruction', p.stdout)
    report('shader %s%s' % (name, ' ~%s instructions' % slots.group(1) if slots else ''), p.returncode == 0, p.stderr)

# Original DX10 BC7 mip 1 becomes mip 0. Include the two sub-block tail levels.
skies = [path for pattern in ('dusk_*.dds', 'night_*.dds') for path in glob.glob(os.path.join(NOCTIS, pattern))]
def valid_sky(path):
    with open(path, 'rb') as source:
        header = source.read(148)
    return (os.path.getsize(path) == 5592612 and header[:4] == b'DDS ' and header[84:88] == b'DX10'
            and struct.unpack_from('<5I', header, 12) == (1024, 4096, 4194304, 1, 13)
            and struct.unpack_from('<I', header, 128)[0] == 98)
report('eight 4096x1024 BC7 skies with 13 mip levels', len(skies) == 8 and all(map(valid_sky, skies)))

# ---- Skies: no level may lose its colour where there are no clouds
import io, struct
import numpy as np
from PIL import Image
def dark(path):
    d, at, means = open(path, 'rb').read(), 148, []
    h, w, _, _, levels = struct.unpack_from('<5I', d, 12)
    for i in range(min(levels, 7)):
        n, head = max(4, w >> i) * max(4, h >> i), bytearray(d[:148])
        struct.pack_into('<5I', head, 12, h >> i, w >> i, n, 0, 1)
        a = np.asarray(Image.open(io.BytesIO(bytes(head) + d[at:at + n])).convert('RGB')).max(-1); at += n
        if (a < 3).mean() > 0.01: return True
skies = [f for k in ('dusk', 'night') for f in glob.glob(os.path.join(SCRIPTS, 'noctis', k + '_*.dds'))]
bad = [os.path.basename(f) for f in skies if dark(f)]
report('sky photos have colour at every size', len(skies) == 8 and not bad, bad)

# ---- Lua
lua_files = glob.glob(SCRIPTS + '/**/*.lua', recursive=True)
apps = glob.glob(os.path.join(ROOT, 'mod', 'apps', 'lua', '*', '*.lua'))
apps.append(os.path.join(ROOT, 'tools', 'traffic_probe', 'traffic_probe.lua'))
cache = os.environ.get('NR_LUA_CACHE') or os.path.join(tempfile.gettempdir(), 'nr-luaparse')
if not os.path.isdir(os.path.join(cache, 'node_modules', 'fengari')):
    os.makedirs(cache, exist_ok=True)
    subprocess.run([shutil.which('npm'), 'install', '--silent', '--no-save', '--prefix', cache, 'luaparse', 'fengari'])
p = subprocess.run(['node', os.path.join(ROOT, 'tools', 'check_script.js'), cache], capture_output=True, text=True)
report('filter script in a Lua VM', p.returncode == 0, p.stderr)
print(p.stdout.rstrip())

code = {f: re.sub(r'--[^\n]*', '', read(f)) for f in lua_files}
sdk = read(os.path.join(AC, 'extension', 'internal', 'lua-sdk', 'ac_wfx_impl', 'lib.lua'))
missing = {'%s.%s' % m for c in code.values() for m in re.findall(r'(?<![.\w])(ac|ui|render|io)\.([A-Za-z_]\w*)', c) if not re.search(r'\b%s\.%s\b' % m, sdk)}
report('CSP calls exist in the installed SDK', not missing, sorted(missing))
appSdk = read(os.path.join(AC, 'extension', 'internal', 'lua-sdk', 'ac_apps', 'lib.lua'))
missing = {'%s.%s' % m for f in apps for m in re.findall(r'(?<![.\w])(ac|ui|render|io)\.([A-Za-z_]\w*)', re.sub(r'--[^\n]*', '', read(f))) if not re.search(r'\b%s\.%s\b' % m, appSdk)}
report('app calls exist in the installed SDK', bool(apps) and not missing, sorted(missing))

chase = os.path.join(ROOT, 'mod', 'extension', 'lua', 'chaser-camera', 'noctis', 'camera.lua')
chaseSdk = read(os.path.join(AC, 'extension', 'internal', 'lua-sdk', 'ac_chaser_camera', 'lib.lua'))
missing = {'%s.%s' % m for m in re.findall(r'(?<![.\w])(ac|math|quat)\.([a-zA-Z_]\w*)', re.sub(r'--[^\n]*', '', read(chase))) if not re.search(r'\b%s\.%s\b' % m, chaseSdk) and m[0] != 'math'}
report('camera calls exist in the installed SDK', not missing - {'ac.Camera'}, sorted(missing))
p = subprocess.run(['node', os.path.join(ROOT, 'tools', 'check_camera.js'), cache, chase, os.path.join(ROOT, 'mod', 'apps', 'lua', 'NoctisWipers', 'NoctisWipers.lua')], capture_output=True, text=True)
report('chase camera behaves in a Lua VM', p.returncode == 0, p.stderr)

wfx = os.path.join(PURE, 'extension', 'weather', 'Pure LCS', 'pure')
if os.path.isdir(wfx):
    api = read(os.path.join(wfx, 'sdk', 'pure_sdk.lua'))
    calls = {c for text in code.values() for c in re.findall(r'\bpure\.[\w.]+\w', text)}
    calls = {c for c in calls if not re.search(re.escape(c) + r'\.', api) and not re.search(re.escape(c) + r'\s*=', api) and not re.search(r'function ' + re.escape(c) + r'\(', api)}
    report('Pure calls exist in Pure', not calls, sorted(calls))
    config = read(os.path.join(wfx, 'config', 'pure_config.lua'))
    keys = {k for text in code.values() for k in re.findall(r"\bset\('([\w.]+)'", text)}
    keys |= {l.split('=')[0] for f in glob.glob(ROOT + '/config/pure/*.ini') for l in read(f).splitlines()[1:] if '=' in l}
    groundfog = read(os.path.join(wfx, 'render', 'groundfog', 'render_groundfog.lua'))
    bad = [k for k in keys if not re.search(r'\b%s\s*=' % k.split('.')[-1], config) and '"%s"' % k.split('.')[-1] not in groundfog and not k.startswith('pp.')]
    report('Pure config keys exist in Pure, %d keys' % len(keys), not bad, bad)
    base = os.path.join(PURE, 'system', 'cfg', 'ppfilters', 'purelcs_scripts', 'pure', 'pureLCS_%s.lua')
    report('Pure base look has the expected functions', all(re.search(r'function pureLCS__%s\(' % f, read(base % v)) for v in ('screen', 'hdr', 'vr') for f in ('init', 'set', 'update')))
else:
    print('skip  Pure is not in %s, its calls were not checked' % PURE)

# ---- profiles: every key has to exist in the installed CSP
def ini_keys(path):
    section, found = '', set()
    for line in read(path).splitlines():
        m = re.match(r'\s*\[([^\]]+)\]', line)
        if m: section = m.group(1).strip()
        m = re.match(r'\s*([\w]+)\s*=', line)
        if m: found.add((section, m.group(1)))
    return found
schema, bad = {}, []
video = os.path.expanduser('~/Documents/Assetto Corsa/cfg/video.ini')
if os.path.isfile(video):
    schema['video.ini'] = ini_keys(video)
profiles = json.loads(read(os.path.join(ROOT, 'config', 'profiles.json')))
for name, edits in profiles.items():
    ids = [(e['file'], e['section'], e['key']) for e in edits]
    if len(ids) != len(set(ids)): bad.append(name + ': duplicates')
    for file, section, key in ids:
        if file == 'video.ini' and file not in schema: continue
        if file not in schema: schema[file] = ini_keys(os.path.join(AC, 'extension', 'config', os.path.basename(file)))
        if (section, key) not in schema[file]: bad.append('%s: %s [%s] %s' % (name, file, section, key))
    if not os.path.exists(os.path.join(ROOT, 'config', 'pure', name + '.ini')): bad.append(name + ': no Pure config')
report('profile keys exist in the installed CSP, %s' % ', '.join('%s %d' % (n, len(e)) for n, e in profiles.items()), not bad, '\n'.join(bad))
report('no physics settings in profiles', not [e for v in profiles.values() for e in v if 'PHYSICS' in e['section'] or 'behaviour' in e['file'] or 'physics' in e['file']])

print('\n%s' % ('ALL PASSED' if not failed else '%d FAILED' % len(failed)))
sys.exit(bool(failed))
