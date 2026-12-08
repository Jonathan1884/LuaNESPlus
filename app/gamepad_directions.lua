-- Convert a 2D stick vector into cardinal/diagonal digital directions.
-- Within 25 degrees of a cardinal axis, suppress the perpendicular direction.
local M={}
local TAN_25=0.4663076581549986
function M.snap(x,y,deadzone)
 x=tonumber(x) or 0
 y=tonumber(y) or 0
 deadzone=tonumber(deadzone) or 0.35
 if x*x+y*y<=deadzone*deadzone then return 0,0 end
 local ax,ay=math.abs(x),math.abs(y)
 if ay<=ax*TAN_25 then
  return x<0 and -1 or 1,0
 elseif ax<=ay*TAN_25 then
  return 0,y<0 and -1 or 1
 end
 return x<0 and -1 or 1,y<0 and -1 or 1
end
return M
