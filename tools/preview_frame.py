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

def settings(m, inside=False):
    n, t, o, wet, hz = (m[k] for k in ('night', 'twilight', 'overcast', 'wet', 'haze'))
    by = lambda d, tw, ni: lerp(lerp(d, ni, n), tw, t)
    def tint(day, over, tw, ni):
        c = lerp(lerp(lerp(np.array(day), np.array(over), o), np.array(ni), n), np.array(tw), t); return c / (c * LUMA).sum()
    near = 3.5 if inside else 1.2
    return dict(
        white=tint((1, 1, 1), (1, 1, 1.01), (1.01, 1, 1), (1, .99, 1.03)), low=tint((.89, 1, 1.14), (.92, 1, 1.10), (.88, .99, 1.18), (.85, .99, 1.19)),
        high=tint((1.085, 1, .82), (1.03, 1, .94), (1.14, .98, .78), (1.05, .985, .92)), shoulder=by(.5, .55, .5), top=by(1.03, 1.05, 1.08),
        contrast=1 + by(.18, .18, .16), local=.3, colour=1 + by(.06, .18, .08), cabin=.6 * by(2.7, 2.7, .5), near=near,
        foliage=.5 * (1 - .7 * n), calm=by(.15, .3, .1), nightvision=.35 * n, land=by(0, .42, .2) + 1.22 * o, floor=.04, paint=.85 * by(.45, .45, .35), keep=.45,
        sky=by(-.12, .18, 0) - .1 * o, skycontrast=1 + by(.28, .4, .2), skycolour=1 + by(.1, .45, .1), wet=lerp(by(.1, .42, .62), .85, wet), mirror=1.1,
        air=min(.9, by(.34, .34, .26) + .05 * o + .25 * hz), dist=lerp(by(1500, 1200, 700), 350, hz), airgain=by(.95, 1.05, 1.1), glow=by(.008, .011, .012), glowfrom=by(14, 10, 10),
        dream=lerp(lerp(lerp(.22, .4, o), .4, n), .35, t), skykeep=lerp(lerp(lerp(.9, .5, o), 0, n), .35, t),
        skylow=tint((1.55, 0.90, 0.80), (1.42, 0.90, 0.90), (1.80, 0.76, 0.60), (1.40, 0.80, 0.98)),
        skyhigh=tint((0.62, 0.88, 1.75), (0.88, 0.88, 1.42), (1.05, 0.76, 1.50), (0.70, 0.82, 1.62)),
        skylit=tint((1.45, 0.95, 0.74), (1.42, 0.94, 0.80), (1.40, 0.90, 0.78), (1.42, 0.90, 0.88)),
        skyshade=tint((0.72, 0.98, 1.36), (0.76, 0.96, 1.34), (0.80, 0.90, 1.38), (0.80, 0.94, 1.26)),
        city=n * 1.05 * (.75 + .5 * max(hz, o)), curve=dict(toe=by(-.45, -.42, -.25), gain=.05, mix=by(-.25, -.25, -.35)))

def noise(x, y, z, channel, _cache={}):
    if 'v' not in _cache:
        raw = open(__file__.replace('\\', '/').rsplit('/tools/', 1)[0] + '/mod/system/cfg/ppfilters/purelcs_scripts/noctis/noise3D.dds', 'rb').read()
        d, h, w = struct.unpack_from('<I', raw, 24)[0], *struct.unpack_from('<2I', raw, 12)
        _cache['v'] = np.frombuffer(raw[(148 if raw[84:88] == b'DX10' else 128):][:w * h * d * 4], 'u1').reshape(d, h, w, 4) / 255.
    v = _cache['v']; s = v.shape[0]
    x, y, z = x * s - .5, y * s - .5, z * s - .5; k = int(round(z)) % s
    i, j = np.floor(x).astype(int), np.floor(y).astype(int); u, w = x - i, y - j; q = v[..., channel]
    g = lambda a, b: q[b % s, k, a % s]      # texture coordinate y is the fixed one in the shaders, world z goes along depth
    return (g(i, j) * (1 - u) + g(i + 1, j) * u) * (1 - w) + (g(i, j + 1) * (1 - u) + g(i + 1, j + 1) * u) * w

def wet_road(c, z, d, up, s, tan, base):
    """wet.fx and the wet part of scene.fx. Puddles sit at other places than in the game, position of the camera is not captured."""
    h, w = z.shape[:2]; Z = np.minimum(z[..., 0], 1e4); P = d / d[..., 2:] * Z[..., None]
    n = np.cross(np.gradient(P, axis=1), np.gradient(P, axis=0)); n /= np.linalg.norm(n, axis=-1, keepdims=True) + 1e-9
    hgt = P @ up; ground = np.median(hgt[(Z < 40) & (np.abs(n @ up) > .98) & (hgt < -.5)]) if ((Z < 40) & (np.abs(n @ up) > .98) & (hgt < -.5)).any() else -1.2
    road = smooth(.95, .99, np.abs(n @ up)) * (1 - smooth(140, 280, Z)) * (Z > s['near']) * (np.abs(hgt - ground) < .25 + .03 * Z)
    side = np.array([1., 0, 0]) - up * up[0]; side /= np.linalg.norm(side); fw = np.cross(side, up)
    wx, wz = P @ side, P @ np.cross(up, side)
    V = P / np.linalg.norm(P, axis=-1, keepdims=True)
    tilt = side * ((noise(wx / 2.3, wz / 2.3, .4, 0) - .5) * .012)[..., None] + fw * ((noise(wx / 2.3, wz / 2.3, .4, 1) - .5) * .006)[..., None]
    N = up + tilt; N /= np.linalg.norm(N, axis=-1, keepdims=True); D = V - 2 * (V * N).sum(-1, keepdims=True) * N
    ys, xs = np.nonzero(road > .01); p0, dr = P[ys, xs], D[ys, xs]; out = np.full((len(ys), 3), -1.); live = np.ones(len(ys), bool); t0 = 0; tt = .12
    def proj(q):
        zz = np.maximum(q[:, 2], 1e-3); return ((q[:, 0] / (zz * tan * w / h) * .5 + .5) * w), ((.5 - q[:, 1] / (zz * tan) * .5) * h)
    pick = lambda a, x, y: a[np.clip(y.astype(int), 0, h - 1), np.clip(x.astype(int), 0, w - 1)]
    for _ in range(46):
        q = p0 + dr * tt; x, y = proj(q); live &= (q[:, 2] > .5) & (x > 2) & (x < w - 2) & (y > 2) & (y < h - 2)
        behind = q[:, 2] - pick(Z, x, y); ground = ((pick(d / d[..., 2:] * Z[..., None], x, y) - p0) @ up) < np.minimum(.004 * p0[:, 2], .3) + .02 * np.maximum(pick(Z, x, y) - p0[:, 2], 0)
        hit = live & ~ground & (behind > 0) & (behind < .35 + (tt - t0) * 1.2)
        if hit.any():
            i = np.nonzero(hit)[0]; a, b_ = np.full(len(i), float(t0)), np.full(len(i), tt)
            for _ in range(5):
                m = (a + b_) / 2; qq = p0[i] + dr[i] * m[:, None]; x, y = proj(qq); far = qq[:, 2] > pick(Z, x, y); b_ = np.where(far, m, b_); a = np.where(far, a, m)
            ok = pick(Z, x, y) > s['near']; out[i[ok]] = pick(c, x, y)[ok]; live[i] = False
        t0 = tt; tt *= 1.21
    miss = out[:, 0] < 0; x, y = proj(np.where(dr[:, 2:] > .01, dr, [0, 1, .01])); cover = (z > s['near']) * 1.
    air = blur(np.minimum(c, 4) * cover, 45) / np.maximum(blur(cover, 45), .05); on = (x > 2) & (x < w - 2) & (y > 2) & (y < h - 2) & (pick(Z, x, y) >= 9999) & (dr[:, 2] > .01)
    out[miss] = np.where(on[:, None], pick(c, x, y), pick(air, x, y))[miss]
    mir = np.zeros_like(c); mir[ys, xs] = np.minimum(out, 60) * road[ys, xs][:, None]; al = road[..., None].copy()
    tap = lambda a: sum(np.roll(a, -round(k * .0085 * h), 0) * (5 - abs(k)) / 25 for k in range(-4, 5))
    soft = tap(blur(mir, 6)) / np.maximum(tap(blur(al, 6)), 1e-3); sharp = np.where(al > .02, mir / np.maximum(al, 1e-3), soft)
    grain = np.clip(lum(c)[..., 0] / 2 ** base[..., 0], .2, 3) ** .8; shape = noise(wx / 46, wz / 46, .3, 3) * .66 + noise(wx / 9, wz / 9, .6, 0) * .25 + noise(wx / 2.3, wz / 2.3, .1, 1) * .09
    W = np.clip(s['wet'], 0, 1); level = lerp(.769, .500, W); pud = smooth(level - .09, level + .12, shape); damp = min(1, W * 1.6) * lerp(.75, 1, smooth(level - .2, level, shape))
    fr = .02 + .98 * (1 - np.clip(-(V @ up), 0, 1)) ** 5; am = np.clip(road * fr * np.maximum(pud, damp * .62 * (.5 + .5 * grain)) * s['mirror'], 0, 1)[..., None]
    c = c * lerp(1, .55, road * np.maximum(pud * .9, min(1, W * 1.6) * .8) * min(1, s['mirror']))[..., None]
    return lerp(c, lerp(soft, sharp, lerp(lerp(.3, .6, smooth(12, 60, Z)), 1, pud)[..., None]), am), road[..., None]

def scene(frame, meta, s):
    up = np.array(meta['up']); h, w = frame.shape[:2]
    c = np.maximum(frame[..., :3], 0) * 45 * meta['exposure'] ** 2.4; z = frame[..., 3:].copy(); z[z > 990] = 1e6
    tan = np.tan(meta['fov'] / 2); y, x = np.mgrid[0:h, 0:w]
    d = np.stack([((x + .5) / w * 2 - 1) * tan * w / h, (1 - (y + .5) / h * 2) * tan, np.ones((h, w))], -1); d /= np.linalg.norm(d, axis=-1, keepdims=True)
    height = np.maximum(d @ up, 0)[..., None]; sky = (z >= 9e5) * 1.; pt = sky * s.get('painted', 0); out = smooth(s['near'] * .7, s['near'] * 1.15, z); k = h / 1440
    if s.get('painted'): c = lerp(c, .18 * (np.maximum(s['photo'](d, up), 1e-5) / .18) ** (1 / R) + c * meta['mood']['night'], pt)     # photo: colour of the sky by direction
    c, road = wet_road(c, z, d, up, s, tan, blur(np.log2(np.maximum(lum(c), 1e-5)), 60 * k)) if s['wet'] > 0 else (c, 0)
    pk = c.max(-1, keepdims=True) + 1e-7; wh = c.min(-1, keepdims=True)
    cv = (z > 3.5) * 1.; part = blur(np.minimum(c, 4) * cv, 90 * k)[h // 6::h // 3, w // 8::w // 4]; wt = np.clip(blur(cv, 90 * k)[h // 6::h // 3, w // 8::w // 4] * 4, 0, 1)
    avg = (part / (part.max(-1, keepdims=True) + 1e-5) * wt).sum((0, 1)); neutral = max(avg.min() / avg.max(), .05)
    paint = s['paint'] * (1 - smooth(.38, .68, wh / pk / neutral)) * (1 - smooth(1.5, 4, pk)) * np.clip((pk - c[..., 1:2]) / pk * 8, 0, 1) * out * (1 - sky);
    paint = paint * (1 - road)
    c = c - wh * paint; paint = paint * smooth(.03, .09, wh / pk)
    base = blur(np.log2(np.maximum(lum(c), 1e-5)), 60 * k); cover = (z > s['near']) * 1.
    air = blur(np.minimum(c, 4) * cover, 90 * k) / np.maximum(blur(cover, 90 * k), .05)
    pk = c.max(-1, keepdims=True); src = c * np.maximum(pk - s['glowfrom'], 0) / np.maximum(pk, 1e-4) * np.minimum(1, 50 / np.maximum(pk, 1e-4)) * (z > 2.5)
    fog = s['air'] * (1 - np.exp(-z / s['dist'])) * lerp(1, np.exp(-height * 9), sky) * out; own = s.get('painted', 0)
    c = lerp(c, air * s['airgain'], fog * (1 - own))
    c = c + (blur(src, 18 * k) + blur(src, 80 * k) * np.array([.6, .5, .43])) * s['glow'] * lerp(.12, 1, out)
    c = c / .18 + 1e-7; pk = c.max(-1, keepdims=True)
    c = .18 * lerp(c ** R, c / pk * pk ** R, lerp(np.maximum(s['keep'], paint), .15, sky)) * s['white']
    l = lum(c); det = np.log2(l) - ((base - np.log2(.18)) * R + np.log2(.18)); c = c * 2 ** (s['local'] * det / (1 + abs(det)) * lerp(lerp(.3, 1, out), 1.6, sky) * (1 - pt))
    cl = lum(c)
    g = 2 ** (lerp(s['land'] * out * lerp(1, 1 - smooth(.03, .3, lum(c)), min(1, s['nightvision'] * 2.8) * (s['land'] >= 0)), s['sky'], sky) * (1 - pt) - 1.5 * min(1, s['nightvision'] * 2.8) * smooth(0, 1, np.log2(np.maximum(lum(c), 1e-4) / .035) / 4.6) * (1 - smooth(1.4, 3.5, lum(c))) * out * (1 - sky)); l = np.maximum(lum(c), 1e-6) * g; c = c * g
    c = c * (np.clip(l, lerp(lerp(s.get('dayfloor', .1), s['floor'], min(1, s['nightvision'] * 2.8)), .002, sky), lerp(1.5, s.get('cap', .2), min(1, s['nightvision'] * 2.8) * (1 - sky))) / lerp(.18, .3, sky)) ** ((lerp(lerp(1 + (s['contrast'] - 1) * .4, s['contrast'], out), s['skycontrast'], sky) - 1) * (1 - pt))
    if own: c = lerp(c, np.array(s['haze']), fog * (1 - sky))
    catch = lerp(1, .45 + 1.5 * np.sqrt(np.clip(np.maximum(cl, .7 * 2 ** ((base - np.log2(.18)) * R + np.log2(.18))) / .03, 0, 1)), sky); reach = lerp(1 - np.exp(-z / 900), 1, sky) * out
    c = c + s['city'] * (np.array([.054, .033, .0165]) * np.exp(-height * 7) + np.array([.0072, .0078, .0135]) * np.exp(-height * 1.3)) * catch * reach * (1 - pt) * (1 - .8 * own)
    hz = s['air'] * (1 - np.exp(-z / s['dist'])) * lerp(1, np.exp(-height * 9), sky) * out     # direction of the sun is not captured, so that part is left out
    hue = lerp(s['skylow'], s['skyhigh'], smooth(.02, .5, np.abs((d @ up)[..., None]))) * lerp(s['skyshade'], s['skylit'], lerp(.5, smooth(-1.3, 1.1, det), sky))
    td = lerp(lum(c), c, s['skykeep'] * sky) * hue; c = lerp(c, td * lum(c) / np.maximum(lum(td), 1e-6), np.minimum(1, s['dream'] * np.maximum(sky, hz * .7) * out * (1 - pt)))
    l = lum(c); G = c[..., 1:2]; gr = np.clip((G - np.maximum(c[..., :1], c[..., 2:])) / G * 3.2 - .08, 0, 1) * s['foliage'] * np.clip(1.6 - l, 0, 1)
    c = np.concatenate([lerp(c[..., :1], G * .93, gr * .62), G * (1 - .07 * gr), c[..., 2:] * (1 - .12 * gr)], -1)
    l = lum(c); st = smooth(.35, .8, 1 - c.min(-1, keepdims=True) / c.max(-1, keepdims=True)) * (1 - sky)
    c = c * lerp(lerp(s['low'], s['high'], smooth(-4.2, 3, np.log2(l / .18))), 1, np.maximum(.6 * sky, .85 * st))
    l = lum(c); bl = np.clip((c[..., 2:] - np.minimum(c[..., :1], c[..., 1:2])) / c[..., 2:] * 4, 0, 1) * (1 - smooth(.15, .6, l)) * (1 - sky)
    c = lerp(c, l * np.array([1.02, 1, .985]), s['calm'] * bl)
    c = lerp(c, l * np.array([.965, 1, 1.07]), s['nightvision'] * np.clip(1 - l / .02, 0, 1) * (1 - pt))
    l = lum(c); pk = c.max(-1, keepdims=True); v = 1 - c.min(-1, keepdims=True) / pk
    c = np.maximum(l + (c - l) * (1 + (lerp(s['colour'], s['skycolour'], sky) - 1) * (1 - .6 * v) * (1 - pt)), 1e-6)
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
    frame, meta = load(sys.argv[1]); s = settings(meta['mood'], 'inside=1' in sys.argv); f = {}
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
