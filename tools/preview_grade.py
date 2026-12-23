"""Offline preview: runs probe frames (tools/probe_hdr.py) through a NumPy mirror of noctis_grade.hlsl and writes a contact
sheet. Left: Natural_Mod_Base for comparison, right: Noctis. Also prints display percentiles. No game needed.
Usage: python tools/preview_grade.py <probe folder> <sheet.png> [filter exposure] [response]"""
import glob, json, os, re, sys
import numpy as np
from PIL import Image

CHROMA, BLEACH, HUE = .25, .3, .35
NEW = True
LUMA = np.array([.2126, .7152, .0722])
def srgb(x): x = np.maximum(x, 0); return np.where(x < .0031308, 12.92 * x, 1.055 * x ** (1 / 2.4) - .055)
def smooth(a, b, x): t = np.clip((x - a) / (b - a), 0, 1); return t * t * (3 - 2 * t)
def lerp(a, b, t): return a + (b - a) * t
def sat(x): return np.clip(x, 0, 1)

def natural(x, m=.22, l=.4, c=1.33):
    x = srgb(x) * .31
    l0 = (1 - m) * l; s0 = m + l0; s1 = m + l0; c2 = 1 / (1 - s1)
    t = sat(x / m); w0 = 1 - t * t * (3 - 2 * t); w2 = (x >= s0) * 1.; w1 = 1 - w0 - w2
    return (m * (np.maximum(x, 1e-9) / m) ** c * w0 + x * w1 + (1 - (1 - s1) * np.exp(-c2 * (x - s0))) * w2) ** (1 / 1.4)

def curve_params(a, d, hdr, mi, mo):
    ad = a * d; den = (hdr ** ad - mi ** ad) * mo
    return a, ad, (hdr ** a * mo - mi ** a) / den, (hdr ** ad * mi ** a - hdr ** a * mi ** ad * mo) / den

def tint(mood, day, over, twi, nig):
    v = np.array(day); v = lerp(v, np.array(over), mood['overcast']); v = lerp(v, np.array(nig), mood['night']); v = lerp(v, np.array(twi), mood['twilight'])
    return v / (v @ LUMA)

def moods(d, day, tw, night): return lerp(lerp(day, night, d['night'] ** 2), tw, d['twilight'])
def grade(scene, d, exposure, response, curve, z=None, sky=None):
    """`scene` is linear light in the common range (HDR buffer * 45). Constants mirror noctis_state.lua."""
    m = dict(night=d['night'], twilight=d['twilight'], overcast=sat((1 - d['clear']) * d['clouds']) * (1 - d['night']))
    ev = 0.15 * m['twilight'] - 0.1 * m['night'] + 0.1 * m['overcast']
    c = np.maximum(scene, 0); sl = np.maximum((c @ LUMA)[..., None], 1e-9)
    chroma = moods(d, .5, .5, .3) if NEW else CHROMA
    if NEW:  # contrast around a pivot: ground by day, sky separately, it has no dark materials to rescue
        r = moods(d, .68, .62, .57); pv = .45; sk = np.zeros_like(sl) if sky is None else sky[..., None]
        rs = moods(d, .95, 1.10, .6); ps = 2 ** moods(d, 3.3, 1.6, -5)
        r = lerp(r, rs, sk); gain = lerp(pv ** (response - r), ps ** (response - r), sk)
        c = gain * lerp(c ** r, c / sl * sl ** r, lerp(chroma, .8, sk))
    else: c = lerp(c ** response, c / sl * sl ** response, chroma)
    c = c * exposure ** 2.2 * 2 ** ev
    c = c * tint(m, (1.012, 1, .98), (1, 1, 1.01), (1.01, 1, 1), (.955, 1, 1.09) if NEW else (1, 1, .99))
    lum = (c @ LUMA)[..., None]
    c = lerp(c, lum * np.array([.96, 1, 1.08]), .45 * m['night'] * sat(1 - lum / .035))
    green = sat((c[..., 1:2] - np.maximum(c[..., :1], c[..., 2:])) / np.maximum(c[..., 1:2], 1e-5) * 3.2 - .08) * .6 * (1 - m['night']) * sat(1.6 - lum)
    c = np.concatenate([lerp(c[..., :1], c[..., 1:2] * .93, green * .62), c[..., 1:2] * (1 - .07 * green), c[..., 2:] * (1 - .12 * green)], -1)
    blue = sat((c[..., 2:] - np.maximum(c[..., :1], c[..., 1:2])) / np.maximum(c[..., 2:], 1e-5) * 2) * .5 * (1 - m['night']) * (1 - m['twilight'])
    c = lerp(c, (c @ LUMA)[..., None], .22 * blue); c = c * np.concatenate([np.ones_like(blue), 1 + .035 * blue, np.ones_like(blue)], -1)
    lum = np.maximum((c @ LUMA)[..., None], 1e-6)
    lo = tint(m, (.99, 1, 1.02), (.99, 1, 1.02), (.975, 1, 1.045), (.90, 1.0, 1.10) if NEW else (.98, 1, 1.035)); hi = tint(m, (1.03, 1, .955), (1.015, 1, .985), (1.07, .995, .91), (1.035, 1, .95))
    c = c * lerp(lo, hi, smooth(-4.2, 3, np.log2(lum / .18)))
    cabin = lerp(lerp(4., 1.3, m['night']), 5.5, m['twilight']) if d['interior'] else 0
    world = lerp(.35, 1.2, sat(m['night'] * 2))
    lift = world if z is None else np.where(z > 3.5, world, max(cabin, world))[..., None]
    c = c * (1 + lift * .012 / (.012 + lum))
    if NEW:  # shade is lit by blue sky, but eyes and cameras adapt to it: calm the blue down in dark tones
        lum = (c @ LUMA)[..., None]; b = sat((c[..., 2:] - c[..., :1]) / np.maximum(c[..., 2:], 1e-5) * 3) * (1 - m['night']) * (1 - smooth(.05, .35, lum)); c = lerp(c, lum, .55 * b * (1 if z is None else (z > 3.5)[..., None]))
    if NEW: lum = np.maximum((c @ LUMA)[..., None], 1e-6); c = c * (lum / .18) ** lerp(.26, .24, m['night'])
    c = lerp((c @ LUMA)[..., None], c, 1.16 if NEW else 1.1)
    c = np.maximum(c, 1e-6); A, AD, B, C = curve_params(*curve)
    T = lambda x: x ** A / (x ** AD * B + C)
    peak = c.max(-1, keepdims=True); po = sat(T(peak)); ratio = lerp(c / peak, 1, BLEACH * po ** 6)
    return srgb(lerp(sat(T(c)), po * ratio, HUE))

if __name__ == '__main__':
    exposure = float(sys.argv[3]) if len(sys.argv) > 3 else .39
    response = float(sys.argv[4]) if len(sys.argv) > 4 else 1
    curve = (1.22, .95, 12, .18, .18) if len(sys.argv) <= 5 else tuple(map(float, sys.argv[5].split(',')))
    cells = []
    files = sorted(glob.glob(sys.argv[1] + '/frame*.json'), key=lambda f: int(re.search(r'(\d+)\.json', f).group(1)))
    for f in files:
        d = json.load(open(f)); a = np.array(d['data']).reshape(54, 96, 3) * 45
        g = np.clip(grade(a, d, exposure, response, curve), 0, 1)
        lum = g @ LUMA
        print('%-13s sunY %+.2f night %.2f tw %.2f bm %4.1f %s | scene p10 %.4f p50 %.4f p90 %.3g | display p10 %.2f p25 %.2f p50 %.2f p75 %.2f p95 %.2f' % (
            os.path.basename(f), d['sunY'], d['night'], d['twilight'], d['bm'], 'cockpit' if d['interior'] else 'outside',
            *np.percentile(a @ LUMA, (10, 50, 90)), *np.percentile(lum, (10, 25, 50, 75, 95))))
        cells.append(np.concatenate([np.clip(natural(a), 0, 1), np.ones((54, 1, 3)), g, np.ones((54, 3, 3))], 1))
    while len(cells) % 2: cells.append(np.ones_like(cells[0]))
    rows = [np.concatenate(cells[i:i + 2] , 1) for i in range(0, len(cells), 2)]
    sheet = np.concatenate([np.concatenate([r, np.ones((2,) + r.shape[1:])], 0) for r in rows], 0)
    im = Image.fromarray((sheet * 255).astype('uint8')); im.resize((im.width * 4, im.height * 4), 0).save(sys.argv[2])
