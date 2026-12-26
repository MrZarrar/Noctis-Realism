"""python kn5drv.py file [nodes] : textures, materials, meshes and skeleton of a driver KN5"""
import sys, struct
def read(path):
    d = open(path, 'rb').read(); p = [6]
    def I(): v = struct.unpack_from('<i', d, p[0])[0]; p[0] += 4; return v
    def S(): n = I(); s = d[p[0]:p[0] + n].decode('utf8', 'replace'); p[0] += n; return s
    ver = I()
    if ver > 5: I()
    tex = []
    for _ in range(I()):
        I(); n = S(); s = I(); h = d[p[0]:p[0] + 32]; tex.append((n, s, h, p[0])); p[0] += s
    mats = []
    for _ in range(I()):
        n, sh = S(), S(); p[0] += 2
        if ver > 4: p[0] += 4
        pr = {}
        for _ in range(I()): k = S(); pr[k] = struct.unpack_from('<f', d, p[0])[0]; p[0] += 40
        sl = {}
        for _ in range(I()): k = S(); I(); sl[k] = S()
        mats.append((n, sh, pr, sl))
    out = []
    def node(depth, parent):
        t = I(); n = S(); c = I(); act = d[p[0]]; p[0] += 1; e = dict(t=t, name=n, depth=depth, parent=parent)
        if t == 1: e['m'] = struct.unpack_from('<16f', d, p[0]); p[0] += 64
        elif t in (2, 3):
            p[0] += 3; e['bones'] = []
            if t == 3:
                for _ in range(I()): b = S(); e['bones'].append((b, struct.unpack_from('<16f', d, p[0]))); p[0] += 64
            nv = I(); e['nv'] = nv; st = 44 if t == 2 else 76; e['v'] = d[p[0]:p[0] + nv * st]; e['st'] = st; p[0] += nv * st
            ni = I(); e['i'] = d[p[0]:p[0] + ni * 2]; p[0] += ni * 2; e['mat'] = I(); p[0] += 4
            p[0] += 8 if t == 3 else 8 + 17
            e['tris'] = ni // 3
        out.append(e)
        for _ in range(c): node(depth + 1, n)
    node(0, None)
    return tex, mats, out, d
if __name__ == '__main__':
    tex, mats, nodes, _ = read(sys.argv[1])
    for n, s, h, _o in tex: print('tex', n, s, struct.unpack('<II', h[12:20])[::-1] if h[:4] == b'DDS ' else h[1:4])
    for i, (n, sh, pr, sl) in enumerate(mats): print('mat', i, n, sh, sl)
    for e in nodes:
        if e['t'] != 1: print('mesh', e['name'], 'type', e['t'], 'v', e['nv'], 'tris', e['tris'], 'mat', mats[e['mat']][0], 'bones', len(e['bones']))
    if 'nodes' in sys.argv:
        for e in nodes:
            if e['t'] == 1: print('  ' * e['depth'] + e['name'], [round(x, 3) for x in e['m'][12:15]])
