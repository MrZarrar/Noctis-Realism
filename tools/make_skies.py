"""Makes the dusk and night skies from public domain (CC0) photographs of Poly Haven: evening_road_01, belfast_sunset, kloppenheim_06 and
kloppenheim_07, all "puresky", 8K HDR. Shapes, light and detail of clouds stay as photographed, colours are moved.
Usage: python tools/make_skies.py <folder with <name>.npy, float RGB of the top 2117 rows> <out folder> [scale for a quick preview]
Output: PNG with (value / 1.5) ^ (1 / 3), to be compressed with texconv -f BC7_UNORM -m 0 -sepalpha (without -sepalpha the sky between clouds turns black. cars reflect the small mips). Covers -3 to 90 degrees of elevation."""
import sys, os, numpy as np
from PIL import Image

LUMA = np.array([.2126, .7152, .0722])
sm = lambda a, b, x: (lambda t: t * t * (3 - 2 * t))(np.clip((x - a) / (b - a), 0, 1))
mix = lambda a, b, t: a + (b - a) * t
lum = lambda c: (c * LUMA).sum(-1, keepdims=True)

def ramp(h, colours):
    stops = [0, 5, 14, 32, 65]; o = np.broadcast_to(np.array(colours[0], float), h.shape[:-1] + (3,)).copy()
    for i in range(1, 5): o = mix(o, np.array(colours[i], float), sm(stops[i - 1], stops[i], h))
    return o

def blur(x, r):
    """Wide blur of brightness in stops, wraps around horizontally"""
    h, w = x.shape[:2]; s = max(1, int(r / 8)); q = np.log2(np.maximum(x[..., 0], 1e-4))
    q = np.asarray(Image.fromarray(q.astype('f4')).resize((w // s, h // s), Image.BOX)); n = int(3 * r / s); g = np.exp(-.5 * (np.arange(-n, n + 1) / (r / s)) ** 2); g /= g.sum()
    q = np.stack([np.convolve(a, g, 'valid') for a in np.pad(q, ((0, 0), (n, n)), 'wrap')]); q = np.stack([np.convolve(a, g, 'valid') for a in np.pad(q, ((n, n), (0, 0)), 'edge').T]).T
    q = np.pad(q, ((0, 0), (2, 2)), 'wrap'); return 2 ** np.asarray(Image.fromarray(q.astype('f4')).resize((w + 4 * s, h), Image.BICUBIC))[:, 2 * s:2 * s + w, None]

# Colours by elevation of 0, 5, 14, 32 and 65 degrees: open sky and lit clouds. own: share of real colours of the photograph
SKIES = {
    'dusk_gold': dict(src='evening_road_01', sun=.596, own=.22, detail=1.45, level=.27, deep=1.4, edge=(.62, .98),
        sky=[(1.0, .43, .10), (.74, .30, .13), (.36, .19, .20), (.15, .14, .25), (.06, .085, .19)],
        lit=[(1.15, .48, .09), (1.15, .40, .09), (.98, .31, .13), (.62, .22, .20), (.30, .15, .22)]),
    'dusk_rose': dict(src='belfast_sunset', sun=.605, own=.25, detail=1.45, level=.27, deep=1.3, edge=(.62, 1.0),
        sky=[(1.0, .34, .13), (.70, .22, .20), (.38, .16, .28), (.19, .13, .31), (.10, .10, .26)],
        lit=[(1.1, .36, .12), (.95, .26, .20), (.62, .20, .30), (.33, .16, .33), (.17, .12, .29)]),
    # Real nights are close to black. A trace of afterglow and of the city stays at the horizon
    'night_clear': dict(src='kloppenheim_06', sun=.612, own=.15, detail=1.15, level=.048, deep=1.25, edge=(.55, .95),
        sky=[(.95, .56, .56), (.56, .38, .50), (.24, .24, .42), (.10, .15, .30), (.055, .095, .20)],
        lit=[(1.10, .68, .62), (.82, .54, .58), (.50, .40, .54), (.30, .29, .43), (.19, .21, .34)]),
    'night_clouds': dict(src='kloppenheim_07', sun=.252, own=.30, detail=1.5, level=.034, deep=1.2, edge=(.60, .92),
        sky=[(1.0, .62, .52), (.66, .46, .48), (.36, .32, .44), (.20, .22, .36), (.13, .16, .29)],
        lit=[(1.1, .70, .56), (.86, .60, .56), (.58, .49, .56), (.42, .39, .50), (.32, .32, .44)]),
}
# A second set, so evenings differ. Same colours unless noted
SKIES['dusk_gold2'] = {**SKIES['dusk_gold'], **dict(src='scythian_tombs', sun=.599, detail=1.6, level=.25, edge=(.74, 1.12))}
SKIES['dusk_rose2'] = {**SKIES['dusk_rose'], **dict(src='industrial_sunset', sun=.601, detail=1.6, level=.26, edge=(.50, .80),
    lit=[(1.15, .40, .10), (1.05, .30, .16), (.80, .23, .26), (.46, .18, .32), (.22, .13, .30)])}
SKIES['night_clear2'] = {**SKIES['night_clear'], **dict(src='qwantani_night', sun=.558, own=.2, detail=1.5, level=.050, edge=(3, 4), swap=False)}
SKIES['night_clouds2'] = {**SKIES['night_clouds'], **dict(src='table_mountain_2', sun=.638, detail=1.25, level=.040, edge=(.55, 1.05), swap=True)}
SKIES['night_clear']['swap'] = True

def grade(name, folder, scale=1):
    k = SKIES[name]; a = np.load(os.path.join(folder, k['src'] + '.npy')).astype('f4').transpose(1, 2, 0)[::scale, ::scale]
    h, w = a.shape[:2]; e = (90 - (np.arange(h) + .5) * scale * 180 / 4096)[:, None, None]; el = np.maximum(e, 0) * np.ones((h, w, 1))
    u = (np.arange(w) + .5) / w; toward = (.5 + .5 * np.cos((u - k['sun']) * 2 * np.pi))[None, :, None]
    L = np.maximum(lum(a), 1e-4); L = np.minimum(L, np.percentile(L, 99.3))
    cloud = sm(*k['edge'], a[..., :1] / np.maximum(a[..., 2:], 1e-4)); cloud *= sm(-1, 6, e)
    base = blur(L, 520 / scale); detail = np.clip((L / base), .12, 5) ** k['detail']; detail = detail / (1 + .22 * np.maximum(detail - 1, 0))
    hs = el * mix(1.25, .85, toward)
    c = mix(ramp(hs, k['sky']), ramp(hs, k['lit']), cloud)
    own = a / L; own = own / np.maximum(lum(own), 1e-4); c = c * mix(1, own, k['own'])
    top = c.max(-1, keepdims=True); c = top * (c / top) ** k['deep']
    c = c * detail * k['level'] * mix(.62, 1.1, toward ** 1.5 if 'dusk' in name else .7)
    if k.get('swap'): # taken before sunset: the part with sun rays is covered by the opposite side, softly
        d = np.abs((u - k['sun'] + .5) % 1 - .5); t = (1 - sm(.13, .24, d))[None, :, None]
        c, cloud = [mix(q, np.roll(q, w // 2 - w // 12, 1), t) for q in (c, cloud)]
    return np.clip(c, 0, 1.5), cloud

if __name__ == '__main__':
    s = int(sys.argv[3]) if len(sys.argv) > 3 else 1
    for n in SKIES:
        c, cloud = grade(n, sys.argv[1], s); al = np.clip(cloud if n.startswith('night_clear') else np.maximum(cloud, sm(.7, 1.1, lum(c) / SKIES[n]['level'] / .4)), 0, 1)
        o = np.concatenate([(c / 1.5) ** (1 / 3), al], -1)
        # Channel by channel: with alpha Pillow drops colour where it is 0
        if s == 1: o = np.clip(np.stack([np.asarray(Image.fromarray(o[..., i].astype('f4')).resize((4096, 1024), Image.BICUBIC)) for i in range(4)], -1), 0, 1)
        assert (o[..., :3].max(-1) > .02).all(), n + ' has holes'
        Image.fromarray((o * 255 + .5).astype('u1')).save(os.path.join(sys.argv[2], n + '.png'))
