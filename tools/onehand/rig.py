"""Skeleton, skin and wheel of a car, in car space (x left, y up, z forward). Row vectors, like the game."""
import struct, numpy as np, kn5drv
G = 'C:/Program Files (x86)/Steam/steamapps/common/assettocorsa/content/'
def q2m(q, t, s=(1, 1, 1)):
    x, y, z, w = q
    m = np.eye(4)
    m[0, :3] = [1 - 2 * (y * y + z * z), 2 * (x * y + z * w), 2 * (x * z - y * w)]
    m[1, :3] = [2 * (x * y - z * w), 1 - 2 * (x * x + z * z), 2 * (y * z + x * w)]
    m[2, :3] = [2 * (x * z + y * w), 2 * (y * z - x * w), 1 - 2 * (x * x + y * y)]
    m[:3, :3] *= np.array(s)[:, None]; m[3, :3] = t
    return m
def anim(path):
    d = open(path, 'rb').read(); v, n = struct.unpack_from('<ii', d, 0); o = 8; r = {}
    for _ in range(n):
        l = struct.unpack_from('<i', d, o)[0]; o += 4; s = d[o:o + l].decode('utf8', 'replace'); o += l; f = struct.unpack_from('<i', d, o)[0]; o += 4
        r[s] = np.frombuffer(d, '<f4', f * 10, o).reshape(f, 10); o += f * 40
    return r
N = 48
def rim(P):
    """The rim in 48 sectors, clockwise from the top: radius of the middle of the tube, its depth, its thickness"""
    r = np.hypot(P[:, 0], P[:, 1]); P, r = P[(r > .11) & (r < .235)], r[(r > .11) & (r < .235)]; k = np.round(np.arctan2(-P[:, 0], P[:, 1]) / (2 * np.pi) * N).astype(int) % N; o = np.full((N, 3), np.nan)
    for i in range(N):
        s = k == i
        if s.sum() < 4: continue
        m = r[s].max(); z = P[s, 2][r[s] > m - .008].mean(); q = r[s] > m - .036; q &= abs(P[s, 2] - z) < .024; t = np.clip((P[s, 2][q].max() - P[s, 2][q].min()) / 2, .011, .020); o[i] = m - t, z, t
    g = np.flatnonzero(~np.isnan(o[:, 0])); o = np.stack([np.interp(np.arange(N), np.r_[g - N, g, g + N], np.tile(o[g, c], 3)) for c in range(3)], 1)
    med = np.median(np.stack([np.roll(o, j, 0) for j in range(-3, 4)]), 0); return sum(np.roll(med, j, 0) for j in range(-2, 3)) / 5
class Rig:
    def __init__(self, car='nohesi_bmw_m340i_g20_chris', model='driver.kn5'):
        self.tex, self.mats, self.nodes, self.raw = kn5drv.read(G + 'driver/' + model)
        self.order = [e for e in self.nodes if e['t'] == 1]; self.parent = {}; stack = []
        for e in self.nodes:
            while len(stack) > e['depth']: stack.pop()
            if e['t'] == 1: self.parent[e['name']] = stack[-1] if stack else None
            stack.append(e['name'])
        self.bind = {e['name']: np.array(e['m']).reshape(4, 4) for e in self.order}
        self.an = anim(G + f'cars/{car}/animations/steer.ksanim'); self.wheel(car)
    def wheel(self, car):
        import glob, os
        k = max(glob.glob(G + f'cars/{car}/*.kn5'), key=os.path.getsize); _, _, nodes, _ = kn5drv.read(k); st = []; self.wmesh = []; self.W = None; inside = None
        for e in nodes:
            while len(st) > e['depth']: st.pop()
            if inside is not None and e['depth'] <= inside: inside = None
            p = st[-1] if st else np.eye(4); w = np.array(e['m']).reshape(4, 4) @ p if e['t'] == 1 else p
            if e['t'] == 1 and e['name'] == 'STEER_HR' and self.W is None: self.W = w; inside = e['depth']
            elif e['t'] == 2 and inside is not None:
                v = np.frombuffer(e['v'], '<f4').reshape(-1, 11)[:, :3]; self.wmesh.append((np.c_[v, np.ones(len(v))] @ p @ np.linalg.inv(self.W), np.frombuffer(e['i'], '<u2').reshape(-1, 3)))
            st.append(w)
        self.wmesh = [(v[:, :3], t) for v, t in self.wmesh]; m = rim(np.concatenate([v for v, t in self.wmesh])); sc = np.linalg.norm(self.W[0, :3]); m = m * sc
        P = self.world(self.local(50)); ax = [self.W[i, :3] / np.linalg.norm(self.W[i, :3]) for i in range(3)]; q = []
        for s, k in (('R', 4), ('L', 1)):
            g = lambda *n: np.mean([[(P['DRIVER:' + x][3, :3] - self.W[3, :3]) @ a for a in ax] for x in n], 0)
            f, t, mm = g(f'HAND_Middle{k}', f'HAND_Middle{k+2}', f'HAND_Index{k}', f'HAND_Index{k+2}'), g(f'HAND_{s}_Thumb2', f'HAND_{s}_Thumb3'), g(f'HAND_Middle{k}'); q.append((np.hypot(mm[0], mm[1]) - .027, (f[2] + t[2]) / 2))
        gr, gz = np.mean(q, 0); self.ok = abs(m[:, 0].mean() - gr) < .032 and abs(m[:, 1].mean() - gz) < .03 and m[:, 0].std() < .012
        print('mesh', m[:, 0].mean().round(3), m[:, 1].mean().round(3), 'anim', gr.round(3), gz.round(3), 'mesh used' if self.ok else 'animation used'); self.rim = m if self.ok else np.tile([gr, gz, .017], (N, 1))
    def local(self, frame):
        L = dict(self.bind); i = int(np.clip(frame, 0, 99))
        for k, a in self.an.items():
            if k in L: r = a[min(i, len(a) - 1)]; L[k] = q2m(r[:4], r[4:7], r[7:10])
        return L
    def world(self, L):
        W = {}
        for e in self.order:
            n = e['name']; p = self.parent[n]; W[n] = L[n] @ (W[p] if p else np.eye(4))
        return W
    def skin(self, W, name):
        e = next(x for x in self.nodes if x['t'] == 3 and x['name'] == name)
        a = np.frombuffer(e['v'], '<f4').reshape(-1, 19); p = np.c_[a[:, :3], np.ones(len(a))]; w, b = a[:, 11:15], a[:, 15:19].astype(int); out = np.zeros((len(a), 3))
        for k in range(4):
            for j in np.unique(b[:, k]):
                if j < 0 or j >= len(e['bones']): continue
                s = (b[:, k] == j) & (w[:, k] > 0)
                if s.any(): bn, off = e['bones'][j]; out[s] += (p[s] @ np.array(off).reshape(4, 4) @ W[bn])[:, :3] * w[s, k:k + 1]
        return out, np.frombuffer(e['i'], '<u2').reshape(-1, 3), a[:, 6:8], e
if __name__ == '__main__':
    np.set_printoptions(precision=3, suppress=True)
    r = Rig(); print('wheel', r.W)
    for f in (0, 25, 50, 75, 99):
        W = r.world(r.local(f)); inv = np.linalg.inv(r.W)
        print(f, *(f"{k[7:]} {(np.r_[W[k][3, :3], 1] @ inv)[:3].round(3)}" for k in ('DRIVER:RIG_HAND_R', 'DRIVER:HAND_Middle4', 'DRIVER:RIG_HAND_L', 'DRIVER:HAND_Middle1')))
    W = r.world(r.local(50))
    for k in ('RIG_Head', 'RIG_Arm_R', 'RIG_ForeArm_R', 'RIG_ForeArm_END_R', 'RIG_HAND_R', 'RIG_Arm_L', 'RIG_Leg_L', 'RIG_Shin_L', 'RIG_Leg_R', 'RIG_Shin_R'): print(k, W['DRIVER:' + k][3, :3])
    p, t, uv, e = r.skin(W, 'DRIVER:Gloves'); print('gloves', p.min(0), p.max(0)); p, *_ = r.skin(W, 'DRIVER:suit'); print('suit', p.min(0), p.max(0))
