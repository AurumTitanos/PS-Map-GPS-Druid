-- Keep the original corner HUD hidden while PS map is the map surface.
-- Original frame state stays in memory only, for opt-out and clean restoration.
local _, ns = ...
local H = {}; ns.NativeHUD = H
local entries, buttons = {}, {}
local borrowed, applying, tray, empty, pending
local function safe(fn, ...)
 if type(fn)~='function' then return nil end
 local ok,a,b,c,d,e=pcall(fn,...);if ok then return a,b,c,d,e end
end
local function allowed(frame)
 return frame and not (InCombatLockdown and InCombatLockdown() and safe(frame.IsProtected,frame))
end
local function originalShown() return ns.Get and ns.Get('liveMiniMap.showOriginalMinimap')==true end
local function ownShown(frame) return safe(frame.IsShown,frame)==true end
local function addonButton(frame)
 local name=safe(frame.GetName,frame)
 return type(name)=='string' and (name:find('^LibDBIcon10_') or name:find('MinimapButton$') or name:find('MiniMapButton$'))
end
local function points(frame)
 local out={};local n=safe(frame.GetNumPoints,frame) or 0
 for i=1,n do out[i]={frame:GetPoint(i)} end
 return out
end
local function quietlyHide(frame)
 if not allowed(frame) then pending=true;return end
 local previous=applying;applying=true;safe(frame.Hide,frame);applying=previous
end
local function register(frame,kind)
 if not frame or type(frame.Hide)~='function' or type(frame.Show)~='function' then return end
 local existing=entries[frame];if existing then return existing end
 local e={frame=frame,kind=kind,shown=ownShown(frame)}
 entries[frame]=e
 if kind=='button' then buttons[#buttons+1]=e end
 local function showed()
  if applying or frame==borrowed then return end
  e.shown=true
  if not originalShown() and kind~='button' then quietlyHide(frame) end
 end
 local function hid()
  if applying or frame==borrowed then return end
  -- Parent hiding fires OnHide without changing the child's own shown flag.
  e.shown=ownShown(frame)
 end
 if type(frame.HookScript)=='function' then
  safe(frame.HookScript,frame,'OnShow',showed)
  safe(frame.HookScript,frame,'OnHide',hid)
 elseif hooksecurefunc then
  safe(hooksecurefunc,frame,'Show',showed)
  safe(hooksecurefunc,frame,'Hide',hid)
 end
 return e
end
local chromeNames={
 'MinimapCluster','Minimap','MinimapBackdrop','MinimapBorder','MinimapBorderTop',
 'MinimapCompassTexture','MinimapCompassTextureUnderlay','MinimapNorthTag',
 'MinimapZoneTextButton','MinimapZoneText','MinimapToggleButton','MinimapZoomIn','MinimapZoomOut',
 'MiniMapTracking','MiniMapTrackingButton','MiniMapMailFrame','MiniMapBattlefieldFrame',
 'GameTimeFrame','TimeManagerClockButton','MinimapWeatherFrame','MinimapTrackingButton',
 'MinimapCalendarButton','MinimapClockButton','AddonCompartmentFrame',
}
local function discoverButtons(parent,depth,seen)
 if not parent or seen[parent] or depth<0 then return end
 seen[parent]=true
 if addonButton(parent) then register(parent,'button') end
 if type(parent.GetChildren)~='function' then return end
 local children={parent:GetChildren()}
 for _,child in ipairs(children) do
  if addonButton(child) then register(child,'button') end
  if depth>0 then discoverButtons(child,depth-1,seen) end
 end
end
local function discover()
 for _,name in ipairs(chromeNames) do register(_G[name],'chrome') end
 local seen={}
 discoverButtons(_G.Minimap,2,seen);discoverButtons(_G.MinimapCluster,2,seen)
 -- LibDBIcon also knows buttons already moved away from the native hierarchy.
 local lib
 if LibStub then
  local ok,value=pcall(function() return LibStub('LibDBIcon-1.0',true) end)
  if ok then lib=value end
 end
 local list=lib and safe(lib.GetButtonList,lib)
 if type(list)=='table' then
  for _,name in ipairs(list) do register(safe(lib.GetMinimapButton,lib,name),'button') end
 end
end
local function ensureTray()
 if tray then return end
 tray=CreateFrame('Frame',nil,UIParent)
 tray:SetFrameStrata('DIALOG');tray:SetClampedToScreen(true);tray:EnableMouse(true)
 if ns.Glass and ns.Glass.Menu then ns.Glass.Menu(tray,true)
 else
  local fill=tray:CreateTexture(nil,'BACKGROUND');fill:SetAllPoints(tray);fill:SetColorTexture(.08,.08,.09,.96)
 end
 local title=tray:CreateFontString(nil,'OVERLAY','GameFontHighlightSmall')
 title:SetPoint('TOPLEFT',tray,'TOPLEFT',10,-8);title:SetText('Add-ons')
 empty=tray:CreateFontString(nil,'OVERLAY','GameFontHighlightSmall')
 empty:SetPoint('TOPLEFT',tray,'TOPLEFT',10,-31);empty:SetText('No addon buttons available')
 local close=CreateFrame('Button',nil,tray);close:SetSize(22,22);close:SetPoint('TOPRIGHT',tray,'TOPRIGHT',-2,-2)
 local text=close:CreateFontString(nil,'OVERLAY','GameFontHighlightSmall');text:SetAllPoints(close);text:SetText('x')
 close:SetScript('OnClick',function() tray:Hide() end)
 tray:Hide()
end
local function anchorTray()
 tray:ClearAllPoints()
 local map=_G.PolestarPlannerMiniMap
 if map and safe(map.IsVisible,map) then tray:SetPoint('TOPRIGHT',map,'BOTTOMRIGHT',0,-4)
 else tray:SetPoint('TOPRIGHT',UIParent,'TOPRIGHT',-20,-40) end
end
local function captureButton(e)
 local b=e.frame
 if e.original then return true end
 if not allowed(b) or type(b.SetParent)~='function' then pending=true;return false end
 e.original={parent=b:GetParent(),points=points(b),scale=b:GetScale(),strata=b:GetFrameStrata(),level=b:GetFrameLevel(),
  dragStart=b:GetScript('OnDragStart'),dragStop=b:GetScript('OnDragStop')}
 return true
end
local function restoreButton(e)
 if not e.original then return end
 local b,o=e.frame,e.original
 if not allowed(b) then pending=true;return end
 b:SetParent(o.parent);b:ClearAllPoints()
 for _,p in ipairs(o.points) do b:SetPoint(unpack(p)) end
 b:SetScale(o.scale);b:SetFrameStrata(o.strata);b:SetFrameLevel(o.level)
 b:SetScript('OnDragStart',o.dragStart);b:SetScript('OnDragStop',o.dragStop)
 if e.shown then b:Show() else b:Hide() end
 e.original=nil
end
function H.Apply()
 if applying then return end
 applying=true;pending=false
 discover()
 if originalShown() then
  if tray then tray:Hide() end
  for _,e in ipairs(buttons) do restoreButton(e) end
  for frame,e in pairs(entries) do
   if e.kind~='button' and frame~=borrowed then
    if allowed(frame) then if e.shown then frame:Show() else frame:Hide() end else pending=true end
   end
  end
 else
  ensureTray();anchorTray()
  local count=0
  for _,e in ipairs(buttons) do
   if captureButton(e) and allowed(e.frame) then
    local b=e.frame
    b:SetParent(tray);b:SetScale(1);b:SetFrameStrata(tray:GetFrameStrata());b:SetFrameLevel(tray:GetFrameLevel()+1)
    b:SetScript('OnDragStart',nil);b:SetScript('OnDragStop',nil)
    b:ClearAllPoints()
    if e.shown then
     count=count+1;b:SetPoint('CENTER',tray,'TOPLEFT',24+((count-1)%6)*36,-48-math.floor((count-1)/6)*36);b:Show()
    else b:Hide() end
   end
  end
  local width=count==0 and 196 or math.max(120,math.min(6,count)*36+12)
  tray:SetSize(width,math.max(1,math.ceil(count/6))*36+34)
  empty:SetShown(count==0)
  for frame,e in pairs(entries) do
   if e.kind~='button' and frame~=borrowed then
    if allowed(frame) then frame:Hide() else pending=true end
   end
  end
 end
 applying=false
end
function H.SetBorrowed(widget)
 -- Snapshot before NativeTracking changes the widget. Its own restore runs
 -- before SetBorrowed(nil), so these hooks never fight navigation geometry.
 if widget then register(widget,'chrome') end
 borrowed=widget
end
function H.ToggleButtons()
 H.Apply()
 if originalShown() or not tray then return false end
 tray:SetShown(not tray:IsShown());return tray:IsShown()
end
function H.ButtonsShown() return tray and tray:IsShown() or false end

local driver=CreateFrame('Frame')
for _,event in ipairs({'PLAYER_LOGIN','PLAYER_ENTERING_WORLD','PLAYER_REGEN_ENABLED','ADDON_LOADED'}) do
 safe(driver.RegisterEvent,driver,event)
end
driver:SetScript('OnEvent',function() H.Apply() end)
local elapsed=0
driver:SetScript('OnUpdate',function(_,dt)
 elapsed=elapsed+dt
 if elapsed<.5 then return end
 elapsed=0;H.Apply()
end)
