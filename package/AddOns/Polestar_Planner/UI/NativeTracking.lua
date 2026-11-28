-- One PS map surface. Native tracking dots share its world projection.
-- No unit positions are extracted.
local _, ns = ...
local T = {}; ns.NativeTracking = T
local state, owner, failed
local function readable(v) return not (issecretvalue and issecretvalue(v)) end
local function number(v) return readable(v) and type(v)=='number' and v==v and math.abs(v)<1e12 end
local function safe(fn, ...)
 if type(fn)~='function' then return nil end
 local ok,a,b,c,d,e,f = pcall(fn,...); if ok then return a,b,c,d,e,f end
end
local function combat() return InCombatLockdown and InCombatLockdown() end

-- The native engine needs minimap mouse-motion hit testing to resolve a blip.
-- Clicks pass through; PS map continues to own dragging and scrolling.
local radarTip, displacedTip
local function inMap(frame,f)
 for _=1,20 do
  if frame==f.Viewport then return true end
  if not frame or type(frame.GetParent)~='function' then return false end
  frame=safe(frame.GetParent,frame)
 end
 return false
end
local function focusedOnMap(f)
 local list=safe(GetMouseFoci)
 if type(list)=='table' then
  if #list==0 then return false end
  -- Do not display radar tips through an unrelated foreground window/menu.
  return inMap(list[1],f)
 end
 return inMap(safe(GetMouseFocus),f)
end
local function borrowHover(s)
 local m=s.widget
 -- Read each independent flag before changing it. EnableMouse(false) alone
 -- disables the native blip hit test even if SetMinimapMouseover is called.
 for _,method in ipairs({'SetMouseMotionEnabled','IsMouseMotionEnabled','SetMouseClickEnabled','IsMouseClickEnabled','SetPropagateMouseMotion','CanPropagateMouseMotion'}) do
  if type(m[method])~='function' then return false end
 end
 local motion,click,propagate=safe(m.IsMouseMotionEnabled,m),safe(m.IsMouseClickEnabled,m),safe(m.CanPropagateMouseMotion,m)
 if type(motion)~='boolean' or type(click)~='boolean' or type(propagate)~='boolean' then return false end
 s.hover={motion=motion,click=click,propagate=propagate,enter=m:GetScript('OnEnter'),leave=m:GetScript('OnLeave'),update=m:GetScript('OnUpdate')}
 -- Avoid the stock enter handler bringing zoom controls back or installing
 -- its shared GameTooltip updater. The map's existing update owns our tip.
 m:SetScript('OnEnter',function() T.Hover(s.map) end)
 m:SetScript('OnLeave',function() T.ClearHover(s.map,true) end)
 m:SetScript('OnUpdate',nil)
 safe(m.SetMouseClickEnabled,m,false)
 safe(m.SetPropagateMouseMotion,m,true)
 safe(m.SetMouseMotionEnabled,m,true)
 return safe(m.IsMouseMotionEnabled,m)==true and safe(m.IsMouseClickEnabled,m)==false and safe(m.CanPropagateMouseMotion,m)==true
end
local function restoreHover(s)
 local h,m=s.hover,s.widget
 if not h then return end
 m:SetScript('OnEnter',h.enter);m:SetScript('OnLeave',h.leave);m:SetScript('OnUpdate',h.update)
 safe(m.SetMouseMotionEnabled,m,h.motion);safe(m.SetMouseClickEnabled,m,h.click);safe(m.SetPropagateMouseMotion,m,h.propagate)
end
function T.ClearHover(f,restoreTip)
 if radarTip and radarTip:IsShown() then radarTip:Hide() end
 local old=displacedTip;displacedTip=nil
 if not (restoreTip and f and old and GameTooltip and focusedOnMap(f)
  and inMap(old,f) and safe(old.IsVisible,old) and safe(old.IsMouseOver,old)) then return end
 local current=safe(GameTooltip.GetOwner,GameTooltip)
 if current~=old and safe(GameTooltip.IsShown,GameTooltip) then return end
 local enter=safe(old.GetScript,old,'OnEnter')
 if type(enter)=='function' then safe(enter,old) end
end
function T.Hover(f)
 local s=state
 if s and s.map~=f then return false end
 if not (s and s.map==f and f.nativeTrackingVisible and s.widget==Minimap
  and not f.dragging and safe(f.IsVisible,f) and focusedOnMap(f)) then
  T.ClearHover(f,true);return false
 end
 if safe(IsMouseButtonDown,'LeftButton') or safe(IsMouseButtonDown,'RightButton') then
  T.ClearHover(f,false);return false
 end
 local cx,cy=safe(GetCursorPosition)
 local scale=safe(f.Viewport.GetEffectiveScale,f.Viewport)
 local left,top=safe(f.Viewport.GetLeft,f.Viewport),safe(f.Viewport.GetTop,f.Viewport)
 if not(number(cx) and number(cy) and number(scale) and scale>0 and number(left) and number(top)
  and number(s.x) and number(s.y) and number(s.side)) then T.ClearHover(f,true);return false end
 local dx,dy=cx/scale-left-s.x,top-cy/scale-s.y
 if dx*dx+dy*dy>(s.side*.5)^2 then T.ClearHover(f,true);return false end
 if not radarTip then
  local ok,tip=pcall(CreateFrame,'GameTooltip','PolestarPlannerRadarTooltip',UIParent,'GameTooltipTemplate')
  if not ok or not tip then return false end
  radarTip=tip;tip:Hide()
  if tip.SetFrameStrata then tip:SetFrameStrata('TOOLTIP') end
 end
 if type(radarTip.SetMinimapMouseover)~='function' then T.ClearHover(f,true);return false end
 radarTip:SetOwner(UIParent,'ANCHOR_CURSOR')
 local ok=pcall(radarTip.SetMinimapMouseover,radarTip)
 if not ok or not radarTip:IsShown() then T.ClearHover(f,true);return false end
 -- Enemy names win only when the engine actually produced a tooltip.
 -- Keep quest/service ownership so its original hover can resume afterwards.
 local tipOwner=GameTooltip and safe(GameTooltip.GetOwner,GameTooltip)
 if tipOwner and inMap(tipOwner,f) and safe(GameTooltip.IsShown,GameTooltip) then
  displacedTip=tipOwner;GameTooltip:Hide()
 end
 return true
end

-- Use the Planner adapter's actual public coordinate contract. It intentionally
-- does not expose core Compat.GetPlayerWorldPosition.
function T.PlayerWorld()
 local compat=ns.Compat
 local map,x,y=safe(compat and compat.GetPlayerMapPosition)
 if not number(map) or not number(x) or not number(y) then return nil end
 return safe(compat and compat.MapToWorld,map,x,y)
end
function T.Status() return T.status or 'Waiting for visible PS map' end
function T.Enabled() return ns.Get('liveMiniMap.trackHumanoids')~=false end
function T.Tracking()
 local api=C_Minimap or {}
 local count=safe(api.GetNumTrackingTypes or GetNumTrackingTypes)
 if not number(count) then return false end
 local names={['Track Humanoids']=true}
 for _,id in ipairs({5225,19883}) do
  local name=safe(C_Spell and C_Spell.GetSpellName or GetSpellInfo,id)
  if readable(name) and type(name)=='string' then names[name]=true end
 end
 for i=1,count do
  local info,_,active=safe(api.GetTrackingInfo or GetTrackingInfo,i)
  local name,id=info,nil
  if readable(info) and type(info)=='table' then name,active,id=info.name,info.active,info.spellID end
  if readable(name) and readable(id) and readable(active) and (active==true or active==1)
   and (id==5225 or id==19883 or (type(name)=='string' and names[name])) then return true end
 end
 return false
end
local function notify(reason)
 T.lastError=reason;T.status=reason
 if failed~=reason then failed=reason; if Polestar and Polestar.Print then Polestar.Print('PS map tracking: '..reason) end end
end
local function capabilities()
 local a=C_Minimap
 if not Minimap or not a or type(a.GetViewRadius)~='function' or type(a.GetDrawGroundTextures)~='function'
  or type(a.SetDrawGroundTextures)~='function' or type(a.IsRotateMinimapIgnored)~='function'
  or type(a.SetIgnoreRotateMinimap)~='function' then return false,'This client lacks the native tracking overlay APIs; the tracking overlay is unavailable.' end
 if safe(Minimap.IsProtected,Minimap) then return false,'The minimap is protected; tracking overlay is unavailable.' end
 return true
end
-- Project a north-up engine minimap into the same world bounds as terrain.
function T.Project(b,v,c,wx,wy,r)
 if not b or not v or not readable(c) or c~=b.c then return nil end
 if not (number(wx) and number(wy) and number(r) and number(b.left) and number(b.top) and number(b.kx) and number(b.ky) and number(v.drawWidth) and number(v.drawHeight) and number(v.offsetX) and number(v.offsetY)) then return nil end
 if r<=0 or b.kx==0 or b.ky==0 then return nil end
 local w,h=2*r*math.abs(b.kx)*v.drawWidth,2*r*math.abs(b.ky)*v.drawHeight
 if w<=0 or h<=0 then return nil end
 return v.offsetX+(wy-b.left)*b.kx*v.drawWidth,v.offsetY+(wx-b.top)*b.ky*v.drawHeight,w,h
end
local function points(frame)
 local out={};for i=1,frame:GetNumPoints() do out[i]={frame:GetPoint(i)} end;return out
end
local function addonButton(frame)
 local name=safe(frame.GetName,frame)
 return type(name)=='string' and (name:find('^LibDBIcon10_') or name:find('MinimapButton$') or name:find('MiniMapButton$'))
end
local function stash(s,frame)
 if not frame or frame==s.widget or safe(frame.IsProtected,frame) then return end
 -- HBD/Questie can recycle a known pin back onto Minimap. A remembered pin
 -- still needs its hidden parent reasserted; do not take ownership twice.
 if s.seen[frame] then
  if not addonButton(frame) and safe(frame.GetParent,frame)==s.widget then frame:SetParent(s.sink) end
  return
 end
 local parent=safe(frame.GetParent,frame)
 -- Frames only: region textures stay hidden by the existing snapshot logic.
 if not parent or type(frame.GetNumPoints)~='function' or type(frame.SetParent)~='function' then return end
 local e={frame=frame,parent=parent,shown=frame:IsShown()}
 if addonButton(frame) and e.shown then
  e.points=points(frame);e.dragStart=frame:GetScript('OnDragStart');e.dragStop=frame:GetScript('OnDragStop')
  e.strata=frame:GetFrameStrata();e.level=frame:GetFrameLevel();e.scale=frame:GetScale()
  frame:SetScript('OnDragStart',nil);frame:SetScript('OnDragStop',nil)
  s.buttons[#s.buttons+1]=e
 else frame:SetParent(s.sink) end
 s.seen[frame]=true;s.stashed[#s.stashed+1]=e
end
local function sweep(s)
 for _,frame in ipairs({s.widget:GetChildren()}) do stash(s,frame) end
 for _,name in ipairs({'MinimapCluster','GameTimeFrame','TimeManagerClockButton','MiniMapMailFrame','MiniMapTracking','MiniMapTrackingButton','MinimapZoneTextButton','MinimapToggleButton','MinimapWeatherFrame'}) do stash(s,_G[name]) end
 for i,e in ipairs(s.buttons) do
  local b=e.frame;b:SetParent(s.tray);b:ClearAllPoints();b:SetScale(1)
  b:SetFrameStrata(s.tray:GetFrameStrata());b:SetFrameLevel(s.tray:GetFrameLevel()+1)
  b:SetPoint('CENTER',s.tray,'TOPLEFT',24+((i-1)%6)*38,-24-math.floor((i-1)/6)*38);b:Show()
 end
 s.tray:SetSize(math.max(1,math.min(6,#s.buttons))*38+10,math.max(1,math.ceil(#s.buttons/6))*38+10)
end
function T.ToggleButtons()
 if ns.NativeHUD then return ns.NativeHUD.ToggleButtons() end
 if not state then return end
 if combat() then return end
 state.tray:SetShown(not state.tray:IsShown())
end
function T.ButtonsShown() if ns.NativeHUD then return ns.NativeHUD.ButtonsShown() end;return state and state.tray:IsShown() or false end
function T.SetOriginalShown(on)
 ns.Set("liveMiniMap.showOriginalMinimap",on and true or false)
 T.Restore()
 if ns.NativeHUD then ns.NativeHUD.Apply() end
 if ns.LiveMiniMap then ns.LiveMiniMap.Refresh(true) end
end
-- PS map owns its camera; native zoom stays at maximum range. Native blips
-- distort when their canvas is clipped, so bound the camera scale separately.
local STOP_MARGIN, RESUME_MARGIN, ZOOM_MARGIN = 8, 12, 14
function T.Zoom() return false end
function T.MaxCameraZoom(f,w,h,lw,lh)
 local b=f.bounds;local r=f.trackingRadius or safe(C_Minimap and C_Minimap.GetViewRadius)
 local c=T.PlayerWorld()
 if not b or not readable(c) or c~=b.c or not number(r) or r<=0 then return nil end
 if not(number(w) and number(h) and number(lw) and number(lh) and number(b.kx) and number(b.ky))
  or math.min(w,h,lw,lh)<=0 or b.kx==0 or b.ky==0 then return nil end
 local base=math.min(w/lw,h/lh)
 local diameter=math.max(2*r*math.abs(b.kx)*lw*base,2*r*math.abs(b.ky)*lh*base)
 if not number(diameter) or diameter<=0 then return nil end
 -- ComputeView has a floor of one. If even that cannot fit, Fits hides dots.
 return math.max(1,(math.min(w,h)-2*ZOOM_MARGIN)/diameter)
end
function T.CameraZoom(f,w,h,lw,lh)
 local limit=T.MaxCameraZoom(f,w,h,lw,lh)
 if not limit then return nil end
 local available=math.min(w,h)-2*ZOOM_MARGIN
 if available<=0 then return 1 end
 return math.max(1,limit*.72*math.min(w,h)/available)
end
function T.Fits(f,x,y,w,h,pad)
 local v=f and f.View;pad=pad or RESUME_MARGIN
 if not(v and number(v.width) and number(v.height) and number(x) and number(y) and number(w) and number(h))
  or w<16 or h<16 or w>8192 or h>8192 or math.abs(w-h)>math.max(w,h)*.01 then return false end
 local side=math.max(w,h)
 if x-side/2<pad or y-side/2<pad or x+side/2>v.width-pad or y+side/2>v.height-pad then return false end
 local left,top=safe(f.Viewport.GetLeft,f.Viewport),safe(f.Viewport.GetTop,f.Viewport)
 local scale=safe(f.Viewport.GetEffectiveScale,f.Viewport)
 local sw,sh=safe(GetPhysicalScreenSize)
 if not number(sw) or not number(sh) then
  local us=safe(UIParent.GetEffectiveScale,UIParent)
  local uw,uh=safe(UIParent.GetWidth,UIParent),safe(UIParent.GetHeight,UIParent)
  if number(us) and number(uw) and number(uh) then sw,sh=us*uw,us*uh end
 end
 if not(number(left) and number(top) and number(scale) and number(sw) and number(sh)) or scale<=0 then return false end
 return (left+x-side/2)*scale>=pad and (left+x+side/2)*scale<=sw-pad
  and (top-y-side/2)*scale>=pad and (top-y+side/2)*scale<=sh-pad
end
local function suspendNative(f,reason)
 T.ClearHover(f,true)
 if state and state.map==f then
  if state.widget:IsShown() then state.widget:Hide() end
  if state.host:IsShown() then state.host:Hide() end
 end
 f.nativeTrackingVisible=false;f.trackingPresentation=nil
 if reason then T.status=reason end
end
function T.Suspend(f,reason)
 suspendNative(f,reason)
 if ns.TrackingQuestPins then ns.TrackingQuestPins.SetActive(false) end
end
-- Called every visible frame, independently of the 5Hz map-data polling.
-- Moving the outer window can cross a screen edge without a size event.
function T.CheckBounds(f)
 if not state or state.map~=f or not f.nativeTrackingVisible then return end
 if not T.Fits(f,state.x,state.y,state.side,state.side,STOP_MARGIN) then
  T.Suspend(f,'Tracking paused at map edge · Player recenters')
 end
end
local function drawRings(f,x,y,w,h,r)
 if not ns.TrackingRings then return end
 local layer=f.TrackingRingLayer
 if type(layer)~='table' and type(layer)~='userdata' then
  layer=CreateFrame('Frame',nil,f.Viewport);layer:SetAllPoints(f.Viewport);layer:EnableMouse(false)
  f.TrackingRingLayer=layer;f.trackingRingGeometry=nil
  if layer.SetIgnoreParentAlpha then layer:SetIgnoreParentAlpha(true) end
 end
 local level=f.RouteLayer:GetFrameLevel()-1
 if layer:GetFrameLevel()~=level then layer:SetFrameLevel(level) end
 local old=f.trackingRingGeometry
 local scale=safe(f.Viewport.GetEffectiveScale,f.Viewport)
 local width,height=f.View.width,f.View.height
 if not old or old.layer~=layer or math.abs(old.x-x)>.001 or math.abs(old.y-y)>.001
  or old.w~=w or old.h~=h or old.r~=r or old.width~=width or old.height~=height or old.scale~=scale then
  ns.TrackingRings.Draw(layer,x,y,w,h,width,height,r)
  f.trackingRingGeometry={layer=layer,x=x,y=y,w=w,h=h,r=r,width=width,height=height,scale=scale}
 end
 if not layer:IsShown() then layer:Show() end
end
local function hideRings(f)
 local layer=f and f.TrackingRingLayer
 if type(layer)=='table' or type(layer)=='userdata' then layer:Hide() end
end

local cameraKeys={'mapID','follow','followPaused','zoom','focusX','focusY','autoZoomTarget','autoZoomTime','autoZoomPauseUntil','overviewUntil','autoZoomReset'}
local function unlock()
 if not owner then return end
 local f=owner
 local z=f.trackingZoomSession
 if type(z)=='table' and z.widget==Minimap then
  Minimap.SetZoom=z.method;if number(z.zoom) then safe(z.method,Minimap,z.zoom) end
 end
 f.trackingZoomSession=nil
 if f.trackingCamera then for _,k in ipairs(cameraKeys) do f[k]=f.trackingCamera[k] end end
 f.trackingPresentation=nil;f.trackingZoomLimit=nil
 f.trackingCamera=nil; f.trackingZoom=nil; f.trackingInitialFit=nil; f.nativeTrackingVisible=false; hideRings(f); f.trackingRadius=nil; f.trackingLocked=false; f.autoZoomTime=nil; f.dirty=true; f.artDirty=true
 owner=nil
end
function T.Restore(f,keepCamera)
 if f and owner and f~=owner then return end
 T.ClearHover(f or owner,false)
 if ns.TrackingQuestPins then ns.TrackingQuestPins.SetActive(false) end
 if not state then if not keepCamera then unlock() end;if ns.NativeHUD then ns.NativeHUD.SetBorrowed(nil);ns.NativeHUD.Apply() end;return end
 local protected=safe(state.widget.IsProtected,state.widget)
 for _,e in ipairs(state.stashed) do protected=protected or safe(e.frame.IsProtected,e.frame) end
 if combat() and protected then state.widget:Hide();state.host:Hide();state.tray:Hide();state.map.nativeTrackingVisible=false;T.pendingRestore=true;T.keepCameraRestore=keepCamera;return end
 local s,m=state,Minimap
 s.map.nativeTrackingVisible=false
 -- Restore only the widget borrowed by this module, not another addon's replacement.
 if m==s.widget then
  m:Hide();m:SetParent(s.parent);m:ClearAllPoints()
  m:SetScale(s.scale);m:SetSize(s.width,s.height);m:SetAlpha(s.alpha)
  if type(s.clamped)=='boolean' then safe(m.SetClampedToScreen,m,s.clamped) end
  m:SetFrameStrata(s.strata);m:SetFrameLevel(s.level);m:EnableMouse(s.mouse)
  restoreHover(s)
  if number(s.iconScale) then safe(m.SetIconScale,m,s.iconScale) end
  m:SetScript('OnMouseWheel',s.wheelScript);m:EnableMouseWheel(s.wheelEnabled)
  if s.setZoom then m.SetZoom=s.setZoom;if number(s.zoom) then s.setZoom(m,s.zoom) end end
  for _,e in ipairs(s.stashed) do
   local b=e.frame
   if b:GetParent()==s.sink or b:GetParent()==s.tray then b:SetParent(e.parent) end
   if e.points then
    b:ClearAllPoints();for _,p in ipairs(e.points) do b:SetPoint(unpack(p)) end
    b:SetScale(e.scale);b:SetFrameStrata(e.strata);b:SetFrameLevel(e.level)
    b:SetScript('OnDragStart',e.dragStart);b:SetScript('OnDragStop',e.dragStop)
   end
   b:SetShown(e.shown)
  end
  for _,p in ipairs(s.points) do m:SetPoint(unpack(p)) end
  C_Minimap.SetDrawGroundTextures(s.ground);C_Minimap.SetIgnoreRotateMinimap(s.rotation)
  for _,entry in ipairs(s.hidden) do if entry.shown then entry.frame:Show() end end
  if s.shown then m:Show() end
 end
 s.host:Hide();s.tray:Hide();s.sink:Hide();state=nil;T.pendingRestore=nil;T.keepCameraRestore=nil
 if not keepCamera then unlock() end
 if ns.NativeHUD then ns.NativeHUD.SetBorrowed(nil);ns.NativeHUD.Apply() end
end
local function attach(f)
 if state then return state.widget==Minimap and state.map==f end
 if combat() then T.status='Waiting until combat ends';return false end
 local m,a=Minimap,C_Minimap
 local ground,rotation=safe(a.GetDrawGroundTextures),safe(a.IsRotateMinimapIgnored)
 if type(ground)~='boolean' or type(rotation)~='boolean' then notify('Native map settings unavailable; tracking overlay is unavailable.');return false end
 local hidden,seen={},{}
 local function collect(frame)
  if not frame or seen[frame] or frame==m then return true end
  seen[frame]=true
  if safe(frame.IsProtected,frame) then return not frame:IsShown() end
  hidden[#hidden+1]={frame=frame,shown=frame:IsShown()};return true
 end
 -- Decorations and addon pins are ordinary children/regions, separate from engine blips.
 for _,frame in ipairs({m:GetChildren()}) do if not collect(frame) then notify('A protected minimap control prevents the overlay.');return false end end
 for _,frame in ipairs({m:GetRegions()}) do collect(frame) end
 for _,name in ipairs({'MinimapBackdrop','MinimapBorder','MinimapBorderTop','MinimapCompassTexture','MinimapNorthTag','MinimapZoneText','MinimapZoomIn','MinimapZoomOut'}) do
  if not collect(_G[name]) then notify('A protected minimap control prevents the overlay.');return false end
 end
 local host=f.TrackingHost
 if type(host)~='table' and type(host)~='userdata' then host=CreateFrame('Frame',nil,f.Viewport);f.TrackingHost=host;host:SetClipsChildren(false);host:EnableMouse(false)
  if host.SetIgnoreParentAlpha then host:SetIgnoreParentAlpha(true) end end
 host:SetFrameStrata(f.MarkerLayer:GetFrameStrata());host:SetFrameLevel(f.MarkerLayer:GetFrameLevel()+6)
 local s={widget=m,map=f,host=host,parent=m:GetParent(),width=m:GetWidth(),height=m:GetHeight(),scale=m:GetScale(),alpha=m:GetAlpha(),strata=m:GetFrameStrata(),level=m:GetFrameLevel(),mouse=m:IsMouseEnabled(),shown=m:IsShown(),ground=ground,rotation=rotation,points={},hidden=hidden}
 for i=1,m:GetNumPoints() do s.points[i]={m:GetPoint(i)} end
 s.clamped=safe(m.IsClampedToScreen,m)
 s.iconScale=safe(m.GetIconScale,m)
 s.wheelScript=m:GetScript('OnMouseWheel');s.wheelEnabled=safe(m.IsMouseWheelEnabled,m)==true
 s.zoom=safe(m.GetZoom,m);s.setZoom=type(m.SetZoom)=='function' and m.SetZoom or nil
 local sink=f.TrackingSink
 if type(sink)~='table' and type(sink)~='userdata' then sink=CreateFrame('Frame',nil,UIParent);f.TrackingSink=sink end
 sink:Hide();s.sink=sink;s.seen={};s.stashed={};s.buttons={}
 local tray=f.TrackingButtons
 if type(tray)~='table' and type(tray)~='userdata' then
  tray=CreateFrame('Frame',nil,f:GetParent());f.TrackingButtons=tray;tray:SetFrameStrata('DIALOG');tray:EnableMouse(true)
  tray:SetPoint('TOPRIGHT',f,'TOPRIGHT',0,-4);if ns.Glass then ns.Glass.Menu(tray,true) end
 end
 tray:Hide();s.tray=tray
 state=s -- Record before any mutation so a partial failure can be restored.
 if ns.NativeHUD then ns.NativeHUD.SetBorrowed(m) end
 if number(s.iconScale) and type(m.SetIconScale)=='function' then safe(m.SetIconScale,m,math.max(s.iconScale,1.4)) end
 -- Move the native widget first; its former MinimapCluster can then be hidden safely.
 m:Hide();if type(s.clamped)=='boolean' then safe(m.SetClampedToScreen,m,false) end
 m:SetParent(host)
 sweep(s)
 for _,entry in ipairs(hidden) do if entry.shown and not s.seen[entry.frame] then entry.frame:Hide() end end
 m:SetParent(host);m:ClearAllPoints();m:SetScale(1);m:SetAlpha(1)
 -- Capture the original split flags before changing the legacy combined flag.
 if not borrowHover(s) then m:EnableMouse(false) end
 m:SetFrameStrata(host:GetFrameStrata());m:SetFrameLevel(host:GetFrameLevel()+1)
 m:SetScript('OnMouseWheel',function(_,delta)if delta>0 then f:ZoomIn() else f:ZoomOut() end end);m:EnableMouseWheel(true)
 if s.setZoom and number(s.zoom) then
  s.setZoom(m,0)
  m.SetZoom=function(widget,zoom) if not state or state.widget~=widget then return s.setZoom(widget,zoom) end end
 end
 a.SetDrawGroundTextures(false);a.SetIgnoreRotateMinimap(true)
 host:Show();T.lastError=nil;failed=nil
 return true
end
function T.Prepare(f)
 if not f.compact then return false end
 if ns.NativeHUD then ns.NativeHUD.Apply() end
 if ns.Get('liveMiniMap.showOriginalMinimap')==true then T.status='Original minimap selected';T.Restore(f);return false end
 if not T.Enabled() then T.status='Overlay switched off';T.Restore(f);return false end
 if not T.Tracking() then T.status='Waiting for Track Humanoids';T.Restore(f);T.conflict=false;return false end
 if IsInInstance and IsInInstance() then T.status='Unavailable inside instances';T.Restore(f);return false end
 if T.conflict then return false end
 local ok,reason=capabilities()
 if not ok then T.Restore(f);notify(reason);return false end
 if T.pendingRestore then T.Restore(nil,T.keepCameraRestore);if T.pendingRestore then return false end end
 -- Missing public world coordinates pause dot projection until the map
 -- resolves them; they never select another map surface.
 local radius=safe(C_Minimap.GetViewRadius)
 if not number(radius) or radius<=0 then T.status='Native tracking radius unavailable';T.Restore(f);return false end
 if not owner then
  owner=f;f.trackingCamera={};for _,k in ipairs(cameraKeys) do f.trackingCamera[k]=f[k] end
  f.follow=true;f.followPaused=nil;f.trackingInitialFit=true
  local method=Minimap.SetZoom;local zoom=safe(Minimap.GetZoom,Minimap)
  if type(method)=='function' and number(zoom) then
   f.trackingZoomSession={widget=Minimap,method=method,zoom=zoom}
   safe(method,Minimap,0)
   Minimap.SetZoom=function() end -- native range stays maximal in either location
  end
  f.trackingRadius=safe(C_Minimap.GetViewRadius)
 end
 radius=safe(C_Minimap.GetViewRadius) or radius;f.trackingRadius=radius
 f.trackingLocked=true -- active tracking mode, not a camera/input lock
 return true
end
local function projectScene(f,c,wx,wy,r)
 if not number(r) or r<=0 then suspendNative(f,'Tracking range unavailable');hideRings(f);return end
 local x,y,w,h=T.Project(f.bounds,f.View,c,wx,wy,r)
 -- Rings always keep world distances. Zoom changes their projected size;
 -- ordinary viewport clipping handles arcs outside the picture.
 if x then drawRings(f,x,y,w,h,r) else hideRings(f) end
 return x,y,w,h
end
local function placeNative(f,x,y,w,h)
 local s,m=state,state.widget
 local side=(w+h)/2
 -- Resize only for a genuine camera-scale change. Ordinary movement must
 -- not restart the engine's native icon renderer with Hide/Show or anchors.
 if s.side~=side then
  if m:IsShown() then m:Hide() end
  s.host:SetSize(side,side);m:SetSize(side,side);s.side=side
 end
 if not s.positioned then
  s.host:ClearAllPoints()
  m:ClearAllPoints();m:SetPoint('CENTER',s.host,'CENTER',0,0)
 end
 if not s.positioned or math.abs(s.x-x)>.001 or math.abs(s.y-y)>.001 then
  s.host:SetPoint('CENTER',f.Viewport,'TOPLEFT',x,-y)
  s.x,s.y=x,y
 end
 s.positioned=true
 if not s.host:IsShown() then s.host:Show() end
 if not m:IsShown() then m:Show() end
 f.nativeTrackingVisible=true;f.trackingPresentation='overlay'
 T.status='Tracking on PS map · maximum native range'
 local marker=f.PlayerMarker
 if (type(marker)=='table' or type(marker)=='userdata') and marker:IsShown() then marker:Hide() end
end
-- The motion frame supplies the same fresh player sample as its camera.
-- No discovery, addon sweeps, ownership changes or quest filtering run here.
function T.Motion(f,c,wx,wy)
 if not f.trackingLocked then return false end
 local x,y,w,h=projectScene(f,c,wx,wy,f.trackingRadius)
 local margin=f.nativeTrackingVisible and STOP_MARGIN or RESUME_MARGIN
 if not (x and T.Fits(f,x,y,w,h,margin)) then
  suspendNative(f,'Tracking paused at map edge · Player recenters');return false
 end
 if not state or state.map~=f or not f.nativeTrackingVisible then return false end
 if Minimap~=state.widget or Minimap:GetParent()~=state.host then
  suspendNative(f,'Tracking ownership changed');return false
 end
 placeNative(f,x,y,w,h)
 return true
end
function T.Update(f,c,wx,wy)
 if not f.trackingLocked then return end
 if state and (Minimap~=state.widget or Minimap:GetParent()~=state.host) then T.conflict=true;T.Restore(f);notify('Another addon moved the minimap; toggle tracking to retry.');return end
 if c==nil then c,wx,wy=T.PlayerWorld() end
 local r=safe(C_Minimap.GetViewRadius)
 f.trackingRadius=r
 local x,y,w,h=projectScene(f,c,wx,wy,r)
 local margin=f.nativeTrackingVisible and STOP_MARGIN or RESUME_MARGIN
 if not (x and T.Fits(f,x,y,w,h,margin)) then
  T.Suspend(f,'Tracking paused at map edge · Player recenters')
  return
 end
 local ok,attached=pcall(attach,f)
 if not ok or not attached then
  if not ok then T.debugError=tostring(attached);T.Restore(f,true) end
  f.nativeTrackingVisible=false;return
 end
 -- The engine only receives a wholly visible square. A clipped square has
 -- been observed to displace and squash native dots, even with a square host.
 -- Panning remains free; unsafe blips are hidden rather than mispositioned.
 sweep(state)
 if ns.TrackingQuestPins then ns.TrackingQuestPins.SetActive(true) end
 placeNative(f,x,y,w,h)
end

function T.SetEnabled(on)
 T.conflict=false
 ns.Set('liveMiniMap.trackHumanoids',on and true or false)
 if not on then T.Restore() end
 if ns.LiveMiniMap then ns.LiveMiniMap.Refresh(true) end
end
local events=CreateFrame('Frame')
for _,event in ipairs({'MINIMAP_UPDATE_TRACKING','PLAYER_REGEN_ENABLED','PLAYER_ENTERING_WORLD'}) do pcall(events.RegisterEvent,events,event) end
events:SetScript('OnEvent',function()
 if T.pendingRestore and not combat() then T.Restore(nil,T.keepCameraRestore) end
 if ns.LiveMiniMap then ns.LiveMiniMap.Refresh(true) end
end)
