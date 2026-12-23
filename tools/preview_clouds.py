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

def march(dirs, sun_dir, sun, amb_top, amb_bottom, cover, steps=96, seed=0, shade=1.):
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
        od = od * STEP_SIGMA * shade; L = 0; a = b = 1.; g = 1.
        for _ in range(3):                                                    # light scattered more than once, in three octaves
            ph = .7 * hg(cosv[live], .75 * g) + .3 * hg(cosv[live], -.25 * g); L = L + a * np.exp(-od * b) * ph; a *= .62; b *= .28; g *= .5
        L = L * 4 * np.pi * .62 * (1 - .55 * np.exp(-d * 9))
        h = sat((p[:, 1] - BOTTOM) / (TOP - BOTTOM)); A = amb_bottom + (amb_top - amb_bottom) * (h ** .6)[:, None]
        tr = np.exp(-d * STEP_SIGMA * dt[live]); w = T[live] * (1 - tr)
        C[live] += w[:, None] * (sun * L[:, None] + A * (.32 + .5 * h)[:, None]); T[live] *= tr; W[live] += w; Z[live] += w * t
    alpha = 1 - T; dist = Z / np.maximum(W, 1e-4); air = np.exp(-dist / 26000.)          # far clouds sink into the sky
    return C.reshape(shape + (3,)) / np.maximum(alpha, 1e-3).reshape(shape + (1,)), (alpha * air).reshape(shape)

# Dusk by height of the sun. Values are on the common scale (raw * 45 at the exposure of that moment): horizon towards the sun,
# horizon away from it, middle of the sky, zenith, light on clouds, ambient light in clouds. Same table is in noctis_clouds.lua
DUSK = [
    (.24, (10, 8.0, 5.0), (7, 6.4, 6.0), (6.0, 6.2, 6.6), (2.2, 3.6, 6.0), (14, 11, 7.0), (1.9, 2.2, 2.8)),
    (.12, (11, 5.6, 1.9), (5, 3.7, 3.2), (6.4, 4.9, 3.7), (1.7, 2.3, 3.6), (14, 6.2, 2.1), (.95, .95, 1.2)),
    (.04, (10.5, 3.5, .70), (3.2, 1.9, 1.8), (7.0, 4.0, 2.1), (1.1, 1.35, 2.15), (14, 3.1, .95), (.46, .40, .50)),
    (-.03, (8.5, 2.1, .32), (1.6, .9, 1.0), (4.2, 1.8, 1.0), (.48, .60, 1.10), (11.5, 1.6, .72), (.20, .17, .23)),
    (-.09, (3.0, .62, .13), (.4, .30, .42), (.85, .42, .40), (.12, .18, .40), (3.0, .38, .26), (.06, .055, .08)),
    (-.16, (.40, .11, .04), (.06, .05, .07), (.08, .06, .08), (.016, .023, .046), (.10, .02, .02), (.02, .02, .03)),
]
def dusk(sy):
    k = [np.array([c for c in r[1:]], float) for r in DUSK]; h = [r[0] for r in DUSK]
    if sy >= h[0]: return k[0]
    for a in range(len(h) - 1):
        if sy >= h[a + 1]: t = (h[a] - sy) / (h[a] - h[a + 1]); return np.exp(np.log(k[a]) * (1 - t) + np.log(k[a + 1]) * t)
    return k[-1]
def dusk_weight(sy): return float(sat((.26 - sy) / .12) * sat((sy + .20) / .06))

def dusk_sky(D, sun_dir, k):
    up = np.maximum(D[..., 1:2], 0); flat = np.array([sun_dir[0], 0, sun_dir[2]]); flat /= np.linalg.norm(flat)
    side = sat((D @ flat)[..., None] / np.sqrt(np.maximum(1 - up * up, 1e-4)) * .5 + .5) ** 1.6
    low = k[1] + (k[0] - k[1]) * side; mid = k[1] * .75 + (k[2] - k[1] * .75) * (.25 + .75 * side)
    c = k[3] + (mid - k[3]) * np.exp(-(up / .42) ** 1.3); c = c + (low - c) * np.exp(-(up / .13) ** 1.2)
    c = c * (.55 + .45 * sat(up / .05)) + k[0] * .55 * sat(D @ sun_dir)[..., None] ** 14           # dusty band, glow around the sun
    return c

def cirrus(D, sun_dir, sun, amb, cover):
    y = np.maximum(D[..., 1], .02); t = EARTH * (-y + np.sqrt(y * y + 2 * 7600 / EARTH)); p = D * t[..., None]
    a = sample(p * [1 / 30000, 0, 1 / 9000] + [0, .13, 0], 3); b = sample(p * [1 / 9500, 0, 1 / 3100] + [0, .57, 0], 1); e = sample(p * [1 / 3300, 0, 1 / 1500] + [0, .83, 0], 2)
    n = a * .6 + b * .28 + e * .12; al = sat((n - .60 + cover * .16) / .26) ** 1.4 * .6 * np.exp(-t / 90000)
    ph = .55 + .8 * sat(D @ sun_dir) ** 5; return sun * .62 * ph[..., None] + amb, al

def sky_for(D, d, sun_dir, cover):
    """Clear sky, clouds and city glow for preview frames. In game the day sky comes from CSP."""
    sy = d['sunY']; w = dusk_weight(sy); k = dusk(sy); night = d['night'] if w == 0 else 0; up = np.maximum(D[..., 1:2], 0); day = 1 - night
    sun = (np.array([14, 13.2, 12.]) * (1 - w) + k[4] * w) * day
    sky = np.array([1.1, 2.6, 6.0]) + (np.array([5.5, 7, 8.5]) - [1.1, 2.6, 6.0]) * np.exp(-up * 6); sky = (sky * (1 - w) + dusk_sky(D, sun_dir, k) * w) * day
    glow = np.array([.050, .040, .034]) * d['night']
    sky = sky + (np.array([.0035, .0045, .007]) * d['night'] + glow * 1.1 * np.exp(-up * 7)) * (1 - w)
    top, bottom = np.array([2.2, 3.2, 5.0]), np.array([2.4, 2.5, 2.7])
    top = (top * (1 - w) + k[5] * w) * day + glow * .25; bottom = (bottom * (1 - w) + k[5] * w) * day + glow * 2.6
    cc, ca = cirrus(D, sun_dir, sun, top, cover); sky = sky * (1 - ca[..., None]) + cc * ca[..., None]
    c, a = march(D, sun_dir, sun + 1e-6, top, bottom, cover, shade=1 + 1.1 * w)
    return sky * (1 - a[..., None]) + c * a[..., None]

if __name__ == '__main__':
    from PIL import Image
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__))); import preview_grade as pg
    cover = float(sys.argv[2]) if len(sys.argv) > 2 else .53; heights = [float(x) for x in (sys.argv[3] if len(sys.argv) > 3 else '.12,.04,-.02,-.08').split(',')]
    h, w = 225, 400; u, v = np.meshgrid((np.arange(w) + .5) / w * 2 - 1, 1 - (np.arange(h) + .5) / h); out = []
    D = np.stack([u * .95, v * .95, np.ones_like(u)], -1); D /= np.linalg.norm(D, axis=-1, keepdims=True)
    for sy in heights:
        sd = np.array([-.35, 0, 1.]); sd = sd / np.linalg.norm(sd) * np.sqrt(1 - sy * sy); sd[1] = sy
        tw = float(sat((.24 - sy) / .19) * sat((sy + .17) / .12)); d = dict(night=float(sat((.05 - sy) / .25)), twilight=tw * .9, clear=1, clouds=.5, interior=False, sunY=sy)
        out.append(np.clip(pg.grade(sky_for(D, d, sd, cover), d, .66, .56, (1.2, .96, 9, .18, .18), None, np.ones((h, w))), 0, 1))
    rows = [np.concatenate(out[i:i + 2], 1) for i in range(0, len(out), 2)]
    Image.fromarray((np.concatenate(rows, 0) * 255).astype('uint8')).resize((w * 4, h * 2 * len(rows))).save(sys.argv[1])
