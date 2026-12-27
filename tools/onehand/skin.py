"""Bake original skin layers with NumPy, Pillow and DirectXTex texconv.

All paint guides are in thousandths of the shared UV atlas. No model or
texture is needed to build. Triangle area ratios give about 1.83, 2.37 and
2.71 mm per unit on hand, wrist and forearm. The 5x, 6x and 7x detail maps
therefore cover 365, 395 and 387 mm respectively.
"""
from pathlib import Path
import subprocess
import tempfile

import numpy as np
from PIL import Image, ImageDraw

OUT = Path(__file__).resolve().parents[2] / 'mod/apps/lua/NoctisOneHand/textures'

# Relative strengths. Response channels are linear fractions.
TENDONS = 1.0
VEINS = 1.0
FOLDS = 1.0
GRAIN = 1.60
GRAIN_COLOUR = .30
FLUSH = .86
MOTTLING = .89
HAIR = 1.0
SMOOTHNESS = .19
REFLECTANCE = .24

# Dorsal joints and nail beds, index to little finger, then thumb. The palm
# and finger pads are on the other side of the atlas, mostly at v < 890.
FINGERS = [
    [(490, 943), (494.5, 958.5), (499, 971), (501, 982)],
    [(470, 940), (460, 961), (453, 975), (445.5, 984.5)],
    [(454, 928), (435, 941), (425.5, 949), (413.6, 954.4)],
    [(442, 912), (428, 914), (419.5, 916), (408, 918)],
    [(512, 909), (520, 917), (529, 935), (536.5, 942.5)],
]
# Straight paths on the relaxed hand bend a little in UV space.
PATHS = [
    [(500, 894), (495, 913), (492, 930), (490, 944)],
    [(496, 889), (486, 907), (478, 922), (470, 941)],
    [(491, 888), (476, 903), (462, 918), (453, 929)],
    [(484, 884), (468, 895), (451, 904), (441, 913)],
]


def noise(rng, size, frequency):
    """Periodic bicubic noise sampled at pixel centres."""
    grid = rng.standard_normal((frequency, frequency), dtype=np.float32)
    padded = Image.fromarray(np.pad(grid, 2, mode='wrap'))
    return np.asarray(padded.resize((size, size), Image.Resampling.BICUBIC,
                                    box=(2, 2, frequency + 2, frequency + 2)))


def normal(dx, dy):
    scale = .5 / np.sqrt(1 + dx*dx + dy*dy)
    return .5 + np.stack((dx*scale, dy*scale, scale), -1)


def cells(rng, size, nx, ny):
    """Periodic Voronoi furrows. Random seeds in slightly elongated cells."""
    seeds = rng.random((2, ny, nx), dtype=np.float32)
    x = (np.arange(size, dtype=np.float32) + .5) * (nx / size)
    y = (np.arange(size, dtype=np.float32) + .5) * (ny / size)
    ix, iy = x.astype(int), y.astype(int)[:, None]
    x, y = x % 1, (y % 1)[:, None]
    near = second = np.full((size, size), 10, np.float32)
    for j in range(-2, 3):
        for i in range(-2, 3):
            a, b = seeds[:, (iy+j) % ny, (ix+i) % nx]
            d = (x-i-a)**2 + (y-j-b)**2
            second = np.minimum(second, np.maximum(near, d))
            near = np.minimum(near, d)
    return np.exp(-((np.sqrt(second)-np.sqrt(near))/.22)**2)


def micro(rng):
    # Around 1.2 by .8 mm, with a second finer network breaking up the edges.
    size = 2048
    depth = np.clip(.13 + .06*noise(rng, size, 260), .025, .24)
    h = -depth*cells(rng, size, 314, 494) - .055*cells(rng, size, 690, 550)
    h += .023*noise(rng, size, 1100)

    def slope(axis):
        return (np.roll(h, 1, axis) - np.roll(h, -1, axis)) * GRAIN
    return normal(slope(1), slope(0)), h - h.mean()


def gaussian(d, width):
    return np.exp(-.5*(d/width)**2)


def path(x, y, points, width, fade=5):
    """Soft ridge with tapered ends. Use a maximum where branches meet."""
    distance = np.full_like(x, 1e6)
    for (a, b), (c, d) in zip(points, points[1:]):
        u, v = x-a, y-b
        t = np.clip((u*(c-a)+v*(d-b))/((c-a)**2+(d-b)**2), 0, 1)
        distance = np.minimum(distance, (u-t*(c-a))**2 + (v-t*(d-b))**2)
    ridge = np.exp(-.5*distance/width**2)
    for a, b in (points[0], points[-1]):
        ridge *= 1 - np.exp(-.5*((x-a)**2+(y-b)**2)/fade**2)
    return ridge


def hand(x, y):
    def spot(a, b, w, h):
        return gaussian(x-a, w)*gaussian(y-b, h)

    joint = nail = edge = crease = tip = ridge = hollow = 0
    for i, finger in enumerate(FINGERS):
        for j, (a, b) in enumerate(finger[:-1]):
            dx, dy = np.subtract(finger[j+1], (a, b))
            length = np.hypot(dx, dy)
            dx, dy = float(dx/length), float(dy/length)
            along = (x-a)*dx + (y-b)*dy
            across = (x-a)*dy - (y-b)*dx
            w = [5.3, 3.6, 3.0][j]
            joint = np.maximum(joint, gaussian(along, w*1.15)*gaussian(across, w))
            # Short bowed folds with offset, incomplete neighbours.
            skew = [.07, -.13, .04, -.18, .14][i]
            bend = along + skew*across + (.026+.018*np.cos(2*i+j))*across**2
            bend += .14*np.sin(across*1.6+i+j)
            spacing = [.87, 1.09, .98, .78, 1.21][i]
            for shift, offset, strength in [(-1.6, .9, .58), (.15, -.3, 1), (1.35, -1.2, .68)]:
                line = gaussian(bend-shift*spacing, .23)*gaussian(across-offset, w*.54)
                weight = strength*(.87+.22*np.cos(shift+2*i+j))
                crease = np.maximum(crease, weight*line)
        a, b = finger[-1]
        tip = np.maximum(tip, spot(a, b, 4.5, 4.5))
        along = (x-a)*dx + (y-b)*dy
        across = (x-a)*dy - (y-b)*dx
        half = [3.0, 3.0, 2.9, 2.1, 3.3][i]
        plate = (along/(half*1.15))**4 + (across/half)**4
        edge = np.maximum(edge, gaussian(plate-1.25, .64))
        nail = np.maximum(nail, np.clip(1.25-plate, 0, 1))

    # Flexion folds on the palm side. Keep the pads free of nail gloss.
    for a, b, slope in [(391, 845, .25), (381, 843, .23), (390, 872, -.21),
                        (376, 875, -.17), (401, 891, -.54), (390, 897, -.49),
                        (422, 899, -.80), (415, 906, -.88), (428, 817, 1.32)]:
        s = (y-b) - slope*(x-a)
        fold = gaussian(x-a+slope*(y-b)+.035*s*s, .43)*gaussian(s, 3.8)
        crease = np.maximum(crease, .8*fold)
        joint = np.maximum(joint, .45*spot(a, b, 3.8, 3.8))
    for a, b in [(371, 840), (368, 875), (380, 902), (407, 909), (419, 809)]:
        tip = np.maximum(tip, spot(a, b, 5.0, 4.5))

    for i, points in enumerate(PATHS):
        width = [1.24, 1.19, 1.00, .91][i]
        fade = [6, 5, 7, 8][i]
        core = path(x, y, points, width, fade)
        sides = path(x, y, points, 2.45*width, fade)
        a, b = points[-1]
        weight = [.84, 1, .79, .44][i]*(.57+.70*spot(a, b, 15, 18))
        ridge += weight*core
        hollow += weight*(sides-core)

    vein = np.maximum(
        path(x, y, [(502, 903), (491, 907), (484, 912), (475, 914), (463, 913), (456, 916)], .58),
        .7*path(x, y, [(488, 910), (483, 913), (479, 920), (473, 925)], .43, 3))
    web = spot(505, 925, 6.5, 6) + .65*spot(440, 841, 8, 5)
    warmth = np.clip(joint + .56*tip + .77*web - .75*nail, 0, 1)
    gaps = spot(480, 942, 3.7, 6) + spot(459, 936, 3.5, 5) + spot(445, 923, 3, 4)
    height = TENDONS*(.42*ridge - .22*hollow) + VEINS*.14*vein
    height += .095*joint + .063*nail - FOLDS*.11*crease
    shade = TENDONS*(.016*ridge - .105*hollow) - FOLDS*.09*crease
    shade -= .084*gaps + .043*edge + .034*joint
    shade -= .033*spot(505, 927, 4.5, 7)
    return height, shade, joint, nail, warmth, VEINS*vein


def forearm(x, y):
    tendon = path(x, y, [(12, 174), (26, 174), (52, 176)], 1.25, 7)
    crease = 0
    for a, b in [(14, 176), (17.5, 170)]:
        curve = x-a-.009*(y-b)**2+.19*np.sin(y*.81)
        crease += gaussian(curve, .37)*gaussian(y-b, 8)
    crease *= np.clip((195-y)/7, 0, 1)
    return .09*tendon - FOLDS*.085*crease, .008*tendon - FOLDS*.056*crease


def primary(rng):
    # Integrate slopes over each atlas texel. One texel is wider than a fold.
    size, aa = 1024, 4
    fine = noise(rng, size, 890)
    spec = .19 + .024*fine
    gloss = SMOOTHNESS + .043*fine + .022*noise(rng, size, 520)
    reflect = REFLECTANCE + .024*noise(rng, size, 780)
    dx = .007*noise(rng, size, 930)
    dy = .007*noise(rng, size, 930)

    def mean(a):
        return a.reshape(a.shape[0]//aa, aa, -1, aa).mean((1, 3))

    for is_hand, region in [(True, np.s_[808:1024, 356:580]), (False, np.s_[104:260, 0:160])]:
        a, b = region
        step = 1000/(size*aa)
        y, x = np.mgrid[a.start*aa:a.stop*aa, b.start*aa:b.stop*aa].astype(np.float32)
        x, y = (x+.5)*step, (y+.5)*step
        if is_hand:
            h, _, joint, nail, _, _ = hand(x, y)
            joint, nail = mean(joint), mean(nail)
            spec[region] += .025*joint + .33*nail
            gloss[region] += .045*joint + .56*nail
            reflect[region] += .09*nail
            dx[region] += .022*joint*fine[region]
            dy[region] += .022*joint*noise(rng, size, 880)[region]
        else:
            h, _ = forearm(x, y)
        gy, gx = np.gradient(h, step)
        dx[region] -= mean(gx)
        dy[region] -= mean(gy)
    # Stock specular, PBR smoothness, PBR reflectance. Mirrored UVs reverse V.
    yield 'response', np.stack([spec, gloss, reflect], -1)
    yield 'relief-r', normal(dx, dy)
    yield 'relief-l', normal(dx, -dy)


def hairs(rng, size):
    # Supersample tapered hairs in arm detail space, about .75 mm per texel.
    aa = 8
    im = Image.new('L', (size*aa, size*aa))
    draw = ImageDraw.Draw(im)
    for _ in range(1500):
        x, y = rng.uniform(0, size, 2)*aa
        angle = rng.normal(.32, .35)
        length = rng.uniform(5, 10)*size*aa/387
        u, v = length*np.cos(angle), length*np.sin(angle)
        bend = rng.normal(0, .085)
        mid = x+u*.5-v*bend, y+v*.5+u*bend
        value = int(rng.uniform(65, 160))
        # V wraps in the middle of the visible forearm.
        for offset in (0, -im.height, im.height):
            m = (mid[0], mid[1]+offset)
            draw.line([(x, y+offset), m], value)
            draw.line([m, (x+u, y+v+offset)], value//2)
    return np.asarray(im.resize((size, size), Image.Resampling.BOX), np.float32)/255


def colour(rng, grain, part, size, repeat, origin):
    y, x = (np.indices((size, size), dtype=np.float32) + .5) / size
    span = 1000/repeat
    x = (x*span-origin[0]) % span + origin[0]
    y = (y*span-origin[1]) % span + origin[1]
    # Independent pigment fields. At ~380 mm per tile these vary over 3-15 mm.
    red = .6*noise(rng, size, 32) + .4*noise(rng, size, 91)
    brown = .55*noise(rng, size, 57) + .45*noise(rng, size, 124)
    # Keep pigment changes subtle where the three material sections meet.
    if part == 'hand':
        fade = np.clip((y-890-.36*(x-500))/12, 0, 1)
        fade = np.maximum(fade, np.clip((465-x)/24, 0, 1))
    elif part == 'wrist':
        fade = .18 + .74*np.clip(np.minimum(x-10, 33-x)/7, 0, 1)*np.clip((196-y)/9, 0, 1)
    else:
        fade = np.clip((x-35)/12, 0, 1)
    red = np.maximum(red, -.28)*fade
    brown *= fade
    grain = np.asarray(Image.fromarray(grain).resize((size, size), Image.Resampling.BOX))
    texture = .011*noise(rng, size, size) + GRAIN_COLOUR*grain
    value = .964 - MOTTLING*.021*brown
    warmth = vein = 0
    if part == 'hand':
        _, shade, joint, nail, warmth, vein = hand(x, y)
        warmth *= np.clip(.94+.25*red+.12*brown, .6, 1.3)
        value += shade + .022*nail + texture*(1+.65*joint-.75*nail)
    else:
        # Subdue the small wrist island by the hand seam.
        _, shade = forearm(x, y)
        value += shade + (.96 if part == 'wrist' else .76)*texture
        if part == 'arm':
            value -= .034*np.clip((x-34)/86, 0, 1)
            value -= HAIR*hairs(rng, size)*np.clip((x-34)/14, 0, 1)
    marks = {'hand': [(484, 924, .45), (502, 908, .33), (475, 897, .54), (457, 922, .34)],
             'arm': [(53, 187, .36), (70, 168, .45), (83, 191, .27), (111, 144, .38)],
             'wrist': [(23, 162, .32)]}
    for a, b, w in marks[part]:
        value -= .20*gaussian(x-a, w)*gaussian(y-b, w*.84)
    for factor in ([1, .4] if part == 'hand' else [1]):
        flush = FLUSH*factor*warmth + MOTTLING*.20*red
        rgb = np.stack([value + .022*flush - .019*vein,
                        value - .127*flush - .013*vein,
                        value - .096*flush - .011*vein - MOTTLING*.008*brown], -1)
        yield part if factor == 1 else 'hand-soft', rgb


def build():
    rng = np.random.default_rng(6442)
    OUT.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory() as tmp:
        def save(name, rgb):
            im = Image.fromarray(np.uint8(np.clip(rgb*255+.5, 0, 255)))
            if name == 'hand-soft':
                im = im.resize((512, 512), Image.Resampling.LANCZOS)
            im.save(Path(tmp, name+'.png'))

        pores, grain = micro(rng)
        save('pores', pores)
        for name, rgb in primary(rng):
            save(name, rgb)
        for args in [('hand', 1024, 5, (358, 800)), ('arm', 512, 7, (6, 110)),
                     ('wrist', 256, 6, (0, 110))]:
            for name, rgb in colour(rng, grain, *args):
                save(name, rgb)
        # Average vectors in linear space before BC7 compression.
        subprocess.run(['texconv', '-y', '-nogpu', '-bc', 'q', '-f', 'BC7_UNORM',
                        '-m', '0', '-if', 'BOX', '-o', str(OUT),
                        *sorted(str(p) for p in Path(tmp).glob('*.png'))], check=True)


if __name__ == '__main__':
    build()
