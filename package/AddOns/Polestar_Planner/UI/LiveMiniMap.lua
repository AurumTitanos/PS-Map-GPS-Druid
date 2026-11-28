-- A movable map-only companion to the full live planner. Each window owns
-- its camera; this frame never selects a guide step or changes navigation.
local ADDON, ns = ...
local W, Theme = ns.Widgets, ns.Theme
local Mini = {}
ns.LiveMiniMap = Mini

ns.RegisterDefaults("liveMiniMap", {
	shown = true, width = 420, height = 380, locked = false, opacity = 1, autoZoom = true,
})

local F, map, header, grip, options, peekTab
local toolbarButtons = {}
local collapsed, collapsing, interacting, awaySince, appliedAlpha, appliedTerrain = false,false,false,nil,nil,nil
local layingOut, saving = false, false
local TOP, CONTROLS = 32, 250
local HIDE_DELAY = 5
local min, max, floor = math.min, math.max, math.floor

local function number(value)
	if ns.Compat and ns.Compat.Readable then value = ns.Compat.Readable(value) end
	if type(value) == "number" and value == value and value > -math.huge and value < math.huge then return value end
end

local function bounds()
	local sw, sh = number(UIParent:GetWidth()) or 1920, number(UIParent:GetHeight()) or 1080
	local maxW, maxH = max(1, sw - 16), max(1, sh - 16)
	return min(280,maxW), min(180,maxH), maxW, maxH
end

local function layout()
	if not F or layingOut then return end
	layingOut = true
	local mapW,mapH=max(1,F:GetWidth()-16),max(1,F:GetHeight()-TOP-8)
	local resized=map:GetWidth()~=mapW or map:GetHeight()~=mapH
	if resized and map.trackingLocked and ns.NativeTracking then ns.NativeTracking.Suspend(map,"Tracking updating after resize") end
	map:ClearAllPoints()
	map:SetPoint("TOPLEFT", F, "TOPLEFT", 8, -TOP)
	map:SetSize(mapW,mapH)
	F.Title:SetWidth(max(1, F:GetWidth() - 32))
	-- Evenly distribute fixed-size controls over the live header width.
	local width=max(24,F:GetWidth()-16)
	local spacing=(width-24)/max(1,#toolbarButtons-1)
	for i,button in ipairs(toolbarButtons) do
		button:ClearAllPoints()
		button:SetPoint("CENTER",header,"LEFT",width-12-(i-1)*spacing,0)
	end
	layingOut = false
	if resized and map.Refresh and map:IsVisible() then map:Refresh(true) end
end

local function applyGeometry()
	if not F then return end
	local minW, minH, maxW, maxH = bounds()
	if F.SetResizeBounds then F:SetResizeBounds(minW, minH, maxW, maxH)
	elseif F.SetMinResize then F:SetMinResize(minW, minH); F:SetMaxResize(maxW, maxH) end
	local width = min(maxW, max(minW, number(ns.Get("liveMiniMap.width")) or 420))
	local height = min(maxH, max(minH, number(ns.Get("liveMiniMap.height")) or 380))
	F:SetSize(width, height)
	F:ClearAllPoints()
	local pos = ns.Get("liveMiniMap.pos")
	if type(pos) == "table" and number(pos[1]) and number(pos[2]) then
		local x = min(max(0, pos[1]), max(0, UIParent:GetWidth() - width))
		local y = min(UIParent:GetHeight(), max(height, pos[2]))
		F:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x, y)
	else
		F:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
	end
	layout()
end

function Mini.SaveState()
	if not F or saving then return end
	saving = true
	ns.Set("liveMiniMap.width", floor(F:GetWidth() + 0.5))
	ns.Set("liveMiniMap.height", floor(F:GetHeight() + 0.5))
	local x, y = F:GetLeft(), F:GetTop()
	if number(x) and number(y) then ns.Set("liveMiniMap.pos", { floor(x + 0.5), floor(y + 0.5) }) end
	if map and map.GetViewState then ns.Set("liveMiniMap.view", map:GetViewState()) end
	saving = false
end

function Mini.GetLocked() return ns.Get("liveMiniMap.locked") == true end
function Mini.GetAutoZoom() return ns.Get("liveMiniMap.autoZoom") ~= false end
function Mini.SetAutoZoom(on)
	if map then map:SetAutoZoom(on) else ns.Set("liveMiniMap.autoZoom", on and true or false) end
end
function Mini.GetOpacity() return min(1, max(0.25, number(ns.Get("liveMiniMap.opacity")) or 1)) end

local function toolbarIcon(button,index)
 button.Label:Hide()
 local icon=button:CreateTexture(nil,'ARTWORK');icon:SetSize(17,17);icon:SetPoint('CENTER')
 icon:SetTexture('Interface\\AddOns\\Polestar_Planner\\Media\\UI\\map-controls.tga')
 local x,y=index%4,math.floor(index/4);icon:SetTexCoord(x/4,(x+1)/4,y/2,(y+1)/2)
 button.Glyph=icon
end
function Mini.GetHoverMode()
 local mode=ns.Get('liveMiniMap.hoverMode')
 return (mode=='fade' or mode=='collapse') and mode or 'off'
end
local function applyAlpha(alpha,full,idleTerrain)
 -- Terrain is a stack of images, while the glass chrome is a single faint fill.
 -- Give idle terrain an explicit stronger fade; do not also multiply OpenMap's canvas.
 local terrain=idleTerrain and .08 or full and 1 or .72
 if F:GetAlpha()~=alpha then F:SetAlpha(alpha) end
 if map.Canvas:GetAlpha()~=terrain then map.Canvas:SetAlpha(terrain) end
 if map.OpenMap and map.OpenMap.SetOpacity and map.OpenMap.opacity~=1 then map.OpenMap:SetOpacity(1) end
 appliedAlpha,appliedTerrain=alpha,terrain
end
function Mini.Reveal()
 if not F then return end
 collapsed=false;awaySince=nil;F:Show();applyAlpha(1,true)
end
function Mini.UpdateVisibility(now)
 if not F or not ns.Get('liveMiniMap.shown') or not UIParent:IsShown() then return end
 local mode=Mini.GetHoverMode()
 local hover=(F:IsShown() and MouseIsOver and MouseIsOver(F)) or (peekTab and peekTab:IsShown() and MouseIsOver and MouseIsOver(peekTab))
 hover=hover or interacting or map.dragging==true or W.MenuShown(options) or W.MenuShown(map.LayersButton)
 if mode~='collapse' and collapsed then collapsed=false;peekTab:Hide();F:Show() end
 if mode=='collapse' then
  if hover then
   awaySince=nil
   if collapsed then collapsed=false;peekTab:Hide();F:Show() end
  elseif not collapsed then
   awaySince=awaySince or now
   if now-awaySince>=HIDE_DELAY then
    collapsed=true;collapsing=true;F:Hide();collapsing=false;peekTab:Show()
   end
  end
 else awaySince=nil end
 if mode=='off' then applyAlpha(Mini.GetOpacity(),false)
 elseif hover then applyAlpha(1,true)
 else applyAlpha(mode=='fade' and .20 or Mini.GetOpacity(),mode=='fade',mode=='fade') end
 if map.FollowButton.Glyph then
  if map:GetFollow() then map.FollowButton.Glyph:SetVertexColor(.35,.9,1) else map.FollowButton.Glyph:SetVertexColor(.75,.8,.85) end
 end
end
function Mini.SetHoverMode(mode)
 if mode~='off' and mode~='fade' and mode~='collapse' then return end
 ns.Set('liveMiniMap.hoverMode',mode);awaySince=nil
 Mini.UpdateVisibility(GetTime())
end
function Mini.GetPeekTab()return peekTab end

local function applyOptions()
	if not F then return end
	local locked = Mini.GetLocked()
	if locked then F:StopMovingOrSizing() end
	F:SetMovable(not locked)
	F:SetResizable(not locked)
	grip:SetShown(not locked)
	Mini.UpdateVisibility(GetTime())
end

function Mini.SetLocked(locked)
	if F then Mini.SaveState() end
	ns.Set("liveMiniMap.locked", locked and true or false)
	applyOptions()
end
function Mini.SetOpacity(value)
	value = number(value)
	if not value then return end
	ns.Set("liveMiniMap.opacity", min(1, max(0.25, value)))
	applyOptions()
end

function Mini.ShowOptions()
	if not F then return end
	if W.MenuShown(options) then W.HideMenu(); return end
	local items = {
		{ text = "Auto zoom", checked = Mini.GetAutoZoom(), tip = "Show the walking route for 10 seconds, then follow nearby terrain. Flights retain their travel overview. Manual zoom pauses automatic zoom for 5 seconds.",
			onClick = function() Mini.SetAutoZoom(not Mini.GetAutoZoom()) end },
		{ text = "Lock window", checked = Mini.GetLocked(), tip = "Prevent moving and resizing; map pan and zoom remain available.",
			onClick = function() Mini.SetLocked(not Mini.GetLocked()) end },
		{ separator = true },
	}
	items[#items+1] = {text="Auto Track Humanoids overlay",checked=ns.NativeTracking and ns.NativeTracking.Enabled(),
        tip="Status: "..(ns.NativeTracking and ns.NativeTracking.Status() or "Module not loaded").."\n"..(ns.TrackingQuestPins and ns.TrackingQuestPins.Status and ns.TrackingQuestPins.Status() or "").."\nTracking dots and range rings share this map. Zoom is limited to keep the full native radar correctly aligned. Panning stays free; native dots pause near the map edge and resume when the full radar fits. Player recenters. Green: approximately 190 yards, based on the observed player visibility cutoff between the 183 and 193 yard test rings. Visibility can vary; this is a measured guide, not a guarantee. Yellow: 100 yards. Orange: 35 yards. Native radar keeps its maximum map range and its own player arrow. Dots beyond the green guide are not hidden.",
        onClick=function() if ns.NativeTracking then ns.NativeTracking.SetEnabled(not ns.NativeTracking.Enabled()) end end}
	items[#items+1] = {text="Show original minimap",checked=ns.Get('liveMiniMap.showOriginalMinimap')==true,
        tip="Restore the original minimap and its controls. This turns off the PS map tracking overlay until unchecked.",
        onClick=function() if ns.NativeTracking then ns.NativeTracking.SetOriginalShown(ns.Get('liveMiniMap.showOriginalMinimap')~=true) end end}
	items[#items+1] = {text="Addon buttons",checked=ns.NativeTracking and ns.NativeTracking.ButtonsShown(),
        tip="Show addon buttons without the original minimap. Click again to close the tray.",
        onClick=function() if ns.NativeTracking then ns.NativeTracking.ToggleButtons() end end}
	items[#items+1] = {text="GPS voice",checked=ns.GPS and ns.GPS.VoiceEnabled(),
		onClick=function() if ns.GPS then ns.GPS.SetVoiceEnabled(not ns.GPS.VoiceEnabled()) end end}
	items[#items+1] = {text="Party / raid first names", checked=ns.Get("liveMiniMap.partyNames")~=false,
		onClick=function() ns.Set("liveMiniMap.partyNames",ns.Get("liveMiniMap.partyNames")==false); Mini.Refresh(true) end}
	for _,choice in ipairs({{"Gold",1,.94,.55},{"White",1,1,1},{"Cyan",0,1,1},{"Pink",1,.25,.65},{"Green",.25,1,.3}}) do
		local color=choice
		items[#items+1] = {text="Player arrow: "..color[1],onClick=function()
			ns.Set("liveMiniMap.playerColor",{color[2],color[3],color[4]});Mini.Refresh(true)
		end}
	end
	items[#items+1]={separator=true}
	for _,choice in ipairs({{'off','Always visible'},{'fade','Fade until hovered'},{'collapse','Auto-hide after 5 seconds'}})do
	 local mode=choice[1]
	 items[#items+1]={text=choice[2],checked=Mini.GetHoverMode()==mode,onClick=function()Mini.SetHoverMode(mode)end}
	end
	for _, value in ipairs({ 0.25, 0.5, 0.75, 1 }) do
		local opacity = value
		items[#items + 1] = { text = "Map opacity " .. floor(opacity * 100 + 0.5) .. "%", checked = Mini.GetOpacity() == opacity,
			onClick = function() Mini.SetOpacity(opacity) end }
	end
	items[#items + 1] = { separator = true }
	items[#items + 1] = { text = "Open full planner", onClick = function()
		if ns.LiveDashboard and ns.LiveDashboard.Show then ns.LiveDashboard.Show() end
	end }
	W.ShowMenu(options, items, { minWidth = 200, greyGlass = true })
end

function Mini.Refresh(force)
	if not F or not F:IsVisible() then return end
	layout()
	if force and map and map.Refresh then map:Refresh(true) end
end

-- Reuse the map controls in a responsive, evenly spaced shallow toolbar.
local function compactToolbar(close, gps)
	map.Info:Hide()
	map.Background:SetAlpha(.08)
	map.Canvas:SetAlpha(.72)
	map.Viewport:ClearAllPoints()
	map.Viewport:SetAllPoints(map)
	map.Zone:SetParent(map.MarkerLayer)
	map.Zone:ClearAllPoints()
	map.Zone:SetPoint("BOTTOMLEFT", map.Viewport, "BOTTOMLEFT", 7, 7)
	map.Zone:SetText("Polestar map")
	Theme.Font(map.Zone, "small")
	local face=map.Zone:GetFont()
	map.Zone:SetFont(face or STANDARD_TEXT_FONT,10,"OUTLINE")
	W.Uncolor(map.Zone);map.Zone:SetTextColor(.92,.96,1,.72)
	map.Zone:SetShadowColor(0,0,0,.8);map.Zone:SetShadowOffset(0,-1)
	local icons={[options]=5,[gps]=4,[map.LayersButton]=3,[map.ParentButton]=2,[map.PlayerButton]=1,[map.FollowButton]=0}
	for _, control in ipairs({
		{ close, 20, "Close compact map" },
		{ options, 24, "Map options", "Auto zoom, lock, opacity and the full planner." },
		{ gps, 24, "Toggle GPS", "Open or hide destination search. Alt-drag the GPS to move it." },
		{ map.LayersButton, 24, "Map layers", "Toggle objective regions, markers and Questie spawn icons." },
		{ map.ZoomInButton, 20, "Zoom in", "You can also scroll the mouse wheel over the map." },
		{ map.ZoomOutButton, 20, "Zoom out", "At the zone overview, zoom out again to see the parent map." },
		{ map.ParentButton, 24, "Parent map", "Show the continent or world map." },
		{ map.PlayerButton, 24, "Center on player", "Return to your current zone and resume following." },
		{ map.FollowButton, 24, "Follow player", "Toggle automatic map following. Panning pauses it until you click Follow or Player, or enter another zone." },
	}) do
		local button, width = control[1], control[2]
		button:SetParent(header)
		button:ClearAllPoints()
		toolbarButtons[#toolbarButtons+1]=button
		button.psFixedWidth = width
		button:SetSize(width, 22)
		Theme.Font(button.Label, "small")
		ns.Glass.Button(button)
		if icons[button] then toolbarIcon(button,icons[button]) end
		button.psTip, button.psTipLines = control[3], control[4] and { control[4] } or nil
		button:SetScript("OnEnter", W.SimpleTip); button:SetScript("OnLeave", W.HideTip)
	end
end

local function build()
	if F then return end
	F = CreateFrame("Frame", "PolestarPlannerMiniMap", UIParent)
	F:Hide()
	F:SetFrameStrata("MEDIUM")
	F:SetClampedToScreen(true)
	F:EnableMouse(true)
	-- This is a persistent HUD map; Escape closes game menus, not this view.
	header = CreateFrame("Frame", nil, F)
	header:SetPoint("TOPLEFT", F, "TOPLEFT", 8, -2)
	header:SetPoint("TOPRIGHT", F, "TOPRIGHT", -8, -2)
	header:SetHeight(TOP-2)
	header:EnableMouse(true)
	header:RegisterForDrag("LeftButton")
	header:SetScript("OnDragStart", function() if not Mini.GetLocked() then interacting=true;F:StartMoving() end end)
	header:SetScript("OnDragStop", function() interacting=false;F:StopMovingOrSizing(); Mini.SaveState() end)
	header:SetScript("OnEnter", function(self)
		W.Tooltip(self, "ANCHOR_TOP", map.Zone:GetText(), {
			Mini.GetLocked() and "Polestar map · locked. Unlock in Options to move or resize."
				or "Polestar map · drag an empty part of the toolbar to move. Drag the terrain to pan.",
			map.Status:GetText(), map.Hint:GetText(),
		})
	end)
	header:SetScript("OnLeave", W.HideTip)
	ns.Glass.Surface(F)
	local close = W.Button(header, "×", function() Mini.Hide() end, { ghost = true, width = 20, height = 22 })
	options = W.Button(header, "...", Mini.ShowOptions, { ghost = true, width = 22, height = 22 })
	map = ns.LiveMap.Create(F, { compact = true, autoZoom = Mini.GetAutoZoom(),
		onAutoZoomChanged = function(on) ns.Set("liveMiniMap.autoZoom", on) end })
	local gps = W.Button(header, "GPS", function() if ns.GPS then ns.GPS.Toggle() end end, { ghost = true, width = 36, height = 22 })
	F.GPSButton = gps
	compactToolbar(close, gps)
	grip = CreateFrame("Button", nil, F)
	grip:SetSize(16, 16)
	grip:SetPoint("BOTTOMRIGHT", F, "BOTTOMRIGHT", 0, 0)
	grip:SetFrameLevel(F:GetFrameLevel() + 10)
	grip.Icon = W.Tex(grip, "OVERLAY", "resize", "textDim")
	grip.Icon:SetSize(11, 11)
	grip.Icon:SetPoint("BOTTOMRIGHT", grip, "BOTTOMRIGHT", -2, 2)
	grip.psTip = "Resize compact map"
	grip:SetScript("OnEnter", W.SimpleTip); grip:SetScript("OnLeave", W.HideTip)
	grip:SetScript("OnMouseDown", function(_, button)
		if button == "LeftButton" and not Mini.GetLocked() then interacting=true;F:StartSizing("BOTTOMRIGHT") end
	end)
	grip:SetScript("OnMouseUp", function()
		interacting=false;F:StopMovingOrSizing(); Mini.SaveState(); applyGeometry(); Mini.Refresh(true)
	end)
	F.Map, F.Title, F.Header, F.Grip = map, map.Zone, header, grip
	F.OptionsButton, F.CloseButton = options, close
	F:SetScript("OnSizeChanged", function() layout() end)
	F:SetScript("OnShow", function()
		map:Show()
		Mini.Refresh(true)
	end)
	F:SetScript("OnHide", function()
		F:StopMovingOrSizing()
		Mini.SaveState()
		map:Hide()
		if W.MenuShown(options) then W.HideMenu() end
		-- Alt+Z hides UIParent and invokes OnHide on visible descendants,
		-- while their own IsShown flag stays true. Preserve the user's HUD
		-- preference in that case so a later reload still restores the map.
		if not collapsing and not F:IsShown() then ns.Set("liveMiniMap.shown", false);if peekTab then peekTab:Hide()end end
	end)
	peekTab=CreateFrame('Button','PolestarMapPeekTab',UIParent);peekTab:SetSize(36,36);peekTab:SetFrameStrata('MEDIUM')
	peekTab:SetPoint('TOPRIGHT',F,'TOPRIGHT',0,0);peekTab:SetFrameLevel(F:GetFrameLevel()+30);ns.Glass.Surface(peekTab)
	peekTab.Label=peekTab:CreateFontString(nil,'OVERLAY','GameFontHighlightSmall');toolbarIcon(peekTab,3)
	peekTab:RegisterForClicks('LeftButtonUp','RightButtonUp')
	peekTab.psTip='Show map · right-click for Settings'
	peekTab:SetScript('OnEnter',function()Mini.Reveal();W.SimpleTip(peekTab)end)
	peekTab:SetScript('OnLeave',function()W.HideTip(peekTab);if not collapsed then peekTab:Hide() end end)
	peekTab:SetScript('OnClick',function(_,button)
	 Mini.Reveal();peekTab:Hide();W.HideTip(peekTab)
	 if button=='RightButton' then Mini.ShowOptions() end
	end);peekTab:Hide()
	local driver=CreateFrame('Frame');local elapsed=0
	driver:SetScript('OnUpdate',function(_,dt)elapsed=elapsed+dt;if elapsed>=.1 then elapsed=0;Mini.UpdateVisibility(GetTime())end end)
	applyGeometry()
	applyOptions()
	if map.ApplyViewState then map:ApplyViewState(ns.Get("liveMiniMap.view")) end
end

function Mini.GetFrame() return F end
function Mini.Show()
	build()
	collapsed=false;awaySince=nil;peekTab:Hide()
	ns.Set("liveMiniMap.shown", true)
	applyGeometry()
	applyOptions()
	F:Show()
	Mini.Refresh(true)
end
function Mini.Hide() collapsed=false;if peekTab then peekTab:Hide()end;if F then F:Hide() else ns.Set("liveMiniMap.shown", false) end end
function Mini.Toggle() if F and F:IsShown() then Mini.Hide() else Mini.Show() end end

ns.RegisterCommand("minimap", Mini.Toggle, "Toggle the compact live planner map")
ns.On("SETTING_CHANGED", function(path)
	if path == "liveMiniMap.locked" or path == "liveMiniMap.opacity" or path == "liveMiniMap.hoverMode" then applyOptions()
	end
end)
if ns.RegisterEvent then
	ns.RegisterEvent("PLAYER_LOGOUT", Mini.SaveState)
	for _, event in ipairs({ "DISPLAY_SIZE_CHANGED", "UI_SCALE_CHANGED" }) do
		ns.RegisterEvent(event, function() if F then applyGeometry(); if F:IsShown() then Mini.Refresh(true) end end end)
	end
end
ns.OnLogin(function() if ns.Get("liveMiniMap.shown") then Mini.Show() end end)
