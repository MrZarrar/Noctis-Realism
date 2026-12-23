"""Offline prototype of the scene effects (road sheen, light in haze, source halos, local contrast) on frames saved by
capture_frame.py. Mirrors shaders/noctis_sheen.fx, noctis_wide.fx and the effect part of pp_final.fx.
Usage: python tools/preview_scene.py <capture folder>    writes capN_before.png and capN_after.png"""
import glob, json, os, struct, sys
import numpy as np
from PIL import Image
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import preview_grade as pg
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

RAYS, STEPS, CAP = 5, 14, 24.

def sheen(c, z, d, wet=0):
    """Half resolution. Reflection of the scene in asphalt: rough, stretched along the view, fading in with grazing angle."""
    c, z = np.minimum(half(c), CAP), z[::2, ::2]; h, w = z.shape
    t = np.tan(d['fov'] / 2); asp = w / h
    u, v = np.meshgrid((np.arange(w) + .5) / w, (np.arange(h) + .5) / h)
    V = np.stack([(u * 2 - 1) * t * asp, (1 - v * 2) * t, np.ones_like(u)], -1); P = V * np.minimum(z, 1e4)[..., None]
    up = np.array([d['side'][1], d['up'][1], d['look'][1]])
    def diff(ax):
        f = np.roll(P, -1, ax) - P; b = P - np.roll(P, 1, ax)
        return np.where((np.abs(f[..., 2]) < np.abs(b[..., 2]))[..., None], f, b)
    n = np.cross(diff(0), diff(1)); n /= np.maximum(np.linalg.norm(n, axis=-1, keepdims=True), 1e-12)
    flat = np.abs(n @ up); height = P @ up
    mask = smooth(.95, .99, flat) * (z > 3.5) * (height < -.5) * (z < 400)
    view = V / np.linalg.norm(V, axis=-1, keepdims=True)
    cosv = sat(-(view @ up)); fres = .03 + .97 * (1 - cosv) ** 5
    out = np.zeros_like(c)
    yy, xx = np.mgrid[:h, :w]; noise = (52.9829189 * ((.06711056 * xx + .00583715 * yy) % 1)) % 1
    for i in range(RAYS):
        tilt = ((i + noise) / RAYS - .35) * (.16 if not wet else .06)
        N = up + tilt[..., None] * np.array([0, 0, -1.]); N /= np.linalg.norm(N, axis=-1, keepdims=True)
        R = view - 2 * (view * N).sum(-1, keepdims=True) * N
        hit = np.zeros_like(c); done = np.zeros((h, w), bool); dist = np.maximum(z, 1) * .06 * (.6 + .8 * noise)
        for s in range(STEPS):
            Q = P + R * dist[..., None]; ok = Q[..., 2] > .5
            qu = (Q[..., 0] / (np.maximum(Q[..., 2], .5) * t * asp)) * .5 + .5; qv = .5 - Q[..., 1] / (np.maximum(Q[..., 2], .5) * t) * .5
            ins = ok & (qu > 0) & (qu < 1) & (qv > 0) & (qv < 1)
            sz = fetch(z, qu, qv); behind = Q[..., 2] - sz
            now = ins & ~done & (behind > 0) & (behind < dist * .6 + .3) & (sz > 3.5)
            hit = np.where(now[..., None], fetch(c, qu, qv), hit); done |= now; dist *= 1.45
        # Nothing hit: whatever is far away in this direction, lamps and glow in the sky included
        rz = np.maximum(R[..., 2], 1e-3); qu = R[..., 0] / (rz * t * asp) * .5 + .5; qv = .5 - R[..., 1] / (rz * t) * .5
        ins = (qu > 0) & (qu < 1) & (qv > 0) & (qv < 1); sz = fetch(z, qu, qv)
        far = np.where((ins & (sz > np.maximum(z, 20)))[..., None], fetch(c, qu, qv), 0)
        out += np.where(done[..., None], hit, far) / RAYS
    out *= (mask * fres)[..., None]
    k = np.exp(-.5 * (np.arange(-7, 8) / 3.2) ** 2); k /= k.sum()          # tall blur, streaks are vertical
    q = sum(w_ * np.roll(out, i - 7, 0) for i, w_ in enumerate(k)); q = (np.roll(q, 1, 1) + 2 * q + np.roll(q, -1, 1)) / 4
    return q * (mask > .01)[..., None], mask

def effects(c, z, d, p):
    h, w = z.shape; night, tw = d['night'], d['twilight']
    s, mask = sheen(c, z, d); c = c + resize(s, h, w) * p['sheen']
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

def mood(d, day, tw, night): return lerp(lerp(day, night, d['night'] ** 2), tw, d['twilight'])
def params(d): return dict(sheen=mood(d, .012, .06, .75), threshold=2 ** mood(d, 4.6, 2.6, .58), haze=mood(d, 3000., 1300., 600.),
    air=mood(d, .25, .38, .42), scatter=mood(d, 1, .85, .6), glow=mood(d, .0008, .003, .0045), cabin=.12, local=.2)
OLD_NIGHT = dict(sheen=.75, threshold=1.5, haze=600., air=.42, scatter=.6, glow=.0045, cabin=.12, local=.2)

if __name__ == '__main__':
    for f in sorted(glob.glob(sys.argv[1] + '/cap*.dds')):
        c, z, d = load(f); pg.NEW = False; g = lambda x: Image.fromarray((np.clip(pg.grade(x, d, .62 if x is c else .66, .56, (1.2, .96, 9, .18, .18), z), 0, 1) * 255).astype('uint8'))
        g(c).save(f[:-4] + '_before.png'); pg.NEW = True; g(effects(c, z, d, params(d))).save(f[:-4] + '_after.png')
        s, m = sheen(c, z, d); print(os.path.basename(f), 'road share %.3f' % (m > .5).mean(), 'sheen on road %.4f vs road %.4f' % ((s @ LUMA)[m > .5].mean(), (half(c) @ LUMA)[m > .5].mean()))
