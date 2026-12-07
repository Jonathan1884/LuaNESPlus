-- Normalization helpers for SDL's signed 16-bit gamepad axis API.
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
return M
