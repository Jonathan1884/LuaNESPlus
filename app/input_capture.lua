-- Deterministic analog-axis capture for controller setup.
local M={}
function M.choose(previous,current,threshold)
 previous=previous or {}; current=current or {}; threshold=tonumber(threshold) or 0.90
 local names={}
 for name in pairs(current) do names[#names+1]=name end
 table.sort(names)
 for _,name in ipairs(names) do
  local value=tonumber(current[name]) or 0
  local old=tonumber(previous[name]) or 0
  if value>threshold and old<=threshold then return "Axis:"..name.."+" end
  if value< -threshold and old>=-threshold then return "Axis:"..name.."-" end
 end
 return nil
end
return M
