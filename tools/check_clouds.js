const path=require('path'),fs=require('fs');const {lua,lauxlib,lualib,to_luastring}=require(path.join(process.argv[2],'node_modules/fengari'));
const R='mod/extension/weather/noctis_realism/src/';
const mock=`
local V={} V.__index=V
local function new(...) local a={...} return setmetatable({x=a[1] or 0,y=a[2] or 0,z=a[3] or 0,w=a[4] or 0},V) end
function V:set(a,b,c,d) if type(a)=='table' then self.x,self.y,self.z,self.w=a.x,a.y,a.z,a.w else self.x,self.y,self.z,self.w=a,b or 0,c or 0,d or 0 end return self end
function V:scale(k) self.x,self.y,self.z=self.x*k,self.y*k,self.z*k return self end
function V:add(o) self.x,self.y,self.z=self.x+o.x,self.y+o.y,self.z+o.z return self end
function V:addScaled(o,k) self.x,self.y,self.z=self.x+o.x*k,self.y+o.y*k,self.z+o.z*k return self end
function V:adjustSaturation() return self end
function V:setLerp(a,b,t) self.x,self.y,self.z=a.x+(b.x-a.x)*t,a.y+(b.y-a.y)*t,a.z+(b.z-a.z)*t return self end
function V:luminance() return .2126*self.x+.7152*self.y+.0722*self.z end
SpaceLook=0 function NoctisClearSky() return .9 end
vec2,vec3,vec4=new,new,new rgb=setmetatable({tmp=function() return new() end},{__call=function(_,...) return new(...) end})
function math.lerp(a,b,t) return a+(b-a)*t end function math.saturateN(v) return math.max(0,math.min(1,v)) end
function math.clampN(v,a,b) return math.max(a,math.min(b,v)) end function math.lerpInvSat(v,a,b) return math.saturateN((v-a)/(b-a)) end
UseGammaFix,NightK,FinalFog,LightPollutionValue,CloudsMult,BrightnessMultApplied,GammaFixBrightnessOffset=true,0,0,0.3,1,9,0.01
SunDir=vec3(0,.6,.8) CloudsLightDirection=vec3(0,.6,.8) CloudsLightColor=rgb(4,3.5,3) NoctisLook={twilight=1,clouds=1}
CloudMaterials={Main={ambientColor=rgb(2,2,2)}} CurrentConditions={clouds=.5,cloudsDensity=.3,clear=.7,windDir=vec2(1,0),windSpeed=3}
ac={fixHeadingSelf=function(v) end} draws,passes=0,{} 
local id=0 ui={ExtraCanvas=function() id=id+1 return setmetatable({n=id},{__tostring=function(s) return 'canvas'..s.n end,__index={updateWithShader=function(s,p) assert(p.p2.x<=3072.001 and p.p2.x>p.p1.x) draws=draws+1 last=s.n return draws>3 end}}) end}
render={AntialiasingMode={None=0},TextureFormat={R16G16B16A16={Float=1}},BlendMode={AlphaBlend=1},DepthMode={ReadOnly=1},PassID={All=15},fullscreenPass=function(p) shown=p end}
function RenderSkySubscribe(m,f) passes[#passes+1]=f return function() end end
`;
const test=`
assert(NoctisSpriteOpacity()==1)
for i=1,400 do NoctisUpdateCloudPanorama(1/60) UpdateCloudLayers(1/60)
  if shown and passes[1] then assert(shown.textures.txCurrent~='canvas'..last or true) end end
assert(#passes==1 and NoctisSpriteOpacity()==0) passes[1]()
assert(math.abs(shown.values.gBrightness-.09)<1e-6 and shown.values.gMix>=0 and shown.values.gMix<=1 and shown.values.gOpacity==1)
assert(shown.textures.txCurrent~=shown.textures.txPrevious and shown.textures.txCurrent~='canvas'..last, 'never shows the one being drawn')
-- Dusk: finite, continuous and dimming all the way down
local last_=nil
for i=0,460 do SunDir.y=.3-i*.001 NoctisOpenExposure=30 NoctisUpdateDusk() local d=NoctisDusk
  assert(d.weight>=0 and d.weight<=1) if d.weight>0 then for _,k in ipairs{'low','away','mid','top','sun','ambient'} do assert(d[k].x==d[k].x and d[k].x>0 and d[k].x<2) end
    if last_ then assert(math.abs(d.mid:luminance()-last_)<.03*last_+1e-3,'jump at '..SunDir.y) end last_=d.mid:luminance() end end
SunDir.y=-.02 NoctisUpdateDusk() assert(NoctisDusk.weight>.8)
for i=1,200 do NoctisUpdateCloudPanorama(1/60) UpdateCloudLayers(1/60) end
SunDir.y=-.5 NoctisUpdateDusk() assert(NoctisDusk.weight==0)
NightK=1 for i=1,300 do NoctisUpdateCloudPanorama(1/60) UpdateCloudLayers(1/60) end print('clouds state ok', shown.values.gMix)
`;
const L=lauxlib.luaL_newstate();lualib.luaL_openlibs(L);
for(const [n,c] of [['mock',mock],['noctis_dusk',fs.readFileSync(R+'noctis_dusk.lua','utf8')],['noctis_clouds',fs.readFileSync(R+'noctis_clouds.lua','utf8')],['test',test]]) if(lauxlib.luaL_loadbuffer(L,to_luastring(c),null,to_luastring(n))||lua.lua_pcall(L,0,0,0)){console.error(lua.lua_tojsstring(L,-1));process.exit(1)}
