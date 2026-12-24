"""Offline copy of sky.fx for preview_frame.py. Direction of the camera is not in captured frames, so clouds sit elsewhere than in the game."""
import numpy as np
import preview_frame as p
sm=lambda a,b,x:(lambda t:t*t*(3-2*t))(np.clip((x-a)/(b-a),0,1)); sat=lambda x:np.clip(x,0,1); mix=lambda a,b,t:a+(b-a)*t
N=lambda x,y,z,c:p.noise(x,y,z,c)
def ramp(h,cols):   # colours at elevation 0, .07, .2, .45, 1
    stops=[0,.07,.2,.45,.9]; o=np.broadcast_to(np.array(cols[0],float),h.shape+(3,)).copy()
    for i in range(1,5): o=mix(o,np.array(cols[i],float),sm(stops[i-1],stops[i],h)[...,None])
    return o
# sky, lit clouds, shaded clouds: dusk, night, rain night, snow
MOODS={
 'dusk':dict(g=.80,sky=[(1.0,.62,.16),(1.0,.40,.16),(.62,.27,.34),(.27,.22,.42),(.13,.16,.34)],lit=[(1.3,.72,.16),(1.35,.50,.12),(1.2,.36,.22),(.85,.30,.40),(.45,.25,.42)],shade=[(.42,.20,.16),(.34,.16,.17),(.24,.14,.20),(.17,.13,.22),(.11,.11,.19)],cover=.56,stars=0,aurora=0),
 'night':dict(g=.62,sky=[(.46,.17,.20),(.29,.115,.20),(.115,.075,.18),(.036,.055,.14),(.016,.032,.09)],lit=[(.62,.24,.22),(.50,.19,.24),(.31,.13,.23),(.16,.085,.19),(.08,.06,.14)],shade=[(.17,.085,.13),(.12,.066,.12),(.065,.047,.10),(.032,.034,.08),(.02,.025,.06)],cover=.47,stars=1,aurora=0),
 'rain':dict(g=.60,sky=[(.50,.15,.22),(.33,.11,.23),(.17,.08,.21),(.09,.06,.17),(.05,.045,.13)],lit=[(.70,.24,.27),(.56,.19,.29),(.36,.14,.30),(.22,.11,.26),(.14,.09,.21)],shade=[(.19,.08,.13),(.13,.06,.13),(.08,.045,.115),(.052,.036,.095),(.036,.03,.075)],cover=.66,stars=0,aurora=0),
 'snow':dict(g=.75,sky=[(.10,.12,.15),(.05,.075,.12),(.025,.045,.09),(.014,.028,.068),(.009,.018,.05)],lit=[(.14,.15,.17),(.10,.12,.15),(.07,.085,.12),(.045,.06,.09),(.03,.04,.07)],shade=[(.05,.06,.08),(.035,.045,.07),(.022,.032,.055),(.014,.022,.042),(.01,.016,.034)],cover=.36,stars=1,aurora=1)}
def deep(m):
    q=lambda L,g:[tuple(g*(np.array(c)**1.55)*(1+.0*i)) for i,c in enumerate(L)]
    return {**m,'sky':q(m['sky'],m.get('g',.62)),'lit':q(m['lit'],m.get('g',.62)*1.05),'shade':q(m['shade'],m.get('g',.62)*1.1)}
def density(x,y,cover,t=0):
    wx=x+(N(x*.21,y*.21,.35,2)-.5)*.45; wy=y+(N(x*.21,y*.21,.75,2)-.5)*.45
    d=N(wx*.07,wy*.10,.1,3)*.36+N(wx*.15,wy*.24,.3,2)*.27+N(wx*.36,wy*.55,.5,1)*.21+N(wx*.62,wy*.95,.7,0)*.11+N(wx*1.9,wy*2.7,.9,0)*.05+(N(wx*4.7,wy*6.1,.2,0)-.5)*.025
    return d
def paint(D,up,sun,m,t=0):
    h=np.maximum((D@up),0); hz=D-(D@up)[...,None]*up; hz/=np.maximum(np.linalg.norm(hz,axis=-1,keepdims=True),1e-4)
    wx,wz=D[...,0],D[...,2]; q=1/(h+.09); x,y=wx*q,wz*q; s=sun-up*(sun@up); s/=np.linalg.norm(s); tow=(hz@s)*.5+.5
    d=density(x,y,m['cover']); d2=density(x+s[0]*.22,y+s[2]*.22,m['cover'])
    lo=1-m['cover']; a=sm(lo-.05,lo+.10,d)*sm(0,.05,h+.012); thick=sm(lo+.02,lo+.26,d)
    edge=sat((d-d2)*7+.55)*(1-.72*thick)
    side=(.45+.55*tow)[...,None]; hs=h*mix(1.35,.8,tow)
    sky=ramp(hs,m['sky'])*mix(.62,1.08,tow)[...,None]
    c=mix(ramp(hs,m['shade']),ramp(hs,m['lit']),edge[...,None])*mix(.72,1.08,tow)[...,None]
    if m['stars']:
        for k,(S,th,br) in enumerate(((170,.982,.45),(80,.988,.9))):
            u=np.arctan2(wx,wz)*S; v=np.arcsin(np.clip(h,0,1))*S; i,j=np.floor(u),np.floor(v)
            r=lambda n:np.modf(np.abs(np.sin(i*127.1+j*311.7+n*74.7+k*19)*43758.5453))[0]
            px,py=r(1)*.6+.2,r(2)*.6+.2; dist=np.hypot((u-i-px)*np.sqrt(np.maximum(1-h*h,.01)),v-j-py)
            b=(r(3)>th)*np.exp(-(dist*(13 if k else 10))**2)*br*(.3+.7*r(4))
            sky=sky+(b*sm(.03,.3,h))[...,None]*np.array([.85,.93,1.1])*m['stars']*.6
    if m['aurora']:
        az=np.arctan2(wx,wz); A=0
        for k,(f,base,hgt,off) in enumerate(((.9,.10,.42,0.),(1.3,.20,.36,.37))):
            wave=(N(az*.16+off,t*.01+.3*k,.2,3)-.5)*.62+(N(az*.55+off,t*.02,.6,2)-.5)*.10
            v=h-(base+.10*k+wave); rays=.35+.65*N(az*2.6+v*.55+off,t*.03,.4,1)**1.5*1.9
            rays*=.45+.55*N(az*7+v*.9+off,t*.05,.8,2)*1.5
            band=sm(-.012,.03,v)*np.exp(-np.maximum(v,0)/hgt*3.9); str_=sm(.35,.7,N(az*.3+off*2,t*.008+.5,.9,3))
            col=mix(mix(np.array([.16,1.0,.42]),np.array([.10,.80,.66]),sm(.05,.22,v)[...,None]),np.array([.60,.16,.62]),sm(.12,.42,v)[...,None])
            A=A+(band*rays*str_)[...,None]*col*(.20 if k==0 else .12)
        sky=sky+A*m['aurora']; c=c+A*.35*m['aurora']
    if m['stars'] or m['cover'] > .6: o=mix(sky,c,a[...,None]*.93); g=(o*[.2126,.7152,.0722]).sum(-1,keepdims=True); return g+(o-g)*.68
    return mix(sky*.68,c*.9,a[...,None]*.93)
