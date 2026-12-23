"""Offline prototype of the scene effects (road sheen, light in haze, source halos, local contrast) on frames saved by
capture_frame.py. Mirrors shaders/noctis_sheen.fx, noctis_wide.fx and the effect part of pp_final.fx.
Usage: python tools/preview_scene.py <capture folder>    writes capN_before.png and capN_after.png"""
import glob, json, os, struct, sys
import numpy as np
from PIL import Image
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import preview_grade as pg
import preview_clouds as pc
from preview_grade import LUMA, lerp, sat, smooth

def load(path):
    b = open(path, 'rb').read(); h, w = struct.unpack('<II', b[12:20])
    a = np.frombuffer(b[148:148 + w * h * 16] if b[84:88] == b'DX10' else b[128:128 + w * h * 16], '<f4').reshape(h, w, 4)
    return np.nan_to_num(a[..., :3] * 45), a[..., 3], json.load(open(path[:-3] + 'json'))

def blur(a, s):
    r = int(s * 2.5) + 1; k = np.exp(-.5 * (np.arange(-r, r + 1) / s) ** 2); k /= k.sum()
    for ax in (0, 1):
        p = [(0, 0)] * a.ndim; p[ax] = (r, r); q = np.pad(a, p, 'edge')
        a = sum(w * np.take(q, np.arange(i, i + a.shape[ax]), ax) for i, w in enumerate(k))
    return a
def half(a): return (a[::2, ::2] + a[1::2, ::2] + a[::2, 1::2] + a[1::2, 1::2]) / 4
def resize(a, h, w):
    y = np.clip((np.arange(h) + .5) * a.shape[0] / h - .5, 0, a.shape[0] - 1); x = np.clip((np.arange(w) + .5) * a.shape[1] / w - .5, 0, a.shape[1] - 1)
    y0, x0 = y.astype(int), x.astype(int); y1, x1 = np.minimum(y0 + 1, a.shape[0] - 1), np.minimum(x0 + 1, a.shape[1] - 1)
    fy, fx = (y - y0)[:, None, None], (x - x0)[None, :, None]
    return lerp(lerp(a[y0][:, x0], a[y0][:, x1], fx), lerp(a[y1][:, x0], a[y1][:, x1], fx), fy)
def fetch(a, u, v):
    h, w = a.shape[:2]; return a[np.clip((v * h).astype(int), 0, h - 1), np.clip((u * w).astype(int), 0, w - 1)]

CAP, ROUGH = 30., .042

def geometry(z, d, size=None):
    """View directions, positions and up vector for a depth buffer, or for a subsampled one."""
    h, w = z.shape; t = np.tan(d['fov'] / 2)
    u, v = np.meshgrid((np.arange(w) + .5) / w, (np.arange(h) + .5) / h)
    V = np.stack([(u * 2 - 1) * t * w / h, (1 - v * 2) * t, np.ones_like(u)], -1)
    return V, V * np.minimum(z, 1e4)[..., None], np.array([d['side'][1], d['up'][1], d['look'][1]])

def road_mask(z, d):
    """Per pixel test for asphalt. Level, truly flat (all four neighbours in one plane, which drops outlines of objects) and not
    raised: around a car roof or a barrier the ground next to it is lower, around a road it is not."""
    h, w = z.shape; V, P, up = geometry(z, d); t = np.tan(d['fov'] / 2)
    l, r_, t_, b = np.roll(P, 1, 1), np.roll(P, -1, 1), np.roll(P, 1, 0), np.roll(P, -1, 0)
    n = np.cross(r_ - l, b - t_); n /= np.maximum(np.linalg.norm(n, axis=-1, keepdims=True), 1e-12)
    n = n * np.where(n @ up < 0, -1, 1)[..., None]
    bend = np.maximum.reduce([np.abs(((q - P) * n).sum(-1)) for q in (l, r_, t_, b)])
    m = smooth(.95, .99, np.abs(n @ up)) * (z > 3.5) * (1 - smooth(140, 280, z)) * (P @ up < .06 * z - .5) * ((P * n).sum(-1) < -.2) * (1 - sat((bend - .05 - .003 * z) / (.05 + .003 * z)))
    side = np.array([1., 0, 0]) - up * up[0]; side /= np.linalg.norm(side); back = -(np.array([0, 0, 1.]) - up * up[2]); back /= np.linalg.norm(back)
    for o in (side * 1.2, side * -1.2, side * 2.6, side * -2.6, back * 1.2, back * 2.6):
        q = P + o; zz = np.maximum(q[..., 2], .1); u = q[..., 0] / (zz * t * w / h) * .5 + .5; v = .5 - q[..., 1] / (zz * t) * .5
        ok = (u > 0) & (u < 1) & (v > 0) & (v < 1) & (q[..., 2] > 1); sz = fetch(z, u, v); ok &= sz > 3.5
        S = np.stack([(u * 2 - 1) * t * w / h, (1 - v * 2) * t, np.ones_like(u)], -1) * np.minimum(sz, 1e4)[..., None]
        m = m * np.where(ok, 1 - sat((((P - S) * n).sum(-1) - .25 - .004 * z) / .2), 1)
    return m

def world(P, d): return P @ np.array([d['side'], d['up'], d['look']]) + np.array(d['pos'])
def damp(P, d):
    """Where asphalt still holds water: large irregular patches with finer breakup, stretched along the road a bit."""
    w = world(P, d); a = pc.sample(np.stack([w[..., 0] / 46, w[..., 2] * 0 + .3, w[..., 2] / 46], -1), 3); b = pc.sample(np.stack([w[..., 0] / 9, w[..., 2] * 0 + .6, w[..., 2] / 9], -1), 0)
    return smooth(.46, .66, a * .7 + b * .3)

def sheen(c, z, d, wet=0):
    """Light gathered along the screen column above each road pixel, weighted with the slope an asphalt facet needs to mirror it
    to the camera. Integrates every row, so small lamps are never missed and there is no noise. 640x360, a quarter of 1440p."""
    c = np.minimum(c, CAP); lum = c @ LUMA; H, W = z.shape; h, w = H // 2, W // 2
    q = lambda a: a.reshape((h, 2, w, 2) + a.shape[2:]).swapaxes(1, 2).reshape((h, w, 4) + a.shape[2:])
    pick = q(lum).argmax(2)[..., None]                                     # depth of the brightest part, so lamps keep their place
    src, sz, zr = q(c).mean(2), np.take_along_axis(q(z), pick, 2)[..., 0], z[::2, ::2]
    t = np.tan(d['fov'] / 2); asp = W / H
    u, v = np.meshgrid((np.arange(w) + .5) / w, (np.arange(h) + .5) / h)
    V = np.stack([(u * 2 - 1) * t * asp, (1 - v * 2) * t, np.ones_like(u)], -1)
    P = V * np.minimum(zr, 1e4)[..., None]; Q = V * np.minimum(sz, 3000)[..., None]
    up = np.array([d['side'][1], d['up'][1], d['look'][1]])
    full = road_mask(z, d); mask = np.maximum.reduce([full[a::2, b_::2] for a in (0, 1) for b_ in (0, 1)])
    view = V / np.linalg.norm(V, axis=-1, keepdims=True)
    # Real slope of the road, from a wide baseline to keep streaks steady
    nn = np.cross(np.roll(P, -1, 1) - np.roll(P, 1, 1), np.roll(P, -1, 0) - np.roll(P, 1, 0)); nn /= np.maximum(np.linalg.norm(nn, axis=-1, keepdims=True), 1e-12)
    nn *= np.where(nn @ up < 0, -1, 1)[..., None]; nn = np.where((nn @ up > .97)[..., None], nn, up)
    vn = (view * nn).sum(-1); fres = .03 + .97 * (1 - sat(-vn)) ** 5
    fwd = view - vn[..., None] * nn; fwd /= np.linalg.norm(fwd, axis=-1, keepdims=True)
    pool = damp(P, d); R = ROUGH * (1 - .55 * wet) * (1 - .68 * pool); fres = fres * (.55 + 1.1 * pool); out = np.zeros_like(src)
    ys, xs = np.nonzero(mask > .01); acc = np.zeros((len(ys), 3)); N = nn[ys, xs]; rough = R[ys, xs]
    for k in range(1, h):
        yy = ys - k; ok = yy >= 0; yy = np.maximum(yy, 0)
        L = Q[yy, xs] - P[ys, xs]; L /= np.maximum(np.linalg.norm(L, axis=-1, keepdims=True), 1e-6)
        half_ = L - view[ys, xs]; hu = (half_ * N).sum(-1)
        slope = (half_ * fwd[ys, xs]).sum(-1) / np.maximum(hu, 1e-4)
        ok &= (sz[yy, xs] > 3.5) & (hu > 1e-3) & ((L * N).sum(-1) > 0)
        # How much of slope one row covers, for an object at that depth
        L2 = Q[yy, xs] + np.array([0, 2 * t / h, 0]) * np.minimum(sz[yy, xs], 3000)[:, None] - P[ys, xs]; L2 /= np.maximum(np.linalg.norm(L2, axis=-1, keepdims=True), 1e-6)
        h2 = L2 - view[ys, xs]; step = np.minimum(np.abs((h2 * fwd[ys, xs]).sum(-1) / np.maximum((h2 * N).sum(-1), 1e-4) - slope), rough)
        acc += src[yy, xs] * (np.exp(-.5 * (slope / rough) ** 2) * step * ok / (rough * 2.5066))[:, None]
    out[ys, xs] = acc * fres[ys, xs][:, None]
    k = np.exp(-.5 * (np.arange(-8, 9) / 2.1) ** 2)                        # asphalt scatters sideways as well, just less
    m = (mask > .01) * 1.; num = sum(w_ * np.roll(out, i - 8, 1) for i, w_ in enumerate(k)); den = sum(w_ * np.roll(m, i - 8, 1) for i, w_ in enumerate(k))
    return num / np.maximum(den, 1e-3)[..., None] * m[..., None], mask

def effects(c, z, d, p):
    h, w = z.shape; night, tw = d['night'], d['twilight']
    s, mask = sheen(c, z, d); weight = resize((mask > .01)[..., None] * 1., h, w)
    c = c + resize(s, h, w) / np.maximum(weight, .1) * road_mask(z, d)[..., None] * p['sheen']
    # Halos: only what is brighter than a lit surface could be
    T = p['threshold']; lum = (c @ LUMA)[..., None]; src = np.minimum(c, 400) * sat(1 - T / np.maximum(lum, 1e-6))
    lev, glow, a = [], 0, half(half(src))
    for i in range(6): lev.append(a); a = half(a[:a.shape[0] // 2 * 2, :a.shape[1] // 2 * 2])
    glow = sum(resize(blur(l, 1.2), h, w) for l in lev)
    # Wide light field outside of the cabin, for haze
    q = half(half(np.where((z > 3.5)[..., None], np.minimum(c, mood(d, 30, 16, 12)), 0))); wq = half(half((z > 3.5)[..., None] * 1.))
    wide = resize(blur(q, 14) / np.maximum(blur(wq, 14), .15), h, w)
    wide = lerp((wide @ LUMA)[..., None], wide, .6)
    air = (1 - np.exp(-np.minimum(z, 900) / p['haze']))[..., None] * (z > 3.5)[..., None]
    c = lerp(c, wide * p['scatter'], air * p['air']) + glow * p['glow'] * np.where(z > 3.5, 1, p['cabin'])[..., None]
    # Local contrast in stops
    L = np.log2((c @ LUMA)[..., None] + 1e-3); B = resize(blur(half(half(L)), 9), h, w)
    return c * 2 ** (np.clip(L - B, -1.5, 1.5) * p['local'])

SHEEN = float(os.environ.get('SHEEN', 1.0))
def mood(d, day, tw, night): return lerp(lerp(day, night, d['night'] ** 2), tw, d['twilight'])
def params(d): return dict(sheen=mood(d, .02, .1, SHEEN), threshold=2 ** mood(d, 4.6, 2.6, .58), haze=mood(d, 3000., 1300., 600.),
    air=mood(d, .25, .38, .42), scatter=mood(d, 1, .85, .6), glow=mood(d, .0008, .003, .0045), cabin=.12, local=.2)
OLD_NIGHT = dict(sheen=.75, threshold=1.5, haze=600., air=.42, scatter=.6, glow=.0045, cabin=.12, local=.2)

if __name__ == '__main__':
    only = sys.argv[2].split(',') if len(sys.argv) > 2 else None; cover = float(os.environ.get('COVER', .5))
    for f in sorted(glob.glob(sys.argv[1] + '/cap*.dds')):
        if only and os.path.basename(f)[3:-4] not in only: continue
        c, z, d = load(f)
        if 'SUN' in os.environ:                                                # pretend it is later: dimmer, cooler ground under the same scene
            sy = float(os.environ['SUN']); late = sat((d['sunY'] - sy) / .16); d = dict(d, sunY=sy, night=float(sat((.05 - sy) / .25)), twilight=float(.9 * sat((.24 - sy) / .19) * sat((sy + .17) / .12)))
            c = np.where((z < 1e5)[..., None], c * lerp(1, np.array([.36, .31, .34]), late), c)
        G = lambda x, sky=None: Image.fromarray((np.clip(pg.grade(x, d, .66, .56, (1.2, .96, 9, .18, .18), z, sky), 0, 1) * 255).astype('uint8'))
        pg.NEW = False; G(c).save(f[:-4] + '_before.png'); pg.NEW = True
        V, P, up = geometry(z, d); far = (z > 1e5) * 1.; D = V[::3, ::3] @ np.array([d['side'], d['up'], d['look']]); D /= np.linalg.norm(D, axis=-1, keepdims=True)
        yaw = np.arctan2(d['look'][0], d['look'][2]) + float(os.environ.get('YAW', .7)); el = d['sunY']; sd = np.array([np.sin(yaw) * np.sqrt(1 - el * el), el, np.cos(yaw) * np.sqrt(1 - el * el)])
        s_ = resize(pc.sky_for(D, d, sd, cover), *z.shape); c = np.where(far[..., None] > 0, s_, c)
        if d['night'] < .5:                                                    # sunlight without its yellow cast, sunlit parts only
            lit = smooth(.15, .7, (c @ LUMA))[..., None] * (1 - far[..., None]); c = c * lerp(1, np.array([.90, 1.0, 1.42]), lit * sat(d['sunY'] * 3) * (1 - pc.dusk_weight(d['sunY'])))
        G(effects(c, z, d, params(d)), far).save(f[:-4] + os.environ.get('OUT', '_after') + '.png'); print(os.path.basename(f))
