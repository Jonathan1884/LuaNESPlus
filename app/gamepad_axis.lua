-- Normalization and directional helpers for gamepad axes.
local M={}
function M.stick(raw)
 raw=tonumber(raw) or 0
 if raw<0 then return math.max(-1,raw/32768) end
 return math.min(1,raw/32767)
end
function M.trigger(raw)
 raw=tonumber(raw) or 0
 -- SDL documents gamepad trigger axes as 0..32767. Some controller mappings
 -- can report a negative idle value; treat that as released, never pressed.
 return math.max(0,math.min(1,raw/32767))
end

-- Convert a two-axis stick vector into eight-way digital directions.
-- Cardinal directions own a 25-degree cone on either side. The remaining
-- sectors activate both adjacent directions, producing intentional diagonals.
-- The per-axis deadzone matches the previous virtual-button threshold.
function M.directions(x,y,deadzone)
 x=tonumber(x) or 0
 y=tonumber(y) or 0
 deadzone=tonumber(deadzone) or 0.35
 if math.max(math.abs(x),math.abs(y))<=deadzone then return 0,0 end
 local angle=math.deg(math.atan2(y,x))
 local dx,dy=0,0
 if angle>=-25 and angle<=25 then
  dx=1
 elseif angle>25 and angle<65 then
  dx,dy=1,1
 elseif angle>=65 and angle<=115 then
  dy=1
 elseif angle>115 and angle<155 then
  dx,dy=-1,1
 elseif angle>=155 or angle<=-155 then
  dx=-1
 elseif angle>-155 and angle< -115 then
  dx,dy=-1,-1
 elseif angle>=-115 and angle<=-65 then
  dy=-1
 else
  dx,dy=1,-1
 end
 return dx,dy
end
return M
