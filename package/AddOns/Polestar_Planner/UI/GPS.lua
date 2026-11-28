-- Compact destination search for the private Planner. GPL-3.0-only.
local _, ns = ...
local GPS = {}; ns.GPS = GPS
local eta, tray, quiet, dragging, dragClick, targetButton, targetName, pendingTarget
local destinationText, activeTrip, voicedTarget, voiceHandle
local searchActive=false
local F, box, status, rows, owned, serial = nil, nil, nil, {}, nil, 0
local kinds = {npc=true, object=true, zone=true, instance=true}
local labels = {npc='NPC', object='Object', zone='Zone center', instance='Entrance'}
ns.RegisterDefaults('gps', {shown=true,voice=true})
local function core() return Polestar end
function GPS.VoiceEnabled() return ns.Get('gps.voice')~=false end
function GPS.SetVoiceEnabled(enabled)
 ns.Set('gps.voice',enabled and true or false)
 if not enabled and voiceHandle and StopSound then StopSound(voiceHandle) end
 if not enabled then voiceHandle=nil end
end
local function speak(cue)
 if not GPS.VoiceEnabled() or not PlaySoundFile then return end
 if voiceHandle and StopSound then StopSound(voiceHandle) end
 local ok,handle=PlaySoundFile('Interface\\AddOns\\Polestar_Planner\\Media\\UI\\gps-'..cue..'.ogg','Dialog')
 voiceHandle=ok and handle or nil
end
local function arrived(target)
 if not target or voicedTarget==target then return end
 voicedTarget=target;speak('arrived')
end
local function message(s)
 if not status then return end
 status:SetText(s)
 if s:find('^No ') or s:find('unavailable') or s:find('after combat') then
  for _,r in ipairs(rows) do r:Hide();r.result=nil end
  status:Show();tray:SetHeight(38);tray:Show()
 end
end
local function blocked()
 if InCombatLockdown() then message('Available after combat'); return true end
 local p=core()
 if not (p and p.Search and p.Codex and p.Nav and p.Nav.StartTrip) then message('Polestar navigation unavailable'); return true end
end
local function showMap()
 local mini=ns.LiveMiniMap
 if mini then
  mini.Show()
  local f=mini.GetFrame()
  if f and f.Map then f.Map:SetFollow(true); f.Map:ShowPlayer(); if f.Map.FocusDestination then f.Map:FocusDestination() end end
 end
end
function GPS.Point(result)
 local p=core(); local X,C=p.Codex,p.Compat
 if result.kind=='place' then return result.point, 'Town / travel hub'
 elseif result.kind=='instance' then
  local e=X.Instance(result.id); return e and e.entrance, 'Entrance'
 elseif result.kind=='zone' then
  local id=tonumber(result.id)
  if id and C.MapToWorld(id,50,50) then return {map=id,x=50,y=50}, 'Zone center (approx.)' end
  return nil
 end
 local e=result.kind=='npc' and X.Npc(result.id) or result.kind=='object' and X.Object(result.id)
 if not e then return nil end
 if e.instance then
  local d=X.Instance(e.instance)
  return d and d.entrance, 'Dungeon entrance; NPC is inside'
 end
 local pc,px,py=C.GetPlayerWorldPosition()
 local best,score
 for _,s in ipairs(e.spawns or {}) do
  local c,x,y=C.MapToWorld(s.map,s.x,s.y,s.f)
  if c then
   local distance=pc and px and py and ((x-px)^2+(y-py)^2) or 0
   if pc and pc~=c then distance=distance+1e15 end
   if not score or distance<score then best,score=s,distance end
  end
 end
 return best, labels[result.kind]
end
local function clearRows()
 for _,r in ipairs(rows) do r:Hide(); r.result=nil end
 if tray then tray:Hide() end
end
-- This NPC is in the static Codex but was absent at Light's Hope on 2026-11-28.
-- Keep the exception local to GPS services; do not rewrite the shared Codex.
local unavailableNPC={[16376]=true}
function GPS.IsUnavailableNPC(id)return unavailableNPC[id]==true end
function GPS.FindService(key)
 local p=core();local nearby=p.Nav.nearby
 local place,seconds=nearby.Find(key)
 if not place or key=='mailbox' or not unavailableNPC[place.id] then return place,seconds end
 local c,x,y=p.Compat.GetPlayerWorldPosition()
 if not c then return nil end
 local candidates={}
 for _,v in ipairs(nearby.PlacesOn(key,c) or {}) do
  if not unavailableNPC[v.id] then candidates[#candidates+1]=v end
 end
 return nearby.Rank(candidates,{c=c,wx=x,wy=y},function(v)return p.Nav.journey.Estimate(nil,v)end)
end
function GPS.TargetMacro(name)
 if type(name)~='string' or name=='' or name:find('[\r\n]') then return nil end
 local body='/cleartarget\n/targetexact '..name..'\n/tm [exists] !1'
 if #body>255 then return nil end
 return body
end
local function setNPC(name)
 targetName=name;GPS.TargetName=name
 if InCombatLockdown() then pendingTarget=true;return end
 pendingTarget=false
 if not targetButton then return end
 local body=GPS.TargetMacro(name)
 targetButton:SetAttribute('macrotext1',body or '')
 targetButton:SetShown(body~=nil)
end
local function remember(t, trip)
 if not (t and trip) then return end
 t.plannerGPS=true
 activeTrip=trip;voicedTarget=nil
 ns.Set('gps.active',{map=t.map,x=t.x,y=t.y,f=t.f,z=t.z,label=t.label,stop=t.stop,
  name=trip.name,detail=trip.label,ends=trip.ends,inside=trip.inside,npcName=t.gpsNPC})
end
function GPS.Resume()
 if blocked() then return end
 searchActive=false;serial=serial+1;clearRows()
 local a=ns.Get('gps.active');local p=core()
 if type(a)~='table' or type(a.map)~='number' or type(a.x)~='number' or type(a.y)~='number' then return end
 -- Entering the dungeon completes its entrance trip, even across Reload.
 if a.ends=='instance' and (p.Compat.IsInInstance() and true or false)~=a.inside then ns.Set('gps.active',nil);return end
 if p.Nav.IsOverride() or p.Nav.IsHeld() then return end
 local t=p.Nav.SetTarget(a.map,a.x,a.y,a.label,a.f,a.stop,a.z)
 if not t then return end
 owned=t;t.plannerGPS=true;t.gpsNPC=a.npcName;setNPC(a.npcName)
 remember(t,p.Nav.StartTrip(t,a.name,a.detail,a.ends))
 destinationText=a.name or a.label or 'Destination';quiet=true;box:SetText(destinationText);quiet=false
 showMap();p.Nav.Refresh()
end
function GPS.Go(result)
 if blocked() then return end
 local p=core(); local target,detail=GPS.Point(result)
 if not target then message('No mapped location for this result'); return end
 local name=result.title
 if result.kind=='zone' then name=name..' (zone center)' end
 local t=p.Nav.SetTarget(target.map,target.x,target.y,name,target.f,nil,target.z)
 if not t then message('Location unavailable'); return end
 t.plannerGPS=true;t.gpsNPC=result.kind=='npc' and result.title or nil
 remember(t,p.Nav.StartTrip(t,name,detail,result.kind=='instance' and 'instance' or nil))
 owned=t;setNPC(t.gpsNPC);searchActive=false; serial=serial+1; clearRows(); box:ClearFocus()
 destinationText=name;quiet=true;box:SetText(destinationText);quiet=false; message(name); showMap(); p.Nav.SayGuideHidden();speak('navigating')
end
function GPS.Service(key)
 if blocked() then return end
 local p=core()
 local place=GPS.FindService(key)
 if not place then message('No available service found');return end
 local t=p.Nav.SetTarget(place.map,place.x,place.y,place.name,place.f,nil,place.z)
 if not t then message('Location unavailable');return end
 t.plannerGPS=true;t.gpsNPC=key~='mailbox' and place.name or nil
 remember(t,p.Nav.StartTrip(t,place.name,key))
 owned=t;setNPC(t.gpsNPC);searchActive=false;serial=serial+1;clearRows();box:ClearFocus()
 destinationText=place.name;quiet=true;box:SetText(destinationText);quiet=false;message(place.name);showMap();p.Nav.SayGuideHidden();speak('navigating')
end
function GPS.Stop()
 searchActive=false
 if voiceHandle and StopSound then StopSound(voiceHandle);voiceHandle=nil end
 setNPC(nil)
 ns.Set('gps.active',nil)
 serial=serial+1; clearRows()
 local n=core() and core().Nav
 if owned and n and n.GetTarget()==owned then n.EndTrip(); if n.GetTarget()==owned then n.ReleaseTarget() end end
 owned=nil;quiet=true;if box then box:SetText('') end;quiet=false;message('Choose a destination')
end
-- Native travel hubs have mapped coordinates but are not a Codex Search kind.
local placeCache
local function folded(value)
 return tostring(value or ''):lower():gsub("’", "'"):gsub("'", ""):gsub('[^%w%s]', ' '):gsub('%s+', ' '):match('^%s*(.-)%s*$')
end
function GPS.Places(query)
 local p=core();local data=p.Nav.GetTravelData();local info=p.Compat.GetPlayerInfo()
 local nodes=data and data.taxi or {};local faction=info and info.faction;local class=info and info.class
 local mask=faction=='Alliance' and 1 or faction=='Horde' and 2 or 0
 if not placeCache or placeCache.nodes~=nodes or placeCache.count~=#nodes or placeCache.faction~=faction or placeCache.class~=class then
  placeCache={nodes=nodes,count=#nodes,faction=faction,class=class,entries={}}
  for _,node in ipairs(nodes) do
   if type(node.name)=='string' and type(node.map)=='number' and type(node.x)=='number' and type(node.y)=='number'
    and (node.faction==3 or node.faction==mask) and (not node.class or node.class==class) then
    placeCache.entries[#placeCache.entries+1]={kind='place',id=node.id,title=node.short or node.name,
     folded=folded(node.name),short=folded(node.short or node.name),point={map=node.map,x=node.x,y=node.y,f=node.f,z=node.z}}
   end
  end
 end
 local q=folded(query);if #q<2 then return {} end
 local matches={}
 for _,entry in ipairs(placeCache.entries) do
  local match=true
  for word in q:gmatch('%S+') do if not entry.folded:find(word,1,true) then match=false;break end end
  if match then matches[#matches+1]={entry=entry,rank=entry.short==q and 3 or entry.short:sub(1,#q)==q and 2 or 1} end
 end
 table.sort(matches,function(a,b)if a.rank~=b.rank then return a.rank>b.rank end;return a.entry.title<b.entry.title end)
 local out,seen={},{}
 for _,m in ipairs(matches)do
  local e=m.entry;local key=e.short..':'..e.point.map
  if not seen[key] then seen[key]=true;out[#out+1]=e;if #out==6 then break end end
 end
 return out
end

function GPS.Search(text)
 if blocked() then return {} end
 local found=GPS.Places(text)
 for _,r in ipairs(core().Search.Query(text,{kinds=kinds,limit=18,perKind=8,subtitles=false}) or {}) do found[#found+1]=r end
 local out={}
 for _,r in ipairs(found or {}) do
  local point,detail=GPS.Point(r)
  if point then
   local zone=core().Compat.GetMapName(point.map) or ''
   out[#out+1]={kind=r.kind,id=r.id,title=r.title,point=r.point,detail=(detail or '')..' · '..zone}
   if #out==6 then break end
  end
 end
 return out
end
function GPS.ETA()
 local p=core();local n=p and p.Nav
 if not owned or not n or n.GetTarget()~=owned then return nil end
 local legs,ci=n.GetRoute()
 local jp=p.UI and p.UI.JourneyPanel
 if jp and legs and ci and legs[ci] then return jp.Compute(legs,ci).total end
 if n.journey and n.journey.Estimate then return n.journey.Estimate(nil,owned,true) end
end
local function text(parent,value,x,y,font)
 local t=parent:CreateFontString(nil,'OVERLAY',font or 'GameFontHighlightSmall')
 t:SetPoint('TOPLEFT',x,y);t:SetText(value);t:SetJustifyH('LEFT');return t
end
local glass=ns.Glass.Surface
local function canClick()
 return not InCombatLockdown() and not dragging and not dragClick and not IsAltKeyDown()
end
local function dragAnywhere(w)
 w:EnableMouse(true)
 w:HookScript('OnMouseDown',function(_,button)
  if button=='LeftButton' and IsAltKeyDown() and not InCombatLockdown() then
   dragging=true;dragClick=true;F:StartMoving()
   if box then box:ClearFocus() end
  end
 end)
 w:HookScript('OnMouseUp',function(_,button)
  if button=='LeftButton' and dragging then
   F:StopMovingOrSizing();dragging=false
   local x,y=F:GetCenter();ns.Set('gps.position',{x=x,y=y})
   C_Timer.After(0,function()dragClick=false end)
  end
 end)
end
local function tip(b,title)
 b:SetScript('OnEnter',function() ns.Widgets.Tooltip(b,'ANCHOR_BOTTOM',title,{}) end)
 b:SetScript('OnLeave',ns.Widgets.HideTip);b:SetScript('OnHide',ns.Widgets.HideTip)
end
local function icon(parent,title,texture,x,y,fn)
 local b=CreateFrame('Button',nil,parent);b:SetSize(24,24);b:SetPoint('TOPLEFT',x,y)
 local t=b:CreateTexture(nil,'ARTWORK');t:SetSize(17,17);t:SetPoint('CENTER');t:SetTexture(texture)
 local h=b:CreateTexture(nil,'HIGHLIGHT');h:SetAllPoints();h:SetColorTexture(.5,.85,.9,.12);b:SetHighlightTexture(h)
 b:SetScript('OnClick',function()if canClick() then fn() end end);dragAnywhere(b);tip(b,title);return b
end
local function build()
 if F then return true end
 local p=core()
 if not (p and type(p.On)=='function') then
  ns.Print('GPS needs Polestar enabled. Enable Polestar, then reload.');return false
 end
 F=CreateFrame('Frame','PolestarPlannerGPSFrame',UIParent);GPS.Frame=F
 F:SetSize(280,68);F:SetFrameStrata('MEDIUM');F:SetClampedToScreen(true);F:SetMovable(true);F:EnableMouse(true);glass(F)
 local pos=ns.Get('gps.position')
 if type(pos)=='table' and type(pos.x)=='number' and type(pos.y)=='number' then F:SetPoint('CENTER',UIParent,'BOTTOMLEFT',pos.x,pos.y)
 else F:SetPoint('TOP',UIParent,'TOP',0,-100) end
 local close=CreateFrame('Button',nil,F);close:SetSize(23,27);close:SetPoint('TOPRIGHT',-4,-4)
 local cross=text(close,'×',7,-5);cross:SetTextColor(.6,.68,.72)
 close:SetScript('OnClick',function()if canClick() then F:Hide();ns.Set('gps.shown',false) end end);dragAnywhere(close);tip(close,'Hide GPS · reopen with the GPS map button')
 box=CreateFrame('EditBox',nil,F);GPS.Box=box;box:SetSize(238,28);box:SetPoint('TOPLEFT',12,-5);box:SetAutoFocus(false);box:SetMaxLetters(100)
 dragAnywhere(F);dragAnywhere(box)
 box:SetFontObject('GameFontHighlight');box:SetTextInsets(3,3,0,0)
 local placeholder=text(box,'Where to?',3,-7);placeholder:SetTextColor(.80,.87,.93)
 local line=F:CreateTexture(nil,'ARTWORK');line:SetHeight(1);line:SetPoint('TOPLEFT',12,-35);line:SetPoint('TOPRIGHT',-12,-35);line:SetColorTexture(.82,.93,1,.16)
 tray=CreateFrame('Frame',nil,F);GPS.Tray=tray;tray:SetPoint('TOPLEFT',F,'BOTTOMLEFT',0,-4);tray:SetWidth(280);tray:SetFrameLevel(F:GetFrameLevel()+5);glass(tray);dragAnywhere(tray);tray:Hide()
 box:SetScript('OnTextChanged',function(_,userInput)
  local q=box:GetText():match('^%s*(.-)%s*$');placeholder:SetShown(q=='')
  if quiet or userInput==false then return end
  searchActive=true
  serial=serial+1;local token=serial;clearRows()
  if #q<2 then message('Type an NPC, place or dungeon');return end
  message('Searching...')
  C_Timer.After(.12,function()
   if token~=serial or not searchActive or not F:IsShown() then return end
   local hits=GPS.Search(q);if token~=serial then return end
   for i,r in ipairs(hits) do local row=rows[i];row.result=r;row.title:SetText(r.title);row.detail:SetText(r.detail);row:Show() end
   tray:SetHeight(math.max(38,12+#hits*36));tray:Show()
   status:SetShown(#hits==0);message(#hits==0 and 'No mapped matches' or '')
  end)
 end)
 box:SetScript('OnEnterPressed',function()if rows[1].result then GPS.Go(rows[1].result)end end)
 box:SetScript('OnEscapePressed',function()searchActive=false;serial=serial+1;clearRows();box:ClearFocus()end)
 local services={{'Bank','bank','Banker'},{'Repair','repair','Repair'},{'Mailbox','mailbox','Mailbox'},{'Vendor','vendor','Bag'},{'Auction house','auction','Hammer'}}
 for i,s in ipairs(services) do
  local key=s[2];local asset=s[3]=='Bag' and 'Interface\\Icons\\INV_Misc_Bag_10' or s[3]=='Hammer' and 'Interface\\Icons\\INV_Hammer_16' or 'Interface\\Minimap\\Tracking\\'..s[3]
  icon(F,s[1],asset,9+(i-1)*26,-39,function()GPS.Service(key)end)
 end
 targetButton=CreateFrame('Button','PolestarGPSTarget',F,'SecureActionButtonTemplate');GPS.TargetButton=targetButton
 targetButton:SetSize(24,24);targetButton:SetPoint('TOPLEFT',140,-39)
 targetButton:RegisterForClicks('AnyUp','AnyDown');targetButton:SetAttribute('useOnKeyDown',false)
 targetButton:SetAttribute('type1','macro');targetButton:SetAttribute('alt-type1','macro');targetButton:SetAttribute('alt-macrotext1','')
 local star=targetButton:CreateTexture(nil,'ARTWORK');star:SetSize(17,17);star:SetPoint('CENTER')
 star:SetTexture('Interface\\TargetingFrame\\UI-RaidTargetingIcon_1')
 dragAnywhere(targetButton)
 targetButton:SetScript('OnEnter',function()ns.Widgets.Tooltip(targetButton,'ANCHOR_BOTTOM','Target '..(targetName or 'NPC'),{'Click to target and mark with a star.','Works within targeting range; marking depends on group permissions.'})end)
 targetButton:SetScript('OnLeave',ns.Widgets.HideTip);targetButton:Hide()
 eta=text(F,'',170,-46);eta:SetWidth(72);eta:SetTextColor(.65,.9,.9)
 tip(F,'GPS · Alt-drag anywhere to move')
 local stop=icon(F,'Stop navigation','Interface\\Buttons\\UI-StopButton',248,-39,GPS.Stop)
 local elapsed=0
 F:SetScript('OnUpdate',function(_,dt)
  elapsed=elapsed+dt;if elapsed<1 then return end;elapsed=0
  local seconds=GPS.ETA()
  eta:SetText(owned and (type(seconds)=='number' and seconds>=0 and seconds<math.huge and string.format('~%d:%02d',math.floor(seconds/60),math.floor(seconds%60)) or 'Estimating…') or '')
  stop:SetAlpha(owned and .9 or .3)
 end)
 local etaTip=CreateFrame('Frame',nil,F);etaTip:SetSize(72,24);etaTip:SetPoint('TOPLEFT',168,-39);etaTip:EnableMouse(true);dragAnywhere(etaTip);tip(etaTip,'ETA to final destination · includes remaining travel legs')
 status=text(tray,'',12,-12);status:SetSize(256,18);status:Hide()
 for i=1,6 do
  local b=CreateFrame('Button',nil,tray);b:SetSize(264,35);b:SetPoint('TOPLEFT',8,-6-(i-1)*36)
  local h=b:CreateTexture(nil,'HIGHLIGHT');h:SetAllPoints();h:SetColorTexture(.4,.8,.85,.10);b:SetHighlightTexture(h)
  dragAnywhere(b);b:SetScript('OnClick',function(self)if canClick() and self.result then GPS.Go(self.result)end end)
  b.title=text(b,'',5,-3,'GameFontHighlight');b.title:SetWidth(254)
  b.detail=text(b,'',5,-20);b.detail:SetTextColor(.55,.65,.7);b.detail:SetWidth(254)
  b:Hide();rows[i]=b
 end
 F:SetScript('OnHide',function()searchActive=false;if dragging then F:StopMovingOrSizing();dragging=false;dragClick=false end;serial=serial+1;box:ClearFocus();clearRows()end)
 core().On('NAV_ARRIVED',function(target)
  if target==owned and activeTrip then
   arrived(target)
   -- GPS routes to the mapped dungeon entrance. Native instance trips wait
   -- for portal entry, so also finish them when the arrow reaches that entrance.
   if activeTrip.ends=='instance' then
    local completedTrip=activeTrip
    C_Timer.After(0,function()
     local n=core() and core().Nav
     if owned==target and n and n.Trip()==completedTrip and n.GetTarget()==target then n.EndTrip(true) end
    end)
   end
  end
 end)
 core().On('NAV_TRIP',function(trip)
  if owned and (not trip or trip.target~=owned) then
   -- Portal entry remains a fallback if the entrance arrival event was skipped.
   local p=core()
   if not trip and activeTrip and activeTrip.ends=='instance'
    and (p.Compat.IsInInstance() and true or false)~=activeTrip.inside then arrived(owned) end
   setNPC(nil)
   owned=nil;activeTrip=nil;ns.Set('gps.active',nil)
   if box:GetText()==destinationText then quiet=true;box:SetText('');quiet=false end
   destinationText=nil;clearRows();status:Hide();eta:SetText('');stop:SetAlpha(.3)
  end
 end)
 return true
end
function GPS.Show()if InCombatLockdown() or not build() then return end;F:Show();ns.Set('gps.shown',true)end
function GPS.Toggle()if InCombatLockdown() then return end;if F and F:IsShown()then F:Hide();ns.Set('gps.shown',false)else GPS.Show()end end
ns.RegisterCommand('gps',GPS.Toggle,'Show destination search')
ns.OnLogin(function()
 if not build() then return end
 if ns.Get('gps.shown') then F:Show() else F:Hide() end
 C_Timer.After(1,GPS.Resume)
end)

local targetEvents=CreateFrame('Frame')
targetEvents:RegisterEvent('PLAYER_REGEN_ENABLED')
targetEvents:SetScript('OnEvent',function()if pendingTarget then setNPC(targetName)end end)
