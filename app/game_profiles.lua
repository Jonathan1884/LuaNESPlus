-- Per-ROM title, banner and timing-region overrides stored in AppData.
local Paths=require("app.paths")
local Settings=require("app.settings")
local M={}
local function enc(v)
 return tostring(v or ""):gsub("%%","%%25"):gsub("\r","%%0D"):gsub("\n","%%0A"):gsub("=","%%3D")
end
local function dec(v)
 return (v or ""):gsub("%%(%x%x)",function(h) return string.char(tonumber(h,16)) end)
end
local function key_for(game)
 if game.crc32 and game.crc32:match("^%x%x%x%x%x%x%x%x$") then return game.crc32:upper() end
 local h=2166136261
 local value=tostring(game.path or game.title or "")
 for i=1,#value do h=(h*16777619+value:byte(i))%4294967296 end
 return string.format("%08X",h)
end
M.key_for=key_for
local function profile_path(game)
 local root,err=Paths.get_app_data_dir()
 if not root then return nil,err end
 local root_ok,root_error=Paths.ensure_directory(root)
 if not root_ok then return nil,root_error end
 local directory=root.."\\games"
 local ok,why=Paths.ensure_directory(directory)
 if not ok then return nil,why end
 return directory.."\\"..key_for(game)..".ini"
end
function M.load(game)
 local path=profile_path(game)
 if not path then return {} end
 local data=Settings.read_text(path)
 local p={}
 if not data then return p end
 for line in data:gmatch("[^\r\n]+") do
  local k,v=line:match("^([%w_]+)=(.*)$")
  if k=="title_mode" then p.title_mode=v
  elseif k=="title" then p.title=dec(v)
  elseif k=="banner" then p.banner=v
  elseif k=="custom_banner" then p.custom_banner=dec(v)
  elseif k=="region" then p.region=v end
 end
 if p.title_mode~="manual" then p.title_mode="auto" end
 if p.banner~="custom" and p.banner~="auto" and not (p.banner and p.banner:match("^[%w_-]+%.png$")) then p.banner="auto" end
 if p.region~="NTSC" and p.region~="PAL" and p.region~="Dendy" then p.region="Auto" end
 return p
end
function M.save(game,p)
 local path,err=profile_path(game)
 if not path then return nil,err end
 local data=table.concat({
  "version=1","title_mode="..(p.title_mode=="manual" and "manual" or "auto"),
  "title="..enc(p.title),"banner="..(p.banner or "auto"),
  "custom_banner="..enc(p.custom_banner),"region="..(p.region or "Auto")
 },"\n").."\n"
 return Settings.write_text_atomic(path,data)
end
function M.automatic_banner(game)
 local title=(game.auto_title or game.title or ""):lower()
 if title:find("zelda",1,true) then return "zeldanes.png" end
 if title:find("mario",1,true) and title:find("3",1,true) then return "mario3.png" end
 if title:find("mario",1,true) then return "mario.png" end
 return "nes.png"
end
function M.apply(game,p)
 p=p or M.load(game)
 game.profile=p
 game.profile_key=key_for(game)
 if p.title_mode=="manual" and p.title and p.title~="" then game.title=p.title
 else game.title=game.auto_title or game.title end
 if p.banner=="custom" and p.custom_banner then game.banner_path=p.custom_banner
 elseif p.banner and p.banner~="auto" then game.banner_path="assets/banners/"..p.banner
 else game.banner_path="assets/banners/"..M.automatic_banner(game) end
 game.region_override=p.region and p.region~="Auto" and p.region or nil
 return game
end
return M
