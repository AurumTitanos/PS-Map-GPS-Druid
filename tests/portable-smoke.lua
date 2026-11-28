-- Execute in a fresh Lua 5.1 process for each scenario.
local source = debug.getinfo(1, 'S').source:gsub('^@', ''):gsub('\\', '/')
local root = os.getenv('POLESTAR_SHARE_ROOT') or assert(source:match('^(.*)/tests/portable%-smoke%.lua$'))
local F = dofile(root .. '/tests/portable-fixture.lua')
local mode = arg[1] or 'fresh'
local packageBase = root .. '/package'
local extracted = io.open(root .. '/AddOns/Polestar_Planner/Polestar_Planner.toc', 'r')
if extracted then extracted:close(); packageBase = root end
local packageRoot = packageBase .. '/AddOns/Polestar_Planner'
local patch = packageBase .. '/compatibility/Polestar-0.4.3.1/Nav.lua'
local function near(a, b, why)
 assert(type(a) == 'number' and type(b) == 'number' and math.abs(a - b) < .0001, why or (tostring(a) .. ' ~= ' .. tostring(b)))
end
local function slash(command)
 for key, value in pairs(_G) do
  if value == command and type(key) == 'string' then
   local name = key:match('^SLASH_(.-)%d+$')
   if name and type(SlashCmdList[name]) == 'function' then return SlashCmdList[name] end
  end
 end
 error('Missing slash command ' .. command)
end

-- Model the native widget, including the independent mouse flags. Frame
-- rendering itself remains the client's responsibility, not this fixture's.
local function nativeFixture()
 local n = { tracking = false, zoom = 3, radius = 233 + 1/3, ground = true, rotate = false,
  motion = false, click = true, propagate = false, wheel = true, iconScale = 1, clamped = true }
 local cluster = CreateFrame('Frame', 'MinimapCluster', UIParent); cluster:Show()
 local clock = CreateFrame('Frame', 'TimeManagerClockButton', cluster); clock:Show()
 local widget = CreateFrame('Frame', 'Minimap', cluster); widget:Show()
 n.widget, n.cluster, n.clock = widget, cluster, clock
 widget:SetSize(140,140);widget:SetScale(.8);widget:SetAlpha(.7);widget:SetFrameStrata('LOW');widget:SetFrameLevel(6)
 local anchors={{'TOPRIGHT',cluster,'TOPRIGHT',-5,-6}}
 function widget:GetNumPoints() return #anchors end
 function widget:GetPoint(i) return unpack(anchors[i or 1]) end
 function widget:ClearAllPoints() anchors={} end
 function widget:SetPoint(...) anchors[#anchors+1]={...} end
 function widget:GetChildren() end
 function widget:GetRegions() end
 function widget:IsProtected() return false end
 function cluster:GetChildren() return widget,clock end
 function clock:IsProtected() return false end
 function widget:GetZoom() return n.zoom end
 function widget:SetZoom(v) n.zoom=v end
 function widget:GetIconScale() return n.iconScale end
 function widget:SetIconScale(v) n.iconScale=v end
 function widget:IsClampedToScreen() return n.clamped end
 function widget:SetClampedToScreen(v) n.clamped=v end
 function widget:IsMouseEnabled() return n.motion or n.click end
 function widget:EnableMouse(v) n.motion,n.click=v,v end
 function widget:IsMouseMotionEnabled() return n.motion end
 function widget:SetMouseMotionEnabled(v) n.motion=v end
 function widget:IsMouseClickEnabled() return n.click end
 function widget:SetMouseClickEnabled(v) n.click=v end
 function widget:CanPropagateMouseMotion() return n.propagate end
 function widget:SetPropagateMouseMotion(v) n.propagate=v end
 function widget:IsMouseWheelEnabled() return n.wheel end
 function widget:EnableMouseWheel(v) n.wheel=v end
 n.oldWheel=function(_,d) n.zoom=n.zoom+d end
 n.oldEnter=function() clock:Show() end
 widget:SetScript('OnMouseWheel',n.oldWheel);widget:SetScript('OnEnter',n.oldEnter)
 C_Minimap={
  GetNumTrackingTypes=function() return 1 end,
  GetTrackingInfo=function() return {name='Track Humanoids',spellID=5225,active=n.tracking} end,
  GetViewRadius=function() return n.zoom==0 and n.radius or 100 end,
  GetDrawGroundTextures=function() return n.ground end,
  SetDrawGroundTextures=function(v) n.ground=v end,
  IsRotateMinimapIgnored=function() return n.rotate end,
  SetIgnoreRotateMinimap=function(v) n.rotate=v end,
 }
 GetPhysicalScreenSize=function() return 2560,1440 end
 IsInInstance=function() return false end
 return n
end

if mode ~= 'missing-core' then
 F.navPatch = patch
 F.LoadStock(mode ~= 'missing-codex')
 assert(Polestar.version == '0.4.3.1', 'Compatibility check must use real stock version metadata')
end
local native = nativeFixture()
assert(PolestarPlannerDB == nil, 'Not a fresh companion profile')
local pp, toc = F.LoadAddon(packageRoot, 'Polestar_Planner')
assert(UnitName('player') == 'Rowan', 'Fixture accidentally uses a personal character')
assert(toc:find('## Dependencies: Polestar',1,true), 'Package must declare its core dependency')
for _, path in ipairs(F.loaded) do
 assert(not path:find('PolestarPack_',1,true), 'Personal guide pack loaded')
 if path:find('/Polestar_Planner/',1,true) then assert(not path:find('/Tools/',1,true), 'Personal tools included in share TOC') end
end
stub.login();stub.advance(.3)
F.NoErrors()
assert(Questie == nil and OpenMap == nil and ForeverDungeonScout == nil, 'Optional addons were silently injected')

if mode == 'missing-core' then
 assert(Polestar == nil, 'Missing-core scenario loaded core')
 slash('/psmap')('');slash('/psgps')('');slash('/psplanner')('')
 assert(type(pp.GPS.Search('Stratholme')) == 'table', 'Missing dependency did not return an empty search')
 stub.advance(.3);F.NoErrors()
 print('PASS: missing Polestar dependency fails gracefully without account state or callback errors')
 return
end

local P, m = Polestar, assert(pp.LiveMiniMap.GetFrame()).Map
assert(pp.LiveMiniMap.GetFrame():IsShown(), 'Fresh profile should open PS map')
assert(pp.Get('gps.voice') == true, 'Fresh profile lost GPS voice default')
local guide, step = P.Engine.GetGuide(), P.Engine.GetLiveStep()
slash('/psmap')('');assert(not pp.LiveMiniMap.GetFrame():IsShown(), '/psmap did not hide')
slash('/psmap')('');assert(pp.LiveMiniMap.GetFrame():IsShown(), '/psmap did not reopen')
local gpsShown = pp.Get('gps.shown')
slash('/psgps')('');assert(pp.Get('gps.shown') ~= gpsShown, '/psgps did not toggle')
slash('/psgps')('');assert(pp.Get('gps.shown') == gpsShown, '/psgps did not restore')
assert(P.Engine.GetGuide() == guide and P.Engine.GetLiveStep() == step, 'Map commands changed guide progress')
assert(not SlashCmdList.AURUMLEVELSIXTY, 'Personal tier-guide command leaked')
print('PASS: actual package TOC/XML, fresh Rowan Ash profile, stock 0.4.3.1, map/GPS toggles, no private guide/tool dependency')

if mode == 'missing-codex' then
 pp.GPS.Search('unknown destination');pp.GPS.Stop()
 stub.advance(.3);F.NoErrors()
 print('PASS: missing optional Codex/search data is handled without callback errors')
 return
end

local places = pp.GPS.Search('light hope')
assert(#places > 0, 'Travel-hub search missed Light\'s Hope Chapel')
local found = pp.GPS.Search('Stratholme')
local destination
for _, row in ipairs(found) do if row.kind == 'instance' then destination=row;break end end
assert(destination, 'Dungeon destination missing from stock Codex')
pp.GPS.Go(destination)
local target, trip = P.Nav.GetTarget(), P.Nav.Trip()
assert(target and target.plannerGPS and trip and trip.target == target, 'GPS failed to start native Polestar trip')
assert(pp.Nav.GetTarget() == target, 'PS map and native arrow targets differ')
P.Fire('STEP_CHANGED');stub.advance(.1)
assert(P.Nav.GetTarget() == target and P.Nav.Trip() == trip, 'Compatibility patch did not preserve standalone trip')
local eta=pp.GPS.ETA();assert(type(eta)=='number' and eta>=0,'Final-destination ETA unavailable')
pp.GPS.Stop();assert(not P.Nav.Trip(), 'GPS stop left an active trip')
assert(P.Engine.GetGuide() == guide and P.Engine.GetLiveStep() == step, 'GPS changed guide progress')
print('PASS: stock travel-hub/dungeon search, native arrow/map shared trip, version-matched guide-progress guard, final ETA and stop')

local T,R = pp.NativeTracking,pp.TrackingRings
assert(T and R and pp.NativeHUD,'Tracking modules missing from share TOC')
assert(not native.cluster:IsShown() and not native.widget:IsShown(),'Original minimap visible despite fresh replacement default')
m.Viewport:SetSize(640,520)
m.Viewport.GetLeft=function()return 100 end;m.Viewport.GetTop=function()return 1000 end;m.Viewport.GetEffectiveScale=function()return 1 end
stub.world.moveTo(1423,50,50)
native.tracking=true;m:ShowPlayer()
assert(m.nativeTrackingVisible and native.widget:GetParent()==m.TrackingHost,'Fresh tracking did not attach to PS map')
assert(native.zoom==0 and native.ground==false,'Tracking must use maximum native zoom with terrain disabled')
assert(native.motion and not native.click and native.propagate,'Native hover broke click-through input')
local c,wx,wy=T.PlayerWorld();local x,y,w,h=T.Project(m.bounds,m.View,c,wx,wy,native.radius)
near(native.widget:GetWidth(),w,'Native projection changed scale');near(w,h,'Native projection is not square')
local layer=CreateFrame('Frame',nil,UIParent)
local cache=R.Draw(layer,300,300,2*native.radius,2*native.radius,600,600,native.radius)
assert(#cache.rings==3,'Calibration rings leaked into share build')
for i,yards in ipairs({190,100,35}) do
 local ring=cache.rings[i];assert(ring.count>=12,'Range ring missing')
 local _,_,sx,sy=ring.lines[1]:GetStartPoint()
 near(math.sqrt((sx-300)^2+(-sy-300)^2),yards,'Range guide scaled against observed radius instead of native radius')
 near(ring.lines[1].thickness,1,'Range guide stroke changed')
end
assert(cache.rings[1].label:GetText()=='~190 yd','Observed tracking guide must remain approximate')
T.SetOriginalShown(true)
assert(native.widget:GetParent()==native.cluster and native.widget:IsShown() and native.cluster:IsShown() and native.clock:IsShown(),'Opt-out failed to restore original minimap HUD')
near(native.widget:GetWidth(),140);near(native.widget:GetHeight(),140);near(native.widget:GetScale(),.8);near(native.widget:GetAlpha(),.7)
assert(native.zoom==3 and native.ground and not native.rotate,'Opt-out did not restore native settings')
assert(not native.motion and native.click and not native.propagate and native.wheel,'Opt-out changed independent input flags')
assert(native.widget:GetScript('OnMouseWheel')==native.oldWheel and native.widget:GetScript('OnEnter')==native.oldEnter,'Opt-out did not restore stock scripts')
local point,parent,relative,ax,ay=native.widget:GetPoint()
assert(point=='TOPRIGHT' and parent==native.cluster and relative=='TOPRIGHT' and ax==-5 and ay==-6,'Opt-out lost original native placement')
T.SetOriginalShown(false);m:ShowPlayer()
assert(m.nativeTrackingVisible,'Tracking did not return after minimap opt-out was disabled')
native.tracking=false;m:Refresh(true)
assert(not m.nativeTrackingVisible and native.widget:GetParent()==native.cluster,'Tracking-off failed to restore widget ownership')
assert(not native.cluster:IsShown() and not native.widget:IsShown(),'Tracking-off revived replaced minimap HUD')
F.NoErrors()
print('PASS: maximum-range native radar, click-through hover flags, calibrated 190/100/35 guides, complete minimap opt-out restoration, tracking on/off ownership')
