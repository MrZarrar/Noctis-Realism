"""NumPy mirror of shaders/noctis_clouds.fx: raymarches the cloud panorama. Used by preview_scene.py --sky, or alone:
python tools/preview_clouds.py <out.png> [coverage] [sun height]"""
import os, sys
import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
_v = np.frombuffer(open(os.path.join(ROOT, 'mod/extension/weather/noctis_realism/clouds/noctis3D.dds'), 'rb').read()[128:], np.uint8)
N = round((len(_v) / 4) ** (1 / 3)); VOL = _v.reshape(N, N, N, 4)[..., [2, 1, 0, 3]].astype(np.float32) / 255
sat = lambda x: np.clip(x, 0, 1)
def remap(x, a, b): return sat((x - a) / np.maximum(b - a, 1e-4))
def sample(p, ch):
    q = (p % 1) * N - .5; i = np.floor(q).astype(int); f = q - i; out = 0; V = VOL[..., ch]
    for k in range(8):
        o = np.array([k & 1, k >> 1 & 1, k >> 2]); w = np.prod(np.where(o, f, 1 - f), -1); j = (i + o) % N
        out = out + V[j[..., 2], j[..., 1], j[..., 0]] * (w if np.isscalar(ch) else w[..., None])
    return out

BOTTOM, TOP, EARTH = 1100., 3300., 6.36e6
def density(p, cover, detail=True):
    h = p[..., 1] - BOTTOM; h = (h + (p[..., 0] ** 2 + p[..., 2] ** 2) / (2 * EARTH)) / (TOP - BOTTOM)   # height above curved ground
    inside = (h > 0) & (h < 1)
    big = sample(p * [1 / 38000, 0, 1 / 38000] + [0, .37, 0], 3); mid = sample(p * [1 / 9000, 0, 1 / 9000] + [0, .71, 0], 3)
    amount = sat(big * .55 + mid * .45 + cover - .5 + (cover - .5) * .5)                      # where clouds are, 0..1
    tall = .35 + .65 * remap(amount, .4, .9)
    profile = sat(h / .07) * sat((tall - h) / (tall * .75))
    s = sample(p * (1 / 5200, 1 / 4200, 1 / 5200), 0)
    d = remap(s * profile, 1 - amount, 1 - amount + .55 * (1 - .4 * amount)) * sat(amount * 4)
    if detail:
        a = sample(p / 1300., 1); b = sample(p / 520., 2); e = a * .62 + b * .38
        d = remap(d, (1 - e) * .42 * (1 - d * .6), 1)
    return np.where(inside, d, 0)

def hg(c, g): return (1 - g * g) / (4 * np.pi * (1 + g * g - 2 * g * c) ** 1.5)
STEP_SIGMA = .034

def march(dirs, sun_dir, sun, amb_top, amb_bottom, cover, steps=96, seed=0):
    """Returns scattered light and opacity for an array of directions."""
    shape = dirs.shape[:-1]; D = dirs.reshape(-1, 3); y = np.maximum(D[:, 1], .012)
    def enter(H): return EARTH * (-y + np.sqrt(y * y + 2 * H / EARTH))
    t0, t1 = enter(BOTTOM), np.minimum(enter(TOP), 60000); dt = (t1 - t0) / steps
    T = np.ones(len(D)); C = np.zeros((len(D), 3)); W = np.zeros(len(D)); Z = np.zeros(len(D))
    j = np.random.default_rng(seed).random(len(D)); cosv = D @ sun_dir
    for i in range(steps):
        live = np.nonzero(T > .01)[0]
        if not len(live): break
        t = t0[live] + dt[live] * (i + j[live]); p = D[live] * t[:, None]; d = density(p, cover); k = d > .001
        if not k.any(): continue
        live, p, d, t = live[k], p[k], d[k], t[k]
        od = 0; s = 60.; q = p.copy()
        for _ in range(6): q = q + sun_dir * s; od = od + density(q, cover, False) * s; s *= 1.75
        od = od * STEP_SIGMA; L = 0; a = b = 1.; g = 1.
        for _ in range(3):                                                    # light scattered more than once, in three octaves
            ph = .7 * hg(cosv[live], .75 * g) + .3 * hg(cosv[live], -.25 * g); L = L + a * np.exp(-od * b) * ph; a *= .62; b *= .28; g *= .5
        L = L * 4 * np.pi * .62 * (1 - .55 * np.exp(-d * 9))
        h = sat((p[:, 1] - BOTTOM) / (TOP - BOTTOM)); A = amb_bottom + (amb_top - amb_bottom) * (h ** .6)[:, None]
        tr = np.exp(-d * STEP_SIGMA * dt[live]); w = T[live] * (1 - tr)
        C[live] += w[:, None] * (sun * L[:, None] + A * (.32 + .5 * h)[:, None]); T[live] *= tr; W[live] += w; Z[live] += w * t
    alpha = 1 - T; dist = Z / np.maximum(W, 1e-4); air = np.exp(-dist / 26000.)          # far clouds sink into the sky
    return C.reshape(shape + (3,)) / np.maximum(alpha, 1e-3).reshape(shape + (1,)), (alpha * air).reshape(shape)

def sky_for(D, d, sun_dir, cover):
    """Clear sky, clouds and city glow for preview frames. In game the clear sky comes from CSP."""
    low = float(sat((.32 - sun_dir[1]) / .32)); night = d['night']; up = np.maximum(D[..., 1:2], 0)
    day = 1 - night; sun = (np.array([14, 13.2, 12.]) * (1 - low) + np.array([13, 4.6, 1.3]) * low) * day
    sky = np.array([1.1, 2.6, 6.0]) + (np.array([5.5, 7, 8.5]) - [1.1, 2.6, 6.0]) * np.exp(-up * 6)
    cosv = sat(D @ sun_dir)[..., None]
    sky = (sky * (1 - .6 * low) + low * np.exp(-up * 5) * np.array([10, 4.0, 1.1]) * (.3 + .7 * cosv ** 3) + sun * .5 * cosv ** 60) * day
    glow = np.array([.050, .040, .034]) * night
    sky = sky + np.array([.0035, .0045, .007]) * night + glow * 1.1 * np.exp(-up * 7)
    c, a = march(D, sun_dir, sun + 1e-6, np.array([2.2, 3.2, 5.0]) * (1 - .55 * low) * day + glow * .25, np.array([2.4, 2.5, 2.7]) * (1 - .55 * low) * day + glow * 2.6, cover)
    return sky * (1 - a[..., None]) + c * a[..., None]

if __name__ == '__main__':
    from PIL import Image
    cover = float(sys.argv[2]) if len(sys.argv) > 2 else .5; sy = float(sys.argv[3]) if len(sys.argv) > 3 else .5
    h, w = 270, 480; u, v = np.meshgrid((np.arange(w) + .5) / w * 2 - 1, 1 - (np.arange(h) + .5) / h)
    D = np.stack([u * .95, v * 1.0 + .0, np.ones_like(u)], -1); D /= np.linalg.norm(D, axis=-1, keepdims=True)
    sd = np.array([.55, sy, .6]); sd /= np.linalg.norm(sd); low = sat((.3 - sd[1]) / .3)
    sun = np.array([14, 13, 11.5]) * (1 - low) + np.array([13, 6., 2.]) * low
    up = D[..., 1:2]; sky = np.array([1.1, 2.6, 6.0]) * (1 - up) ** 0 + (np.array([5.5, 7, 8.5]) - [1.1, 2.6, 6.0]) * np.exp(-up * 6)
    sky = sky * (1 - .55 * low) + low * np.exp(-up * 5) * np.array([9, 4.5, 1.6]) * (.4 + .6 * sat(D @ sd)[..., None] ** 3) + sun * .5 * sat(D @ sd)[..., None] ** 60
    c, a = march(D, sd, sun, np.array([2.2, 3.2, 5.0]) * (1 - .5 * low), np.array([2.4, 2.5, 2.7]) * (1 - .5 * low), cover)
    im = sky * (1 - a[..., None]) + c * a[..., None]
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__))); import preview_grade as pg
    d = dict(night=0, twilight=float(low), clear=1, clouds=.5, interior=False)
    Image.fromarray((np.clip(pg.grade(im, d, .66, .56, (1.2, .96, 9, .18, .18), None, np.ones((h, w))), 0, 1) * 255).astype('uint8')).resize((960, 540)).save(sys.argv[1])
    print('alpha mean %.2f' % a.mean(), 'cloud lum', np.percentile((c @ pg.LUMA)[a > .3], (5, 50, 95)).round(2) if (a > .3).any() else '-')
