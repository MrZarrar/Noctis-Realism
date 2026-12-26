"""One hand steering, prototype of NoctisOneHand.lua. python pose.py : renders the cockpit view for several wheel angles"""
import sys, numpy as np
from PIL import Image, ImageDraw
from rig import Rig
D = 'DRIVER:'; un = lambda v: v / max(np.linalg.norm(v), 1e-9)
def rot(axis, a):
    x, y, z = un(np.array(axis, float)); c, s = np.cos(a), np.sin(a); C = 1 - c
    return np.array([[c + x * x * C, x * y * C + z * s, x * z * C - y * s], [y * x * C - z * s, c + y * y * C, y * z * C + x * s], [z * x * C + y * s, z * y * C - x * s, c + z * z * C]])
def swing(a, b):
    a, b = un(a), un(b); c = np.cross(a, b); s = np.linalg.norm(c)
    return np.eye(3) if s < 1e-6 else rot(c / s, np.arctan2(s, a @ b))
def smooth(a, b, x): t = np.clip((x - a) / (b - a), 0, 1); return t * t * (3 - 2 * t)
P = dict(phi0=38, radius=.188, tube=.017, follow=.30, thigh=.50)
def solve(r, theta, p=P):
    """theta: wheel angle in radians, positive clockwise for the driver. Returns world matrices of all bones"""
    L = r.local(50); W = r.world(L)
    # the wheel turns about its own axis: car space of a steady wheel
    C, X, Y, Z = r.W[3, :3], *(un(r.W[i, :3]) for i in range(3))
    phi = np.radians(p['phi0']) + theta
    radial = -X * np.sin(phi) + Y * np.cos(phi); tangent = -X * np.cos(phi) - Y * np.sin(phi)
    i = p['phi0'] / 360 * len(r.rim); j = int(i); rr, rz, rt = r.rim[j % len(r.rim)] * (1 - i + j) + r.rim[(j + 1) % len(r.rim)] * (i - j); rim = C + radial * rr + Z * rz; turn = smooth(np.radians(25), np.radians(80), abs(theta))
    S = W[D + 'RIG_Arm_R'][3, :3]
    # Fingers point away from the elbow, in the plane of the wheel, and follow the rim a bit
    elbow = S + np.array([-.06, -.20, .20]); f = rim - elbow; f = f - Z * (f @ Z); f = un(un(f) * (1 - p['follow']) + un(radial * max(0, radial @ un(f)) + un(f) * .3) * p['follow'])
    tilt = np.radians(18) * (1 - turn) + np.radians(6)      # wrist lower than the knuckles, so the hand lies over the rim
    f = un(f * np.cos(tilt) + Z * np.sin(tilt)); side = un(np.cross(Z, f)); n = un(np.cross(f, side)); n = n if n @ Z > 0 else -n
    contact = .092 * (1 - turn) + .062 * turn               # what lies on the rim: base of the fingers, or the palm when turning
    wrist = rim - n * (rt + .013) - f * contact
    arm(r, W, 'R', wrist, f, n, np.array([-.55, -.8, -.1]))
    over = max(0, radial @ f); fingers(r, W, 'R', (np.array([34, 40, 26]) + np.array([12, 16, 8]) * over) * (1 - turn) + np.array([9, 13, 9]) * turn)
    # The left hand rests on the thigh
    a, b = W[D + 'RIG_Leg_L'][3, :3], W[D + 'RIG_Shin_L'][3, :3]; t = un(b - a); up = un(np.array([0, 1, 0]) - t * t[1])
    wrist = a + (b - a) * p['thigh'] + up * .098 + np.array([.012, 0, 0]); f = un(t + np.array([-.38, 0, 0]) - up * .10); n = un(-up + f * (up @ f))
    arm(r, W, 'L', wrist, f, n, np.array([.75, -.35, -.5])); fingers(r, W, 'L', np.array([16, 20, 14]))
    return W
def put(W, name, R, pos): m = np.eye(4); m[:3, :3] = R; m[3, :3] = pos; W[D + name] = m
def arm(r, W, s, wrist, f, n, pole):
    A, F, E, H = (f'RIG_{k}_{s}' for k in ('Arm', 'ForeArm', 'ForeArm_END', 'HAND'))
    S = W[D + A][3, :3]; ln = lambda k: np.linalg.norm(r.bind[D + k][3, :3]); sc = np.linalg.norm(W[D + A][0, :3]); a, e, h = ln(F) * sc, ln(E) * sc, ln(H) * sc; b = e + h
    v = wrist - S; d = np.linalg.norm(v); v = v / d; d = min(d, (a + b) * .995); wrist = S + v * d
    q = pole - v * (pole @ v); q = un(q); c = (a * a + d * d - b * b) / (2 * a * d); el = S + v * a * c + q * a * np.sqrt(max(0, 1 - c * c))
    RA, RF = W[D + A][:3, :3], W[D + F][:3, :3]; pass
    da, df = un(el - S), un(wrist - el)
    put(W, A, RA @ swing(-RA[1], da), S); RF = RF @ swing(-RF[1], df)
    x = n if s == 'R' else -n; y = -f; z = np.cross(x, y); RH = np.array([x, y, z]) * sc
    # twist of the hand about the forearm, shared by its two bones
    rel = RH @ swing(-RH[1], df); tw = np.arctan2(np.cross(RF[2], rel[2]) @ df, RF[2] @ rel[2])
    put(W, F, RF @ rot(df, tw * .25), el); put(W, E, RF @ rot(df, tw * .65), el + df * e); put(W, H, RH, wrist)
def fingers(r, W, s, curl):
    k = (1, 4) if s == 'R' else (-1, 1); H = W[D + f'RIG_HAND_{s}']
    for j, nm in enumerate(('Index', 'Middle', 'Ring', 'Pinkie')):
        M = H
        for i in range(3):
            n = D + f'HAND_{nm}{k[1] + i}'; B = r.bind[n].copy(); spread = (j - 1.3) * np.radians(3.2) * (i == 0)
            B[:3, :3] = rot([0, 0, 1], np.radians(curl[i] * (1 + .10 * j)) * k[0]) @ rot([1, 0, 0], spread) ; M = B @ M; W[n] = M
    M = H
    for i, a in enumerate((8, 12, 14)):
        n = D + f'HAND_{s}_Thumb{i + 1}'; B = r.bind[n].copy(); B[:3, :3] = rot([0, 0, 1], np.radians(a) * k[0] * .8) @ rot([1, 0, 0], np.radians([-30, 8, 12][i])); M = B @ M; W[n] = M
def torus(r, theta, R, t):
    u, v = np.meshgrid(np.linspace(0, 2 * np.pi, 97)[:-1], np.linspace(0, 2 * np.pi, 13)[:-1], indexing='ij')
    p = np.stack([(R + t * np.cos(v)) * np.cos(u), (R + t * np.cos(v)) * np.sin(u), t * np.sin(v)], -1).reshape(-1, 3); i = np.arange(96 * 12).reshape(96, 12)
    a, b, c, d = i, np.roll(i, -1, 0), np.roll(np.roll(i, -1, 0), -1, 1), np.roll(i, -1, 1); T = np.concatenate([np.stack([a, b, c], -1).reshape(-1, 3), np.stack([a, c, d], -1).reshape(-1, 3)])
    q = p @ rot([0, 0, 1], 0) @ r.W[:3, :3] + r.W[3, :3]; bar = []
    return q, T
def render(objs, eye, look, fov, size):
    w, h = size; f = un(np.array(look, float)); right = un(np.cross(f, [0, 1, 0])) ; up = np.cross(right, f);
    if right[0] > 0: right = -right
    img = np.full((h, w, 3), (.55, .62, .70)); zb = np.full((h, w), 1e9); k = h / 2 / np.tan(np.radians(fov / 2)); sun = un(np.array([.3, .8, -.45]))
    for V, T, col in objs:
        q = V - eye; cx, cy, cz = q @ right, q @ up, q @ f; ok = cz > .05; sx, sy = w / 2 + cx / np.maximum(cz, .05) * k, h / 2 - cy / np.maximum(cz, .05) * k
        N = np.zeros_like(V); fn = np.cross(V[T[:, 1]] - V[T[:, 0]], V[T[:, 2]] - V[T[:, 0]]); [np.add.at(N, T[:, i], fn) for i in range(3)]; N /= np.maximum(np.linalg.norm(N, axis=1), 1e-9)[:, None]
        for t in T[ok[T].all(1)]:
            x, y = sx[t], sy[t]; x0, x1, y0, y1 = int(max(0, x.min())), int(min(w - 1, x.max() + 1)), int(max(0, y.min())), int(min(h - 1, y.max() + 1))
            if x0 > x1 or y0 > y1: continue
            ar = (x[1] - x[0]) * (y[2] - y[0]) - (x[2] - x[0]) * (y[1] - y[0])
            if abs(ar) < 1e-6: continue
            X, Y = np.meshgrid(np.arange(x0, x1 + 1), np.arange(y0, y1 + 1)); a = ((x[1] - X) * (y[2] - Y) - (x[2] - X) * (y[1] - Y)) / ar; b = ((x[2] - X) * (y[0] - Y) - (x[0] - X) * (y[2] - Y)) / ar; c = 1 - a - b
            m = (a >= -.001) & (b >= -.001) & (c >= -.001); z = a * cz[t[0]] + b * cz[t[1]] + c * cz[t[2]]; m &= z < zb[y0:y1 + 1, x0:x1 + 1]
            if not m.any(): continue
            nn = a[..., None] * N[t[0]] + b[..., None] * N[t[1]] + c[..., None] * N[t[2]]; l = .35 + .65 * np.abs(nn @ sun)
            zb[y0:y1 + 1, x0:x1 + 1][m] = z[m]; img[y0:y1 + 1, x0:x1 + 1][m] = (np.array(col) * l[..., None])[m]
    return Image.fromarray(np.uint8(np.clip(img, 0, 1) * 255))
def scene(r, theta, view):
    W = solve(r, theta); o = []
    for n, c in (('DRIVER:suit', (.25, .27, .33)), ('DRIVER:Gloves', (.86, .64, .52))): V, T, uv, e = r.skin(W, n); o.append((V, T, c))
    Rz = rot([0, 0, 1], -theta) if (rot([0, 0, 1], .1) @ np.eye(3))[1, 0] > 0 else rot([0, 0, 1], theta)
    if not r.ok: V, T = torus(r, theta, r.rim[0, 0], .017); o.append((V + un(r.W[2, :3]) * r.rim[0, 1], T, (.13, .13, .14)))
    for V, T in r.wmesh if r.ok else []: o.append((V @ Rz @ r.W[:3, :3] + r.W[3, :3], T, (.13, .13, .14)))
    return render(o, *view)
VIEWS = dict(cockpit=(np.array([.372, 1.125, -.06]), (0, -.32, 1), 56, (640, 420)), side=(np.array([-.75, 1.25, .75]), (.95, -.42, -.55), 45, (640, 420)), top=(np.array([.30, 1.75, .28]), (0.02, -1, .10), 45, (640, 420)))
if __name__ == '__main__':
    r = Rig(sys.argv[3]) if len(sys.argv) > 3 else Rig();  A = [float(x) for x in (sys.argv[1] if len(sys.argv) > 1 else '-90,-30,0,30,90,170').split(',')]; vs = (sys.argv[2] if len(sys.argv) > 2 else 'cockpit').split(',')
    s = Image.new('RGB', (640 * min(3, len(A)), 420 * len(vs) * ((len(A) + 2) // 3)))
    for j, v in enumerate(vs):
        for i, a in enumerate(A):
            im = scene(r, np.radians(a), VIEWS[v]); ImageDraw.Draw(im).text((8, 6), f'{v} {a:+.0f}', fill='black'); s.paste(im, (640 * (i % 3), 420 * (j * ((len(A) + 2) // 3) + i // 3)))
    s.save('pose.png')
