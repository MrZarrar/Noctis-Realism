"""Build original skin layers. Requires numpy, Pillow and DirectXTex texconv on PATH.
No model, skin image or other art is an input. Coordinates below are hand-placed
paint guides in thousandths of UV space. Both arms use the same UVs.

For an independent density check on a local model, sum triangle areas in metres
and in UV space separately. 1000 * sqrt(sum_m2 / sum_uv) gives mm per UV unit.
Hand 1826, wrist 2371, forearm 2710. With 5, 6, 7 repeats, a tile spans
365, 395, 387 mm respectively. Colour and detail normal share that multiplier.
"""
from pathlib import Path
import subprocess
import tempfile
import numpy as np
from PIL import Image

OUT = Path(__file__).resolve().parents[2] / 'mod/apps/lua/NoctisOneHand/textures'
# Base knuckle, two joints, nail centre
FINGERS = [
    [(491, 941), (495, 959), (499, 970), (502, 979)],
    [(470, 939), (460, 961), (453, 975), (449, 984)],
    [(454, 927), (436, 941), (426, 950), (418, 955)],
    [(442, 909), (428, 914), (419, 916), (412, 918)],
    [(511, 910), (520, 917), (528, 936), (533, 944)],
]
VEINS = [
    [(485, 891), (481, 898), (481, 904), (475, 912), (474, 917), (466, 925)],
    [(481, 904), (487, 915), (486, 921), (481, 929)],
    [(475, 912), (464, 914), (457, 910), (451, 911)],
    [(492, 896), (498, 903), (497, 913), (503, 921)],
    [(32, 177), (41, 177), (53, 180), (68, 179), (85, 185), (98, 183)],
    [(53, 180), (62, 175), (64, 171), (76, 166)],
    [(32, 165), (41, 165), (53, 169), (66, 170)],
]


def noise(rng, size, frequency):
    """Periodic bicubic value noise, sampled at pixel centres."""
    grid = rng.standard_normal((frequency, frequency), dtype=np.float32)
    padded = Image.fromarray(np.pad(grid, 2, mode='wrap'))
    return np.asarray(padded.resize((size, size), Image.Resampling.BICUBIC,
                                    box=(2, 2, frequency + 2, frequency + 2)))


def normal(dx, dy):
    scale = .5 / np.sqrt(1 + dx*dx + dy*dy)
    return .5 + np.stack((dx*scale, dy*scale, scale), -1)


def micro(rng):
    # A seamless, warped network of two families of shallow furrows.
    # Integer cycles close over tile edges. Pitch ~0.93 and 1.16 mm.
    size = 2048
    y, x = (np.indices((size, size), dtype=np.float32) + .5) / size
    h = noise(rng, size, 820) * .011
    for a, b in [(332, 238), (-246, 211)]:
        phase = a*x + b*y + 1.22*noise(rng, size, 55) + .17*noise(rng, size, 230)
        line = np.exp(-23 * (phase - np.rint(phase))**2)
        h -= line * np.clip(.078 + .037*noise(rng, size, 163), 0, .13)
    # Random subpixel pore pits. Both the splat and the slope wrap at edges.
    px, py = rng.uniform(0, size, (2, 92000))
    radius = rng.uniform(.46, .87, len(px))
    for j in range(-2, 3):
        for i in range(-2, 3):
            u, v = px.astype(int)+i, py.astype(int)+j
            pit = ((u-px)**2 + (v-py)**2) / radius**2
            np.add.at(h, (v % size, u % size), -.15*np.exp(-pit))
    def slope(axis):
        return (np.roll(h, 1, axis) - np.roll(h, -1, axis)) * .85
    return normal(slope(1), slope(0))


def paint(rng, size, part):
    # Invert detail UV wrap, keeping each painted island within one tile.
    repeat, start = {'atlas': (1, (0, 0)), 'hand': (5, (.358, .8)),
                     'arm': (7, (.006, .11))}[part]
    y, x = (np.indices((size, size), dtype=np.float32) + .5) / size
    x = ((x - start[0]*repeat) % 1 / repeat + start[0]) * 1000
    y = ((y - start[1]*repeat) % 1 / repeat + start[1]) * 1000

    def spot(point, width, length=None, axis=(1, 0)):
        u, v = x-point[0], y-point[1]
        a, b = axis
        return np.exp(-.5 * (((u*a+v*b)/(length or width))**2 + ((u*b-v*a)/width)**2))

    def stroke(points, width):
        distance = np.full_like(x, 1e6)
        for (a, b), (c, d) in zip(points, points[1:]):
            u, v = x-a, y-b
            t = np.clip((u*(c-a)+v*(d-b))/((c-a)**2+(d-b)**2), 0, 1)
            distance = np.minimum(distance, (u-t*(c-a))**2 + (v-t*(d-b))**2)
        return np.exp(-.5*distance/width**2)

    joint = nail = crease = tip = tendon = vein = 0
    for i, finger in enumerate(FINGERS):
        for j, p in enumerate(finger[:3]):
            direction = np.subtract(finger[j+1], p)
            axis = direction/np.linalg.norm(direction)
            joint = np.maximum(joint, spot(p, [5.6, 3.8, 3][j]))
            for offset in (-1.25, .35, 1.5):
                strength = .45 if i == 4 else 1
                crease = np.maximum(crease, strength*spot(p + offset*axis, .34, 3, (-axis[1], axis[0])))
        nail = np.maximum(nail, spot(finger[-1], 2.15, 3.2, axis))
        tip = np.maximum(tip, spot(finger[-1], 5.1))
        if i < 4:
            origin = (499-4*i, 900-2*i)
            ridge = stroke([origin, finger[0]], 1.95)
            tendon += ridge * (1-spot(origin, 7)) * (1-spot(finger[0], 5))
    for path in VEINS:
        vein = np.maximum(vein, stroke(path, .94)*(1-spot(path[0], 4))*(1-spot(path[-1], 4)))
    tendon += .65 * stroke([(28, 172), (56, 173), (81, 172)], 1.7) * spot((52, 172), 19)
    fine = noise(rng, size, size//2)
    patch = noise(rng, size, size//12)
    if part == 'atlas':
        # Stock R = specular, G = exponent and cube sharpness, B = cube gain.
        # PBR ignores R (metalness fixed at zero), maps G to smoothness and B to F0.
        shine = .55 + .12*joint + .27*nail - .24*crease + .035*patch + .039*fine
        gloss = .50 + .16*joint + .42*nail - .31*crease + .055*patch + .042*fine
        reflect = .53 + .07*joint + .16*nail - .13*crease + .026*fine
        yield 'response', np.stack([shine, gloss, reflect], -1)
        # Primary normal works even where opaque diffuse alpha masks stock detail.
        height = .59*joint + .30*nail - .14*crease + .52*tendon + .14*vein
        dy, dx = np.gradient(height, 1000/size)
        dx += .018*fine
        dy += .018*noise(rng, size, size//2)
        yield 'relief-r', normal(-dx, -dy)
        yield 'relief-l', normal(-dx, dy)  # mirrored UV handedness
        return
    # Multiplicative colour. White is neutral, including on the deepest tones.
    warmth = np.clip(.85*joint + .58*tip - .45*nail, 0, 1)
    value = .978 + .008*patch + .006*fine + .012*tendon - .049*crease
    if part == 'arm':
        # Fade the adjustment over the forearm instead of stepping at the cuff.
        value -= .019 * np.clip((x-34)/30, 0, 1)
    for factor in ([1, .4] if part == 'hand' else [1]):
        rgb = np.stack([value + .015*factor*warmth - .053*vein,
                        value - .084*factor*warmth - .018*vein,
                        value - .057*factor*warmth - .008*vein], -1)
        yield part if factor == 1 else 'hand-soft', rgb


def build():
    rng = np.random.default_rng(6442)
    OUT.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory() as tmp:
        def save(name, rgb, size=None):
            im = Image.fromarray(np.uint8(np.clip(rgb*255+.5, 0, 255)))
            if size:
                im = im.resize((size, size), Image.Resampling.LANCZOS)
            im.save(Path(tmp, name+'.png'))
        save('pores', micro(rng))
        for part, size in [('atlas', 1024), ('hand', 1024), ('arm', 512)]:
            for name, rgb in paint(rng, size, part):
                save(name, rgb, 512 if name == 'hand-soft' else None)
        save('wrist', np.full((8, 8, 3), .978))
        # Box average tangent vectors in linear space before compression. The
        # small slopes cancel towards flat at distance. Never filter as sRGB.
        subprocess.run(['texconv', '-y', '-nogpu', '-bc', 'q', '-f', 'BC7_UNORM',
                        '-m', '0', '-if', 'BOX', '-o', str(OUT),
                        *sorted(str(p) for p in Path(tmp).glob('*.png'))], check=True)


if __name__ == '__main__':
    build()
