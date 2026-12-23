"""Runs the scene pass and an approximation of Pure's film curve on a frame captured in the game ("Capture frame for tuning"), so the
look can be tuned on real light and depth without launching anything. Constants mirror Noctis_Realism.lua.
Road reflections and ambient occlusion are not repeated here.
Usage: python tools/preview_frame.py <frame.dds> <out.png> [name=value ...]"""
import json, struct, sys
import numpy as np
from PIL import Image

LUMA = np.array([.2126, .7152, .0722]); R = .61
lum = lambda c: (c * LUMA).sum(-1, keepdims=True)
lerp = lambda a, b, t: a + (b - a) * t
def smooth(a, b, x): t = np.clip((x - a) / (b - a), 0, 1); return t * t * (3 - 2 * t)

def load(path):
    raw = open(path, 'rb').read()
    h, w = struct.unpack_from('<2I', raw, 12)
    return np.frombuffer(raw[len(raw) - w * h * 16:], '<f4').reshape(h, w, 4).astype(float), json.load(open(path[:-3] + 'json'))

def blur(c, sigma):
    h, w = c.shape[:2]; p = int(sigma * 3)
    c = np.pad(c, ((p, p), (p, p), (0, 0)), 'edge'); H, W = c.shape[:2]
    g = np.exp(-2 * (np.pi * sigma) ** 2 * (np.fft.fftfreq(H)[:, None] ** 2 + np.fft.rfftfreq(W)[None] ** 2))
    return np.stack([np.fft.irfft2(np.fft.rfft2(c[..., i]) * g, (H, W)) for i in range(c.shape[-1])], -1)[p:p + h, p:p + w]

def settings(m):
    n, t, o, wet, hz = (m[k] for k in ('night', 'twilight', 'overcast', 'wet', 'haze'))
    by = lambda d, tw, ni: lerp(lerp(d, ni, n), tw, t)
    def tint(day, over, tw, ni):
        c = lerp(lerp(lerp(np.array(day), np.array(over), o), np.array(ni), n), np.array(tw), t); return c / (c * LUMA).sum()
    return dict(
        white=tint((1, 1, 1), (1, 1, 1.01), (1.01, 1, 1), (1, .99, 1.03)), low=tint((.92, 1, 1.11), (.94, 1, 1.08), (.93, 1, 1.10), (.90, .99, 1.13)),
        high=tint((1.045, 1, .915), (1.02, 1, .96), (1.08, .99, .89), (1.03, .99, .96)), shoulder=by(.5, .6, .8), top=by(1.03, 1.08, 1.3),
        contrast=1 + by(.08, .10, .07), local=.2, colour=1 + by(-.02, .02, 0), cabin=.6 * by(2.7, 2.7, .5),
        foliage=.5 * (1 - .7 * n), calm=by(.15, .3, .1), nightvision=.35 * n, land=by(.05, .62, .12) + .25 * o, paint=.85 * by(.4, .9, 1), keep=.45,
        sky=by(-.12, .6, 0) + .1 * o, skycontrast=1 + by(.22, .25, .2), skycolour=1 + by(.05, .3, 0),
        air=min(.9, by(.34, .34, .26) + .05 * o + .25 * hz), dist=lerp(by(1500, 1200, 700), 350, hz), airgain=by(.95, 1.05, 1.1), glow=by(.008, .009, .009), glowfrom=by(14, 10, 10),
        city=n * 1.05 * (.75 + .5 * max(hz, o)), curve=dict(toe=by(-.55, -.5, -.35), gain=.05, mix=by(-.25, -.25, -.35)))

def scene(frame, meta, s):
    up = np.array(meta['up']); h, w = frame.shape[:2]
    c = np.maximum(frame[..., :3], 0) * 45 * meta['exposure'] ** 2.4; z = frame[..., 3:]
    tan = np.tan(meta['fov'] / 2); y, x = np.mgrid[0:h, 0:w]
    d = np.stack([((x + .5) / w * 2 - 1) * tan * w / h, (1 - (y + .5) / h * 2) * tan, np.ones((h, w))], -1); d /= np.linalg.norm(d, axis=-1, keepdims=True)
    height = np.maximum(d @ up, 0)[..., None]; sky = (z >= 9e5) * 1.; out = smooth(2.5, 4, z); k = h / 1440
    pk = c.max(-1, keepdims=True) + 1e-7; wh = c.min(-1, keepdims=True)
    cv = (z > 3.5) * 1.; part = blur(np.minimum(c, 4) * cv, 90 * k)[h // 6::h // 3, w // 8::w // 4]; wt = np.clip(blur(cv, 90 * k)[h // 6::h // 3, w // 8::w // 4] * 4, 0, 1)
    avg = (part / (part.max(-1, keepdims=True) + 1e-5) * wt).sum((0, 1)); neutral = max(avg.min() / avg.max(), .05)
    paint = s['paint'] * (1 - smooth(.38, .68, wh / pk / neutral)) * (1 - smooth(1.5, 4, pk)) * np.clip((pk - c[..., 1:2]) / pk * 8, 0, 1) * out * (1 - sky);
    P = d / d[..., 2:] * np.minimum(z, 1e4); dx = np.gradient(P, axis=1); dy = np.gradient(P, axis=0); nn = np.cross(dx, dy); nn /= np.linalg.norm(nn, axis=-1, keepdims=True) + 1e-9
    paint = paint * (1 - smooth(.95, .99, np.abs(nn @ up))[..., None] * ((P @ up)[..., None] < -.5))
    c = c - wh * paint; paint = paint * smooth(.03, .09, wh / pk)
    base = blur(np.log2(np.maximum(lum(c), 1e-5)), 60 * k); cover = (z > 3.5) * 1.
    air = blur(np.minimum(c, 4) * cover, 90 * k) / np.maximum(blur(cover, 90 * k), .05)
    pk = c.max(-1, keepdims=True); src = c * np.maximum(pk - s['glowfrom'], 0) / np.maximum(pk, 1e-4) * np.minimum(1, 50 / np.maximum(pk, 1e-4)) * (z > 2.5)
    c = lerp(c, air * s['airgain'], s['air'] * (1 - np.exp(-z / s['dist'])) * lerp(1, np.exp(-height * 9), sky) * out)
    c = c + (blur(src, 18 * k) + blur(src, 80 * k) * np.array([.6, .5, .43])) * s['glow'] * lerp(.12, 1, out)
    c = c / .18 + 1e-7; pk = c.max(-1, keepdims=True)
    c = .18 * lerp(c ** R, c / pk * pk ** R, lerp(np.maximum(s['keep'], paint), .15, sky)) * s['white']
    l = lum(c); det = np.log2(l) - ((base - np.log2(.18)) * R + np.log2(.18)); c = c * 2 ** (s['local'] * det / (1 + abs(det)) * lerp(lerp(.3, 1, out), 1.6, sky))
    g = 2 ** lerp(s['land'] * out, s['sky'], sky); l = np.maximum(lum(c), 1e-6) * g; c = c * g
    c = c * (np.clip(l, .002, 1.5) / lerp(.18, .3, sky)) ** (lerp(lerp(1 + (s['contrast'] - 1) * .4, s['contrast'], out), s['skycontrast'], sky) - 1)
    catch = lerp(1, .55 + .9 * smooth(.001, .02, lum(c)), sky); reach = lerp(1 - np.exp(-z / 900), 1, sky) * out
    c = c + s['city'] * (np.array([.062, .034, .022]) * np.exp(-height * 7) + np.array([.0085, .0072, .0165]) * np.exp(-height * 1.3)) * catch * reach
    l = lum(c); G = c[..., 1:2]; gr = np.clip((G - np.maximum(c[..., :1], c[..., 2:])) / G * 3.2 - .08, 0, 1) * s['foliage'] * np.clip(1.6 - l, 0, 1)
    c = np.concatenate([lerp(c[..., :1], G * .93, gr * .62), G * (1 - .07 * gr), c[..., 2:] * (1 - .12 * gr)], -1)
    l = lum(c); c = c * lerp(lerp(s['low'], s['high'], smooth(-4.2, 3, np.log2(l / .18))), 1, .6 * sky)
    l = lum(c); bl = np.clip((c[..., 2:] - np.minimum(c[..., :1], c[..., 1:2])) / c[..., 2:] * 4, 0, 1) * (1 - smooth(.15, .6, l)) * (1 - sky)
    c = lerp(c, l * np.array([1.02, 1, .985]), s['calm'] * bl)
    c = lerp(c, l * np.array([.965, 1, 1.07]), s['nightvision'] * np.clip(1 - l / .02, 0, 1))
    l = lum(c); pk = c.max(-1, keepdims=True); v = 1 - c.min(-1, keepdims=True) / pk
    c = np.maximum(l + (c - l) * (1 + (lerp(s['colour'], s['skycolour'], sky) - 1) * (1 - .6 * v)), 1e-6)
    pk = c.max(-1, keepdims=True); ne = smooth(.75, 1, 1 - c.min(-1, keepdims=True) / pk) * np.clip((c[..., 2:] - np.maximum(c[..., :1], c[..., 1:2])) / pk * 2, 0, 1) * out * (1 - sky)
    c = lerp(c, pk * np.array([.05, .12, .5]), .6 * ne)
    c = c * (1 + s['cabin'] * (1 - out) * .012 / (.012 + l))
    pk = c.max(-1, keepdims=True); room = s['top'] - s['shoulder']; c = c * lerp(1, np.where(pk > s['shoulder'], s['top'] - room * np.exp((s['shoulder'] - pk) / room), pk) / pk, .91)
    return .18 * (c / .18) ** (1 / R)

TABLE = np.array([  # by exposure: values Pure's base look for a normal screen depends on
    [0, 0, 0, 1, 1, 0, 1, 1], [.02, 0, 0, 1, 1, 0, 1, 1], [.05, 0, 0, 1, 1, 0, 1, .55], [.063, .1, 0, 1, .9, 0, 1, .35], [.075, .2, 0, 1, .6, 0, .95, .15],
    [.087, .6, 0, 1, .3, 0, .9, 0], [.1, .9, 0, 1, .15, .05, .8, 0], [.15, 1, 0, .75, .05, .15, .65, 0], [.2, .5, .1, .25, 0, .3, .4, 0], [.3, .25, .7, 0, 0, .6, .2, 0],
    [.5, .05, 1, 0, 0, 1, .05, 0], [1, 0, 1, 0, 0, 1, 0, 0]])
AGX = np.array([[.842479062253094, .0423282422610123, .0423756549057051], [.0784335999999992, .878468636469772, .0784336], [.0792237451477643, .0791661274605434, .879142973793104]])
AGXI = np.array([[1.19687900512017, -.0528968517574562, -.0529716355144438], [-.0980208811401368, 1.15190312990417, -.0980434501171241], [-.0990297440797205, -.0989611768448433, 1.15107367264116]])

def film(c, exposure, gamma, day=1., inside=False, toe=0., gain=0., mix=0.):
    """What Pure 3.59 does with the picture on a normal screen with the settings Noctis starts it with. toe, gain, mix: offsets a filter
    script may pass to it. Input is exposed linear."""
    e = [None] + [np.interp(exposure, TABLE[:, 0], TABLE[:, i]) for i in range(1, 8)]
    ph, soft = .55, .2 ** 1.5 * np.interp(exposure, TABLE[:, 0], TABLE[:, 4])
    x = np.maximum(1.055 * np.maximum(c / exposure ** 2.4, 1e-9) ** (1 / 2.4) - .055, 1e-6) * exposure
    x = (x * 1.075) ** 1.025; l = np.clip(lum(x), 0, 1); sat = 1 - x.min(-1, keepdims=True) / x.max(-1, keepdims=True)
    v = (np.clip(np.log2(np.maximum(x @ AGX.T, 1e-9)), -12.47393, 4.026069) + 12.47393) / 16.5
    v = 15.5 * v ** 6 - 40.14 * v ** 5 + 31.96 * v ** 4 - 6.868 * v ** 3 + .4298 * v * v + .1191 * v - .00232
    v = np.maximum(v * (1.21 + .05 * (1 - e[6] ** 2)), 0) ** (2.4 * (1 + .45 * ph) * 2.2)
    v = (l + 1.04 * (1 - .15 * ph) * (v - l)) @ AGXI.T
    x = np.maximum(lerp(x, v, (.85 + mix) * l ** .4 * np.sqrt(1 - sat)), 1e-6)
    x = x * (1 + gain + lerp(-.375, -.3 + .1 * (1 - e[4]), ph) * (.7 + .3 * e[6]) - .24 * soft)
    P, a, m = 1.0335, 1.6 - .2 * e[7], .11; ll = min(1 - m, .4 + lerp(.3, -.3 * (1 - e[7]), ph))
    k = max(.001, 1 + toe + min(1, (1 + day) * e[6]) * (.4 if inside else .8)); b = 0 if inside else -.00155 * e[6]
    l0 = (P - m) * ll / a; S0, S1 = m + l0, m + a * l0; CP = -a / (P - S1)
    w0 = 1 - smooth(0, m, x); w2 = (x >= S0) * 1.
    y = (m * (x / m) ** k + b) * w0 + (m + a * (x - m)) * (1 - w0 - w2) + (P - (P - S1) * np.exp(CP * (x - S0))) * w2
    y = np.clip(y, 0, 1) ** (1 / gamma)
    return np.clip(lum(y) + .936 * (y - lum(y)), 0, 1)

if __name__ == '__main__':
    frame, meta = load(sys.argv[1]); s = settings(meta['mood']); f = {}
    for a in sys.argv[3:]:
        k, v = a.split('=')
        (f if k in ('toe', 'gain', 'mix', 'inside') else s)[k] = np.array([float(q) for q in v.split(',')]) if ',' in v else float(v)
    m = meta['mood']; day = 1 - max(m['night'], m['twilight'] * .5)
    plain = film(np.maximum(frame[..., :3], 0) * 45 * meta['exposure'] ** 2.4, meta['exposure'], meta['gamma'], day, bool(f.get('inside')))
    f = {**s['curve'], **f}
    if f.get('inside') and not any(a.startswith('toe=') for a in sys.argv): f['toe'] *= .55
    ours = film(scene(frame, meta, s), meta['exposure'], meta['gamma'], day, **f)
    Image.fromarray((np.vstack([plain, ours]) * 255).astype('u1')).save(sys.argv[2])
    for n, p in (('plain', plain), ('noctis', ours)): print(n, 'percentiles 1 10 50 90 99:', np.percentile(p.mean(-1) * 255, [1, 10, 50, 90, 99]).round().astype(int))
