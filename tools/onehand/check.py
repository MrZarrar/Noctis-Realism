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
ac.storage=function(t) return t end ac.getCarID=function() return 'x' end ac.findNodes=function(n) return nodes[n] end io.load=function() end ac.log=print ac.load=function() return 0 end ac.getSunAngle=function() return 95 end ac.CameraMode={Cockpit=0} ac.getSim=function() return {cameraMode=0} end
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
local seat={n='DRIVER:DRIVER',raw={row1={x=1,y=0,z=0},row2={x=0,y=1,z=0},row3={x=0,y=0,z=1},row4={x=9,y=9,z=9}},getTransformationRaw=function(s) return s.raw end}
bones[#bones+1]=seat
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
local native=nodes['DRIVER:DRIVER'].raw.row4
assert(seat.raw.row4.x==native.x and seat.raw.row4.y==native.y and seat.raw.row4.z==native.z, 'the driver sits where the car puts them')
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
        top=g.node('carRoot:0',None); g.setm(top,*np.eye(4)[:,:3].ravel()); body=g.node('BODYTR',top); B=np.eye(4); B[:3,:3]=pose.rot([.03,1,.05],2.2); B[3,:3]=[2453,-1.6,-2538]; g.setm(body,*B[:,:3].ravel().tolist()); top=body; s.w=g.node('STEER_HR',body) # a car on a map: turned, tilted and far away
        for e in s.r.order: p=s.r.parent[e['name']]; s.n[e['name']]=g.node(e['name'],s.n[p] if p else top)
        s.native=s.r.local(50)
        def reset(*a):
            for k,m in s.native.items(): g.setm(s.n[k],*m[:,:3].ravel().tolist())
        s.reset=g.reset=reset; reset(); s.wheel(0)
        if mesh:
            P=np.concatenate([v for v,t in s.r.wmesh]); P=P[::max(1,len(P)//40000)]
            o=l.execute("local o=node('mesh',nodes['STEER_HR']) o.vs={} return o"); f=l.eval('function(o,x,y,z) o.vs[#o.vs+1]={x=x,y=y,z=z} end'); sub=l.execute("local o=node('sub',nodes['STEER_HR']) setm(o,1,0,0,0,1,0,0,0,1,0,0,0) nodes['mesh'].parent=o meshes={nodes['mesh']} return o")
            for x,y,z in P.tolist(): f(o,x,y,z)
        g.app=os.path.abspath(HERE+'/../../mod/apps/lua/NoctisOneHand').replace('\\','/')
        l.execute("package.path=app..'/?.lua;'..package.path")
        s.source=open(g.app+'/NoctisOneHand.lua').read()
        l.execute(s.source)
    def wheel(s,theta):
        Rz=np.eye(4); Rz[:3,:3]=pose.rot([0,0,1],theta); w=Rz@s.r.W; s.l.globals().setm(s.w,*w[:,:3].ravel().tolist())
    def frame(s,theta,dt=.016):
        s.wheel(theta); g=s.l.globals(); g.script.frameBegin(dt); out={}
        for k,n in s.n.items(): m=np.eye(4); m[:,:3]=np.array(g.getm(n)).reshape(4,3); out[k]=m
        return s.r.world(out)
# Read the final bone chains, including IK and local finger rotations. Distances
# are measured at the glove surface, not at the last joint. Keep the inner loop
# in Lua to avoid a Python callback per bone on long high frame rate runs.
SAMPLE = """
settings = set
local base, right = {}, {}
for full,node in pairs(nodes) do
  if full:match('^DRIVER:') then base[node] = {getm(node)} end
end
function reset()
  for node,m in pairs(base) do setm(node,unpack(m)) end
end
local function point(name, along, normal)
  local m = inCar(rig.chains[name])
  return add(add(row(m,4),row(m,2),-along),row(m,1),-normal)
end
function sample(dt, beam, horn, first)
  carstate.highBeams, carstate.hornActive = beam, horn
  script.frameBegin(dt)
  assert(not failed, note)
  for name,raw in pairs(rig.raw) do
    if name:match('_R$') or name:match('^HAND_R_') or name:match('^HAND_%a+[456]$') then
      local m = read(raw)
      if first then right[name] = m end
      for j=1,12 do assert(m[j]==right[name][j], 'right arm changed: '..name) end
    end
  end
  local points = {}
  local function save(name,d,x)
    local p = point(name,d or 0,x or 0)
    for i=1,3 do points[#points+1]=p[i] end
  end
  save('RIG_HAND_L')
  save('RIG_HAND_L',0.063,0.027)
  save('HAND_Index3',0.032)
  save('HAND_Middle3',0.033)
  save('HAND_Ring3',0.031)
  save('HAND_L_Thumb3',0.035)
  save('RIG_ForeArm_L')
  return unpack(points)
end
function wheelFit() return rim[36][1],rim[36][2] end
"""

def prepare(game, degrees, rest):
    lua = game.l.globals()
    # Sample the car's own steering animation too, so the starting wrist
    # travels with the wheel when resting on the thigh is off.
    game.native = game.r.local(round(50 - degrees / 9))
    game.reset()
    game.l.execute(game.source + SAMPLE)
    lua.settings.rest = rest
    lua.settings.move = False
    if game.r.ok:
        lua.io.load = lambda *_: 'x %.4f %.4f %.4f\n' % tuple(game.r.rim.mean(0))
    game.wheel(0)
    lua.sample(1.1, False, False, True)
    game.wheel(np.radians(degrees))
    return lua

def check_steps(path, start, dt, name):
    # 35 cm from the thigh with cubic easing in 175 ms peaks at 3 m/s.
    # Allow 1 m/s for clearing the rim. A 20 cm finger lever rotating
    # through 1.7 radians in 170 ms adds up to another 3 m/s.
    speeds = np.linalg.norm(np.diff(path, axis=0, prepend=start[None]), axis=2)/dt
    assert speeds[:,0].max() <= 4.001, (name, 'wrist', speeds[:,0].max())
    assert speeds.max() < 7, (name, 'step', speeds.max(), np.unravel_index(speeds.argmax(),speeds.shape))
    return speeds.max(0)

def timeline(game, degrees, rest, fps):
    lua = prepare(game, degrees, rest)
    dt = 1 / fps
    sample = lua.sample
    radius, depth = lua.wheelFit()
    axes = game.r.W[:3,:3]
    axes = axes / np.linalg.norm(axes, axis=1)[:,None]
    center = game.r.W[3,:3] + depth * axes[2]
    def local(data):
        return (np.array(data).reshape(-1,7,3) - center) @ axes.T
    start = local(sample(dt, False, False, True))[0]
    peak = np.zeros(7)
    def run(name, seconds, signals):
        data = [sample(dt, *signals(i/fps)) for i in range(round(seconds*fps))]
        path = local(data)
        peak[:] = np.maximum(peak, check_steps(path, start, dt, name))
        assert np.max(np.abs(path[-1]-start)) < .001, (name, 'return', path[-1]-start)
        return path

    def flicks(path, count, name):
        # Count pulls in the actual fingertips, with 4 mm hysteresis. First
        # exclude the reach and last exclude the return.
        z = path[:,2:5,2].mean(1)
        hits, high, low = 0, z[0], None
        for value in z:
            if low is None:
                high = max(high, value)
                if high-value > .004:
                    low = value
                    hits += 1
            else:
                low = min(value, low)
                if value-low > .004:
                    low, high = None, value
        assert hits == count, (name, fps, degrees, rest, hits, count, (1000*z).round(1))

    for rate in (1,4,8,14):
        name = f'{rate} Hz'
        def lights(t):
            # At 20 fps, 14 Hz aliases. Count only actual observed rises.
            return (t < 1 and (rate==1 or (t*rate)%1 < .5), False)
        edges = sum(lights(i/fps)[0] and (i==0 or not lights((i-1)/fps)[0]) for i in range(fps))
        if rate <= 8 or fps >= 60:
            assert edges == rate
        path = run(name,2.15,lights)
        reach = .175 if rest else .078
        first = int(np.ceil(reach*fps))-1
        end = .60 if rate==1 else 1.35
        flicks(path[first:round(end*fps)], edges, name)
        if rate == 1:
            tips = path[round(.45*fps),2:5]
            # The stalk runs across the three fingers just inboard of the tube.
            target = [radius-.021, .073, .060]
            assert np.linalg.norm(tips.mean(0)-target) < .010, (name, tips, target)
            assert np.max(np.abs(tips[:,2]-.060)) < .015, tips
            travel = tips[:,2]-path[first:round(.38*fps),2:5,2].min(0)
            assert np.all((travel > .017) & (travel < .042)), travel

    for name, duration in [('tap', .05), ('hold', .92), ('both', .65)]:
        path = run(name,duration+.9,lambda t: (name=='both' and t<duration, t<duration))
        if degrees == -120:
            assert np.max(abs(path-start)) < .001, 'blocked hub'
        else:
            hub = np.array([.035 if degrees == 90 else 0,0,-.029])
            distances = np.linalg.norm(path[:,1]-hub, axis=1)
            assert distances.min()<.010, (name, degrees, distances.min(),path[distances.argmin(),1])
            if duration>.5:
                assert distances[round(fps*.29):round(fps*duration)].max()<.010
    run('interrupt',3.4,lambda t: (t<.08 or .87<=t<.95 or 1.49<=t<1.57,
                                    1.18<=t<1.36 or 1.97<=t<2.05))
    if degrees == 0 and fps == 60:
        game.l.execute("""
        ui.text = function() end
        ui.textWrapped = ui.text
        ui.checkbox = ui.text
        ui.slider = function(_,value) return value,false end
        ui.button = function(key) return key==button end
        """)
        lua.button = 'Try flash'
        lua.script.windowMain()
        path = run('preview',2,lambda _: (False,False))
        flicks(path[first:fps+15],6,'flash preview')
        lua.button = 'Try horn'
        lua.script.windowMain()
        path = run('horn preview',2.6,lambda _: (False,False))
        down = np.linalg.norm(path[:,1]-[.004,0,-.029],axis=1) < .007
        assert np.count_nonzero(np.diff(down.astype(int))==1) == 3
        assert down[55:98].all()
        assert not lua.carstate.highBeams and not lua.carstate.hornActive
    return peak

def interruptions(game):
    lua = prepare(game, 0, False)
    car, sample = lua.carstate, lua.sample
    dt = .040
    start = np.array(sample(dt,False,False,True)).reshape(7,3)
    def step(beam=False,horn=False):
        return np.array(sample(dt,beam,horn)).reshape(7,3)
    car.headlightsActive = True
    assert np.allclose(step(),start)
    path = [step(True) for _ in range(4)]
    car.justJumped = True
    path.append(step(True,True))
    car.justJumped = False
    path.extend(step(i%2==0,True) for i in range(24))
    check_steps(np.array(path), start, dt, 'jump')
    assert np.allclose(path[-8:], start)
    step()
    path = [step(True) for _ in range(6)]
    lua.settings.gestures = False
    lua.settings.rest = True
    path.extend(step(True,True) for _ in range(12))
    lua.settings.rest = False
    path.extend(step(i%2==0,True) for i in range(12))
    check_steps(np.array(path), start, dt, 'settings')
    assert np.allclose(path[-1],start)
    lua.settings.gestures = True
    step()
    for _ in range(9):
        step(True)
    # Simulate fresh, separate driver motion before updateDriverModel resets
    # the bones. A large displacement must survive on this very frame.
    lua.reset()
    wrist = game.n[D+'RIG_HAND_L']
    wrist.raw.row4.x += .12
    expected = wrist.raw.row4.x
    car.hornActive = True
    lua.script.frameBegin(dt)
    assert wrist.raw.row4.x == expected
    lua.settings.on = False
    before = lua.getm(wrist)
    lua.script.frameBegin(dt)
    assert lua.getm(wrist) == before

    # Feed a local finger rotation before the game restores its stock pose.
    # It should disappear at the stalk, then reappear on the thigh.
    def finger(bent):
        lua = prepare(game, 0, True)
        node = game.n[D+'HAND_Index3']
        m = game.native[D+'HAND_Index3'].copy()
        if bent:
            m[:3,:3] = pose.rot([0,0,1],-.25) @ m[:3,:3]
        samples = []
        for i in range(80):
            lua.reset()
            lua.setm(node,*m[:,:3].ravel())
            lua.carstate.highBeams = 2 <= i < 4
            lua.script.frameBegin(1/60)
            if i in (1,24,79):
                samples.append(lua.getm(node))
        return np.array(samples)
    delta = np.max(abs(finger(True)-finger(False)),axis=1)
    assert delta[0]>.1 and delta[1]<1e-6 and delta[2]>.1, delta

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
    g=Game(car)
    interruptions(g)
    for rest in (False,True):
        peaks = [timeline(g,angle,rest,fps) for angle in (0,90,-120) for fps in (20,60,180)]
        print('Timeline passed, rest',rest,'max speeds in m/s',np.max(peaks,axis=0).round(3),flush=True)
    print('OK')
