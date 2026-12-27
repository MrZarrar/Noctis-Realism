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
ac.storage=function(t) return t end ac.getCarID=function() return 'x' end ac.findNodes=function(n) return nodes[n] end io.load=function() end ac.log=print ac.getSunAngle=function() return 95 end ac.CameraMode={Cockpit=0} ac.getSim=function() return {cameraMode=0} end
ac.FolderID={ScriptOrigin=1}
function ac.getFolder() return app end
function ac.onRelease(f) release=f end
function vec2(x,y) return {x=x,y=y} end function rgbm(r,g,b,m) return {r=r,g=g,b=b,mult=m} end
function M:getChildren() return setmetatable({},{__len=function() return 0 end}) end
carstate={isDriverVisible=true,steer=0,speedKmh=90} ac.getCar=function() return carstate end ac.updateDriverModel=function() reset() end
'''
SKIN_TEST = """
local skin = require('skin')
local stock = 'ksSkinnedMesh_NMDetaill'
local pbr = 'nePBR_MultiMap_NMDetail_skinned'
local writes, swaps, unavailable = 0, 0, false
local ref = {}
ref.__index = ref
ref.__len = function(r) return #r.list end
local function group(list) return setmetatable({list=list}, ref) end
function ref:at(i) return group({self.list[i]}) end
function ref:materialName(i) return self.list[i].name end
function ref:shaderName(i) return self.list[i].shader end
function ref:getMaterialPropertyValue(i, key) return self.list[i][key] end
function ref:getTextureSlotFilename(i, key) return self.list[i][key] end
function ref:setVisible(v) for _,m in ipairs(self.list) do m.visible=v end return self end
function ref:ensureUniqueMaterials() self.list[1].unique=true return self end
function ref:assignMaterialFrom(donor, i)
  local target=self.list[1] local shader=target.shader -- as in the game: the shader stays
  for key in pairs(target) do target[key]=nil end
  for key,v in pairs(donor.list[i]) do target[key]=v end target.shader=shader
  writes=writes+1
  return self
end
function ref:setMaterialProperty(key, value)
  writes=writes+1
  self.list[1][key]=value
  return self
end
function ref:setMaterialTexture(key, value)
  assert(self.list[1].unique)
  if type(value)=='table' then assert(value.r==0) return self:setMaterialProperty(key,'black') end
  local f=assert(io.open(value,'rb'))
  assert(f:read(4)=='DDS ')
  f:close()
  return self:setMaterialProperty(key,value..'::old.dds') -- as in the game: the first name is kept behind
end
function ref:applyShaderReplacements(data)
  assert(self.list[1].unique)
  if data=='SHADER = '..stock then self.list[1].shader=stock return self end
  assert(data:find('SHADER = '..pbr,1,true))
  swaps=swaps+1
  self.list[1].shader=pbr
  if unavailable then return self end
  self.list[1].pbReflectance=vec2(0,0)
  self.list[1].pbColorSource=-.1
  return self
end
local function mesh(name,tone)
  return {name='MOD_SKIN_03__MOD_'..name,shader=stock,txDiffuse=tone or 'fair',
    txMaps='black',txNormal='original',ksSpecular=.055,ksSpecularEXP=18,useDetail=0,ksAmbient=.30,ksDiffuse=.20}
end
local list={mesh('HEAD')}
for i=2,13 do list[i]=mesh('BODY') end
list[14],list[15],list[16]=mesh('SLEEVE'),mesh('RING'),mesh('TATTOO')
local watch=mesh('WATCH')
local driver={findMeshes=function() return group({watch}) end,findSkinnedMeshes=function() return group(list) end}
local function apply() skin.sync(driver,true,1,.5) end
apply()
assert(swaps==6 and list[6].pbReflectance.x>0 and list[6].detailUVMultiplier==5)
assert(list[6].ksAmbient==.5*skin.ambient and watch.ksAmbient==.15)
assert(list[5].detailUVMultiplier==7 and list[13].detailUVMultiplier==6)
assert(list[6].txNormal~=list[12].txNormal and list[12].txNormalDetail==list[6].txNormalDetail)
local initial=writes
apply()
assert(writes==initial)
skin.sync(driver,true,0,.5)
assert(list[12].pbReflectance.y==0 and swaps==6)
for i=1,13 do list[i].txDiffuse='deep' list[i].txNormal='original' list[i].useDetail=0 end
apply()
assert(list[6].txDiffuse=='deep' and list[6].useDetail==1 and swaps==12)
list[6]=mesh('BODY','deep')
apply()
assert(swaps==13)
skin.sync(driver,false,1,.5)
assert(watch.txMaps=='black')
for i,m in ipairs(list) do
  assert(m.shader==stock and m.txNormal=='original' and m.txMaps=='black' and not m.txNormalDetail and m.ksAmbient==.15)
  if i<=13 then assert(m.txDiffuse=='deep') end
end
list[7].name='WATCH'
apply()
assert(swaps==13)
list[7]=mesh('BODY','deep')
skin.variant='B'
apply()
assert(swaps==13 and list[6].shader==stock and list[6].ksSpecularEXP==skin.B.exponent)
skin.sync(driver,true,2,.5)
assert(list[6].ksSpecular==2*skin.B.specular)
skin.sync(driver,false,1,.5)
skin.variant='A'
unavailable=true
local log=ac.log
ac.log=function(msg) assert(msg:find('using B',1,true)) end
apply()
ac.log=log
assert(swaps==14 and skin.status and list[6].shader==stock and list[6].ksSpecularEXP==skin.B.exponent)
initial=writes
apply()
assert(writes==initial)
skin.sync(driver,false,1,.5)
-- Exercise the frame hook and the actual window controls, including release.
unavailable=false
local bones={}
for name,n in pairs(nodes) do
  if name:match('^DRIVER:') then bones[#bones+1]=n end
end
function driver:findNodes()
  return setmetatable({
    name=function(_,i) return bones[i].n end, at=function(_,i) return bones[i] end
  },{__len=function() return #bones end})
end
function nodesRootChildren()
  return setmetatable({
    name=function() return 'RDP_DRIVER_REPLACEMENT' end,
    isActive=function() return true end, at=function() return driver end
  },{__len=function() return 1 end})
end
nodes['carRoot:0'].getChildren=nodesRootChildren
script.frameBegin(1)
assert(list[6].shader==pbr)
initial=writes
for i=1,90 do script.frameBegin(1/60) end
assert(writes==initial)
ui.textWrapped=function() end
ui.slider=function(key,x,lo,hi)
  if key=='##sheen' then assert(x==100 and lo==0 and hi==200) return 0,true end
  return x,false
end
script.windowMain()
script.frameBegin(.016)
assert(list[6].pbReflectance.x==0)
ui.slider=function(_,x) return x,false end
ui.checkbox=function(label) return label=='Realistic skin' end
script.windowMain()
assert(list[6].shader==stock and list[6].txDiffuse=='deep')
script.windowMain()
script.frameBegin(.016)
assert(list[6].shader==pbr)
release()
assert(list[6].shader==stock and list[6].txMaps=='black')
print('Skin material checks passed')
"""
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
        g.app=os.path.abspath(HERE+'/../../mod/apps/lua/NoctisOneHand').replace('\\','/')
        l.execute("package.path=app..'/?.lua;'..package.path")
        l.execute(open(g.app+'/NoctisOneHand.lua').read())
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
    g.l.execute(SKIN_TEST)
    print('OK')
