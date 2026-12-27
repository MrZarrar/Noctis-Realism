"""python rims.py : measures the steering wheels of all installed cars for Noctis One Hand. Cars that cannot be read are left out"""
import os, glob, contextlib, io
from rig import Rig, G
out = os.path.expanduser('~/Documents/Assetto Corsa/cfg/extension/state/noctis_realism/rims.txt'); L = []; no = []
for d in sorted(glob.glob(G + 'cars/*')):
    c = os.path.basename(d)
    if ' ' in c: continue
    try:
        with contextlib.redirect_stdout(io.StringIO()): r = Rig(c)
        if r.ok: L.append('%s %.4f %.4f %.4f' % (c, *r.rim.mean(0)))
        else: no.append(c)
    except Exception: no.append(c)
os.makedirs(os.path.dirname(out), exist_ok=True)
with open(out, 'w', newline='\n') as f: f.write('\n'.join(L) + '\n')
print(len(L), 'measured,', len(no), 'left to the guess')
