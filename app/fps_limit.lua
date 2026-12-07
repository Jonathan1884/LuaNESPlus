-- Frame pacing policy. This controls how frequently the main loop advances
-- and presents an emulated frame; it does not alter the NES CPU clock constants.
local M={}
function M.frame_rate(core,prefs)
 prefs=prefs or {}
 local rate=core and core.nes and core.nes.timing and core.nes.timing.frame_rate_hz
 if type(rate)~="number" or rate<=0 then rate=60 end
 if prefs.fps_limit_auto~=false then return rate end
 local limit=tonumber(prefs.fps_limit)
 if limit and limit>0 then return limit end
 return nil
end
return M
