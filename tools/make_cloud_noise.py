"""Generates clouds/noctis3D.dds, an original tileable 96^3 RGBA8 noise volume for volumetric clouds.
R: billowy base shape (Perlin remapped by inverted Worley), G: Worley detail, B: finer Worley detail, A: smooth low frequency noise.
Usage: python tools/make_cloud_noise.py"""
import os, struct
import numpy as np

N = 96
rng = np.random.default_rng(20261223)

def worley(cells):
    """1 at feature points falling to 0, tileable."""
    pts = rng.random((cells, cells, cells, 3)); g = (np.arange(N) + .5) / N * cells
    X, Y, Z = np.meshgrid(g, g, g, indexing='ij'); ix, iy, iz = X.astype(int), Y.astype(int), Z.astype(int)
    best = np.full((N, N, N), 9.)
    for dx in (-1, 0, 1):
        for dy in (-1, 0, 1):
            for dz in (-1, 0, 1):
                a, b, c = ix + dx, iy + dy, iz + dz; p = pts[a % cells, b % cells, c % cells]
                best = np.minimum(best, (a + p[..., 0] - X) ** 2 + (b + p[..., 1] - Y) ** 2 + (c + p[..., 2] - Z) ** 2)
    return np.clip(1 - np.sqrt(best), 0, 1)

def perlin(cells):
    a = rng.normal(size=(cells, cells, cells, 3)); a /= np.linalg.norm(a, axis=-1, keepdims=True); g = (np.arange(N) + .5) / N * cells
    X, Y, Z = np.meshgrid(g, g, g, indexing='ij'); i = [q.astype(int) for q in (X, Y, Z)]; f = [q - np.floor(q) for q in (X, Y, Z)]
    s = [t * t * t * (t * (t * 6 - 15) + 10) for t in f]; out = 0
    for dx in (0, 1):
        for dy in (0, 1):
            for dz in (0, 1):
                gr = a[(i[0] + dx) % cells, (i[1] + dy) % cells, (i[2] + dz) % cells]
                w = (s[0] if dx else 1 - s[0]) * (s[1] if dy else 1 - s[1]) * (s[2] if dz else 1 - s[2])
                out = out + w * (gr[..., 0] * (f[0] - dx) + gr[..., 1] * (f[1] - dy) + gr[..., 2] * (f[2] - dz))
    return out

def norm(x, lo=.5, hi=99.5): a, b = np.percentile(x, (lo, hi)); return np.clip((x - a) / (b - a), 0, 1)
def fbm(f, cells, n=3, gain=.5): return sum(f(cells * 2 ** i) * gain ** i for i in range(n)) / sum(gain ** i for i in range(n))

base_perlin = norm(fbm(perlin, 4, 4)); base_worley = norm(fbm(worley, 4))
shape = norm(np.clip((base_perlin - (base_worley - 1)) / (1 - (base_worley - 1) + 1e-6), 0, 1))
vol = np.stack([shape, norm(fbm(worley, 6)), norm(fbm(worley, 12, 2)), norm(fbm(perlin, 2, 3))], -1)
data = (vol.transpose(2, 1, 0, 3) * 255 + .5).astype(np.uint8)              # DDS order: z, y, x

# Header is the same as in the stock noise3D.dds apart from its size, which is known to load: BGRA, no mips
data = data[..., [2, 1, 0, 3]]
head = b'DDS ' + struct.pack('<31I', 124, 8392711, N, N, 0, N, *[0] * 12, 32, 65, 0, 32, 0xFF0000, 0xFF00, 0xFF, 0xFF000000, 4098, 2097152, 0, 0, 0)
assert len(head) == 128
out = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), 'mod', 'extension', 'weather', 'noctis_realism', 'clouds', 'noctis3D.dds')
open(out, 'wb').write(head + data.tobytes()); print(out, os.path.getsize(out), [round(float(c), 3) for c in vol.mean((0, 1, 2))])
