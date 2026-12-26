"""python check.py car : runs NoctisOneHand.lua outside the game on the skeleton of a car you have (pip install lupa numpy pillow)"""
import sys,os; HERE=os.path.dirname(os.path.abspath(__file__))
import numpy as np
from lupa import lua52 as L
from rig import Rig
import pose
from PIL import Image
D='DRIVER:'
MOCK='''unpack=table.unpack
script,ac,ui={}, {}, {}
nodes={} -- name -> node
local M={} M.__index=M M.__len=function(s) return s.none and 0 or 1 end
function M:at() return self end function M:name() return self.n end function M:getTransformationRaw() return self.raw end
function M:getParent() return self.parent or setmetatable({none=true},M) end
function M:findNodes(n) return nodes[n] or setmetatable({none=true},M) end
function M:findMeshes() return setmetatable({list=meshes},{__len=function(s) return #s.list end,__index={at=function(s,i) return s.list[i] end}}) end
function M:getVertices() local vs=self.vs return setmetatable({},{__len=function() return #vs end,__index={get=function(_,i) return {pos=vs[i]} end}}) end
function node(n,parent) local o=setmetatable({n=n,parent=parent,raw={row1={},row2={},row3={},row4={}}},M) nodes[n]=o return o end
function setm(o,...) local a={...} for r=0,3 do local w=o.raw['row'..(r+1)] w.x,w.y,w.z=a[r*3+1],a[r*3+2],a[r*3+3] end end
function getm(o) local t={} for r=1,4 do local w=o.raw['row'..r] t[#t+1]=w.x t[#t+1]=w.y t[#t+1]=w.z end return unpack(t) end
meshes={}
ac.storage=function(t) return t end ac.getCarID=function() return 'x' end ac.findNodes=function(n) return nodes[n] end ac.log=print ac.getSim=function() return {} end
function M:getChildren() return setmetatable({},{__len=function() return 0 end}) end
carstate={isDriverVisible=true,steer=0,speedKmh=90} ac.getCar=function() return carstate end ac.updateDriverModel=function() reset() end
'''
class Game:
    def __init__(s,car,mesh=True):
        s.r=Rig(car); l=s.l=L.LuaRuntime(); l.execute(MOCK); g=l.globals(); s.n={}
        top=g.node('carRoot:0',None); g.setm(top,*np.eye(4)[:,:3].ravel()); s.w=g.node('STEER_HR',top)
        for e in s.r.order: p=s.r.parent[e['name']]; s.n[e['name']]=g.node(e['name'],s.n[p] if p else top)
        s.native=s.r.local(50)
        def reset(*a):
            for k,m in s.native.items(): g.setm(s.n[k],*m[:,:3].ravel().tolist())
        g.reset=reset; reset(); s.wheel(0)
        if mesh:
            P=np.concatenate([v for v,t in s.r.wmesh]); P=P[::max(1,len(P)//40000)]
            o=l.execute("local o=node('mesh',nodes['STEER_HR']) o.vs={} return o"); f=l.eval('function(o,x,y,z) o.vs[#o.vs+1]={x=x,y=y,z=z} end'); sub=l.execute("local o=node('sub',nodes['STEER_HR']) setm(o,1,0,0,0,1,0,0,0,1,0,0,0) nodes['mesh'].parent=o meshes={nodes['mesh']} return o")
            for x,y,z in P.tolist(): f(o,x,y,z)
        l.execute(open(HERE+'/../../mod/apps/lua/NoctisOneHand/NoctisOneHand.lua').read())
    def wheel(s,theta):
        Rz=np.eye(4); Rz[:3,:3]=pose.rot([0,0,1],theta); w=Rz@s.r.W; s.l.globals().setm(s.w,*w[:,:3].ravel().tolist())
    def frame(s,theta,dt=.016):
        s.wheel(theta); g=s.l.globals(); g.script.frameBegin(dt); out={}
        for k,n in s.n.items(): m=np.eye(4); m[:,:3]=np.array(g.getm(n)).reshape(4,3); out[k]=m
        return s.r.world(out)
if __name__=='__main__':
    car=sys.argv[1]; g=Game(car); g.l.execute("ui.checkbox=function() end ui.slider=function(a,b) return b,false end ui.text=function() end ui.button=function() end ui.textWrapped=print")
    worst=0
    for a in range(-400,401,10):
        W=g.frame(np.radians(a)); R=pose.solve(g.r,np.radians(a)); worst=max(worst,max(np.abs(W[D+k][:3]-R[D+k][:3]).max() for k in('RIG_ForeArm_R','RIG_HAND_L','RIG_Arm_L')),np.linalg.norm(W[D+'RIG_HAND_R'][3,:3]-R[D+'RIG_HAND_R'][3,:3]))
        assert g.l.eval('script~=nil')
        assert np.isfinite(np.concatenate([m.ravel() for m in W.values()])).all()
        for k,m in W.items(): 
            if k!=D+'RIG_Arm_R' and 'RIG' in k or 'HAND' in k: assert abs(np.linalg.det(m[:3,:3])-np.linalg.det(R[D+'RIG_Center'][:3,:3]))<.01,(k,np.linalg.det(m[:3,:3]))
    g.l.execute('script.windowMain()'); print('largest difference from the prototype',worst)
    # smoothness: no jump between close wheel angles
    prev=None;j=0
    for a in np.arange(-400,400,1.): 
        W=g.frame(np.radians(a)); q=np.array([m[3,:3] for k,m in W.items() if 'HAND' in k]); j=max(j,0 if prev is None else np.linalg.norm(q-prev,axis=1).max()); prev=q
    print('largest step per degree, mm',j*1000); assert j<.008
    print('OK')
