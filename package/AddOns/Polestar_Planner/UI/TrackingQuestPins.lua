-- Keep Planner quest pins when the native minimap is borrowed as a radar.
-- Questie frames can be recycled/reparented; native engine quest POIs are a
-- separate tracking filter and cannot be removed by sweeping Lua children.
local _, ns = ...
local Q = {}; ns.TrackingQuestPins = Q
local state, changing
local status="Quest pins: inactive"
local hookedFrames = setmetatable({}, { __mode = "k" })
local hookedLibraries = setmetatable({}, { __mode = "k" })
local function readable(v) return not (issecretvalue and issecretvalue(v)) end
local function safe(fn, ...)
 if type(fn) ~= "function" then return nil end
 local ok,a,b = pcall(fn,...); if ok then return a,b end
end
local function modules()
 local loader = QuestieLoader
 return type(loader)=="table" and type(loader._modules)=="table" and loader._modules
end
function Q.IsQuestiePin(frame)
 return frame and readable(frame.miniMapIcon) and frame.miniMapIcon == true
end
local suppress
local function watch(frame)
 if hookedFrames[frame] or type(hooksecurefunc)~="function" then return end
 local alphaOK=pcall(hooksecurefunc,frame,"SetAlpha",function(_,alpha)
  if state and not changing then
   local e=state.frames[frame]
   if e and readable(alpha) and type(alpha)=="number" then e.alpha=alpha end
   suppress(frame)
  end
 end)
 local parentOK=pcall(hooksecurefunc,frame,"SetParent",function()
  if state and not changing then suppress(frame) end
 end)
 if alphaOK and parentOK then hookedFrames[frame]=true end
end
suppress = function(frame)
 local s=state
 if not s or changing or not frame or type(frame.GetAlpha)~="function" or type(frame.SetAlpha)~="function" then return end
 if safe(frame.IsProtected,frame) then return end
 local e=s.frames[frame]
 if not Q.IsQuestiePin(frame) then
  if e then
   s.frames[frame]=nil
   changing=true;frame:SetAlpha(e.alpha);changing=nil
  end
  return
 end
 local alpha=safe(frame.GetAlpha,frame)
 if not readable(alpha) or type(alpha)~="number" then return end
 watch(frame)
 if not e then e={alpha=alpha};s.frames[frame]=e end
 if alpha~=0 then changing=true;frame:SetAlpha(0);changing=nil end
end
local function questiePins()
 local mods=modules();local hbd=mods and mods.HBDPins
 if type(hbd)~="table" then return end
 if not hookedLibraries[hbd] and type(hbd.AddMinimapIconWorld)=="function" and type(hooksecurefunc)=="function" then
  local ok=pcall(hooksecurefunc,hbd,"AddMinimapIconWorld",function(_,_,frame) if state then suppress(frame) end end)
  if ok then
   hookedLibraries[hbd]=true
   for frame in pairs(hbd.minimapPins or {}) do suppress(frame) end
  end
 end
 for frame in pairs(hbd.activeMinimapPins or hbd.minimapPins or {}) do suppress(frame) end
 -- A pooled icon may stop being a minimap pin without a SetParent call.
 for frame in pairs(state.frames) do if not Q.IsQuestiePin(frame) then suppress(frame) end end
end
local function questFilterRows()
 local api=C_Minimap
 local enums=Enum and Enum.MinimapTrackingFilter
 local wanted=enums and enums.QuestPOIs
 if not (api and wanted and type(api.GetTrackingFilter)=="function" and type(api.GetTrackingInfo)=="function" and type(api.SetTracking)=="function") then
  status="Quest pins: tracking API unavailable";return
 end
 local n=safe(api.GetNumTrackingTypes)
 if not readable(n) or type(n)~="number" or n<0 or n>128 then status="Quest pins: tracking list unavailable";return end
 local rows={}
 for i=1,n do
  local filter=safe(api.GetTrackingFilter,i)
  local info=safe(api.GetTrackingInfo,i)
  -- The exact filter ID identifies engine quest POIs. A zero spell ID is
  -- also an empty value; only a real spell ID excludes a row. Do not require
  -- both optional spell fields to be omitted by this client build.
  if readable(filter) and type(filter)=="table" and readable(filter.filterID) and filter.filterID==wanted
   and readable(filter.spellID) and (filter.spellID==nil or filter.spellID==0) and readable(info) and type(info)=="table"
   and readable(info.spellID) and (info.spellID==nil or info.spellID==0) and readable(info.active) and type(info.active)=="boolean" then
   rows[#rows+1]={index=i,id=wanted,active=info.active}
  end
 end
 return rows,api
end
local function filterEnginePins()
 local rows,api=questFilterRows()
 if not rows then return end
 local on,off,unknown=0,0,0
 for _,row in ipairs(rows) do
  if state.filters[row.id]==nil then state.filters[row.id]=row.active
  elseif row.active then
   -- A newly enabled filter while suppression is active is an observable
   -- external preference change. Keep it enabled when the radar releases it.
   state.filters[row.id]=true
  end
  if row.active then pcall(api.SetTracking,row.index,false) end
  -- Read back the exact row: an API call returning without an error does not
  -- establish that the client accepted the change. This is transient status
  -- for the existing tracking tooltip, not a saved diagnostic or quest log.
  local info=safe(api.GetTrackingInfo,row.index)
  if readable(info) and type(info)=="table" and readable(info.active) and type(info.active)=="boolean" then
   if info.active then on=on+1 else off=off+1 end
  else unknown=unknown+1 end
 end
 if #rows==0 then status="Quest pins: no readable QuestPOIs filter"
 else status=string.format("Quest pins: %d matched; readback %d off, %d on%s",#rows,off,on,unknown>0 and (", "..unknown.." unreadable") or "") end
end
function Q.SetActive(active)
 if not active then return Q.Restore() end
 if not state then state={frames={},filters={}} end
 questiePins();filterEnginePins()
end
function Q.Restore()
 local s=state
 if not s then return end
 -- Stop hooks before restoring the latest alpha requested by Questie. Parent
 -- and visibility ownership stay with NativeTracking and Questie respectively.
 state=nil
 for frame,e in pairs(s.frames) do safe(frame.SetAlpha,frame,e.alpha) end
 local rows,api=questFilterRows()
 for _,row in ipairs(rows or {}) do
  local prior=s.filters[row.id]
  if prior~=nil and row.active~=prior then pcall(api.SetTracking,row.index,prior) end
 end
 status="Quest pins: inactive"
end
function Q.Active() return state~=nil end
function Q.Status() return status end
-- Tracking preferences are restored before normal logout/reload saves them.
-- No Questie profile or raw client CVar is written by this module.
local events=CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGOUT")
events:SetScript("OnEvent",function() Q.Restore() end)
