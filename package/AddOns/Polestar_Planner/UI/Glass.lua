-- Shared lightweight glass surfaces for the GPS and compact map. GPL-3.0-only.
local _, ns = ...
local Glass = {}; ns.Glass = Glass
function Glass.Surface(parent, layer, alpha, texture)
 local edges={0,16/128,112/128,1}
 local parts={}
 for y=1,3 do for x=1,3 do
  local t=parent:CreateTexture(nil,layer or 'BACKGROUND',nil,-5)
  t:SetTexture(texture or 'Interface\\AddOns\\Polestar_Planner\\Media\\UI\\frost-glass.tga')
  t:SetTexCoord(edges[x],edges[x+1],edges[y],edges[y+1])
  t:SetAlpha(alpha or 1)
  local h=x==3 and 'RIGHT' or 'LEFT';local v=y==3 and 'BOTTOM' or 'TOP'
  local ox=x==2 and 16 or 0;local oy=y==2 and -16 or 0
  t:SetPoint(v..h,parent,v..h,ox,oy)
  if x==2 then t:SetPoint(v..'RIGHT',parent,v..'RIGHT',-16,oy) else t:SetWidth(16) end
  if y==2 then
   t:SetPoint('BOTTOM'..h,parent,'BOTTOM'..h,ox,16)
   if x==2 then t:SetPoint('BOTTOMRIGHT',parent,'BOTTOMRIGHT',-16,16) end
  else t:SetHeight(16) end
  parts[#parts+1]=t
 end end
 return parts
end
function Glass.Button(button)
 -- The native panel skin honors psBare on every repaint, unlike its button skin.
 button.psBare=true;ns.Theme.Skin(button,'panel')
 if button.Label then
  button.Label:SetTextColor(.91,.95,1)
  button.Label:SetShadowColor(0,0,0,.65);button.Label:SetShadowOffset(0,-1)
 end
end

-- Popup menus need stronger contrast than the transparent map/GPS surfaces.
function Glass.Menu(frame, enabled)
 frame.psGreyMenu=enabled and true or false
 frame.psBare=frame.psGreyMenu
 ns.Theme.Repaint(frame)
 if enabled and type(frame.psMenuGlass)~='table' then
  frame.psMenuGlass=Glass.Surface(frame,'BACKGROUND',1,'Interface\\AddOns\\Polestar_Planner\\Media\\UI\\menu-glass.tga')
 end
 if type(frame.psMenuGlass)=='table' then for _,part in ipairs(frame.psMenuGlass)do part:SetShown(frame.psGreyMenu)end end
end
