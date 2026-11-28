-- Thin distance rings in viewport pixels; no scaled bitmap strokes.
local _, ns = ...
local R = {}; ns.TrackingRings = R
local abs, min, max = math.abs, math.min, math.max
local TAU, THICKNESS, INSET = math.pi * 2, 1, 1
local ARC_LENGTH, MIN_SEGMENTS, MAX_SEGMENTS = 5.5, 12, 256
local caches = setmetatable({}, {__mode='k'})
local circles = {}
-- Short one-pixel line quads can disappear in the native renderer. Keep
-- each circle chord several UI pixels long, including small local range rings.
local function circle(radius)
 local count=min(MAX_SEGMENTS,max(MIN_SEGMENTS,math.ceil(TAU*radius/ARC_LENGTH)))
 local points=circles[count]
 if not points then
  points={}
  for i=0,count do points[i*2+1]=math.cos(TAU*i/count);points[i*2+2]=math.sin(TAU*i/count) end
  circles[count]=points
 end
 return points,count
end
local styles={
 -- Observed player disappearance near 183–193 yards in the 10-yard test.
 -- This guide never changes native map scale or masks dots beyond it.
 {yards=190,color={.25,1,.4,.85},text='~190 yd'},
 {yards=100,color={1,.88,.15,.85},text='100 yd'},
 {yards=35,color={1,.45,.08,1},text='35 yd'},
}
local function number(v) return type(v)=='number' and v==v and abs(v)<1e10 end

local function clipEdge(p,q,lo,hi)
 if p==0 then if q<0 then return end;return lo,hi end
 local t=q/p
 if p<0 then if t>hi then return end;return max(lo,t),hi end
 if t<lo then return end;return lo,min(hi,t)
end

-- Liang-Barsky clipping in y-down viewport coordinates. Inset includes the
-- half-width of the stroke, so even native frame clipping is not relied on.
function R.ClipSegment(x1,y1,x2,y2,w,h)
 if not(number(x1) and number(y1) and number(x2) and number(y2) and number(w) and number(h)) or w<=2*INSET or h<=2*INSET then return end
 local dx,dy=x2-x1,y2-y1
 local lo,hi=clipEdge(-dx,x1-INSET,0,1);if not lo then return end
 lo,hi=clipEdge(dx,w-INSET-x1,lo,hi);if not lo then return end
 lo,hi=clipEdge(-dy,y1-INSET,lo,hi);if not lo then return end
 lo,hi=clipEdge(dy,h-INSET-y1,lo,hi);if not lo or hi<=lo then return end
 return x1+lo*dx,y1+lo*dy,x1+hi*dx,y1+hi*dy
end

function R.Hide(layer)
 local cache=caches[layer];if not cache then return end
 for _,ring in ipairs(cache.rings) do
  for _,line in ipairs(ring.lines) do line:Hide() end
  ring.label:Hide();ring.count=0
 end
end

local function label(ring,layer,text,x,y,w,h)
 local font=ring.label;font:SetText(text)
 local tw,th=font:GetStringWidth(),font:GetStringHeight()
 if not number(tw) then tw=75 end;if not number(th) then th=12 end
 if x-tw/2<INSET or x+tw/2>w-INSET or y-th/2<INSET or y+th/2>h-INSET then font:Hide();return end
 font:ClearAllPoints();font:SetPoint('CENTER',layer,'TOPLEFT',x,-y);font:Show()
end

function R.Draw(layer,x,y,width,height,viewWidth,viewHeight,radiusYards)
 if not layer or type(layer.CreateLine)~='function' or not(number(x) and number(y) and number(width) and number(height)
  and number(viewWidth) and number(viewHeight) and number(radiusYards)) or width<=0 or height<=0 or radiusYards<=0 then
  if layer then R.Hide(layer) end;return false
 end
 local cache=caches[layer]
 if not cache then
  cache={rings={}};caches[layer]=cache
  for i,style in ipairs(styles) do
   local ring={lines={},count=0};cache.rings[i]=ring
   ring.label=layer:CreateFontString(nil,'OVERLAY','GameFontNormalSmall')
   ring.label:SetTextColor(1,1,1,.95);ring.label:SetShadowColor(0,0,0,1);ring.label:SetShadowOffset(1,-1)
  end
 end
 for index,style in ipairs(styles) do
  local ring=cache.rings[index]
  local fraction=(style.yards or radiusYards)/radiusYards
  local rx,ry=width*.5*fraction,height*.5*fraction
  local radius=max(rx,ry)
  local points,count=circle(radius)
  local shown=0
  for i=0,count-1 do
   local j=i*2+1
   local ax,ay,bx,by=R.ClipSegment(x+rx*points[j],y+ry*points[j+1],x+rx*points[j+2],y+ry*points[j+3],viewWidth,viewHeight)
   if ax and abs(ax-bx)+abs(ay-by)>.001 then
    shown=shown+1;local line=ring.lines[shown]
    if not line then
     line=layer:CreateLine(nil,'ARTWORK');ring.lines[shown]=line
     line:SetColorTexture(1,1,1,1);line:SetThickness(THICKNESS);line:SetVertexColor(unpack(style.color))
    end
    line:SetStartPoint('TOPLEFT',layer,ax,-ay);line:SetEndPoint('TOPLEFT',layer,bx,-by);line:Show()
   end
  end
  for i=shown+1,#ring.lines do ring.lines[i]:Hide() end
  ring.count=shown
  if index==1 then label(ring,layer,style.text,x,y+ry+10,viewWidth,viewHeight)
  elseif index==2 then
   -- Offset by half the actual label width so its left edge is beside the ring.
   ring.label:SetText(style.text);local tw=ring.label:GetStringWidth();if not number(tw) then tw=50 end
   label(ring,layer,style.text,x+rx+5+tw/2,y,viewWidth,viewHeight)
  else label(ring,layer,style.text,x,y-ry-10,viewWidth,viewHeight) end
 end
 return cache
end
