-- Per-user settings paths for Windows, macOS and Linux.
local M={}
local is_windows=package.config:sub(1,1)==string.char(92)
local is_macos=jit and jit.os=="OSX"
if is_windows then
 local ffi=require("ffi")
 ffi.cdef[[
 int __stdcall CreateDirectoryW(const unsigned short*,void*);
 unsigned long __stdcall GetFileAttributesW(const unsigned short*);
 unsigned long __stdcall GetEnvironmentVariableW(const unsigned short*,unsigned short*,unsigned long);
 int __stdcall MultiByteToWideChar(unsigned int,unsigned long,const char*,int,unsigned short*,int);
 int __stdcall WideCharToMultiByte(unsigned int,unsigned long,const unsigned short*,int,char*,int,const char*,int*);
 ]]
 local k=ffi.load("kernel32")
 local function to_wide(value)
  local n=k.MultiByteToWideChar(65001,0,value,-1,nil,0)
  if n<=0 then return nil end
  local out=ffi.new("unsigned short[?]",n)
  if k.MultiByteToWideChar(65001,0,value,-1,out,n)<=0 then return nil end
  return out
 end
 local function to_utf8(value)
  local n=k.WideCharToMultiByte(65001,0,value,-1,nil,0,nil,nil)
  if n<=0 then return nil end
  local out=ffi.new("char[?]",n)
  if k.WideCharToMultiByte(65001,0,value,-1,out,n,nil,nil)<=0 then return nil end
  return ffi.string(out)
 end
 function M.get_app_data_dir()
  local name=to_wide("APPDATA")
  if not name then return nil,"Could not encode APPDATA environment variable" end
  local needed=k.GetEnvironmentVariableW(name,nil,0)
  if needed==0 then return nil,"APPDATA is not set" end
  local value=ffi.new("unsigned short[?]",needed)
  if k.GetEnvironmentVariableW(name,value,needed)==0 then return nil,"Could not read APPDATA" end
  local root=to_utf8(value)
  if not root then return nil,"Could not convert APPDATA to UTF-8" end
  return root.."\\LuaNESPlus"
 end
 function M.ensure_directory(path)
  local wide=to_wide(path)
  if not wide then return nil,"Could not convert AppData path to UTF-16" end
  if k.CreateDirectoryW(wide,nil)~=0 then return true end
  local attributes=k.GetFileAttributesW(wide)
  if attributes~=0xFFFFFFFF and require("bit").band(tonumber(attributes),0x10)~=0 then return true end
  return nil,"Could not create or access the AppData directory"
 end
else
 local ffi=require("ffi")
 ffi.cdef[[
 typedef struct LNP_DIR LNP_DIR;
 LNP_DIR *opendir(const char *);
 int closedir(LNP_DIR *);
 int mkdir(const char *, unsigned int);
 ]]
 local c=ffi.C
 function M.get_app_data_dir()
  if is_macos then
   local home=os.getenv("HOME")
   if not home or home=="" then return nil,"HOME is not set" end
   return home.."/Library/Application Support/LuaNESPlus"
  end
  local root=os.getenv("XDG_CONFIG_HOME")
  if not root or root=="" then
   local home=os.getenv("HOME")
   if not home or home=="" then return nil,"Neither XDG_CONFIG_HOME nor HOME is set" end
   root=home.."/.config"
  end
  return root.."/LuaNESPlus"
 end
 function M.ensure_directory(path)
  local current=path:sub(1,1)=="/" and "/" or ""
  for part in path:gmatch("[^/]+") do
   current=(current=="" or current=="/") and (current..part) or (current.."/"..part)
   if c.mkdir(current,448)~=0 then
    local dir=c.opendir(current)
    if dir==nil then return nil,"Could not create or access settings directory: "..current end
    c.closedir(dir)
   end
  end
  return true
 end
end
function M.get_settings_path()
 local directory,err=M.get_app_data_dir()
 if not directory then return nil,err end
 local ok,create_err=M.ensure_directory(directory)
 if not ok then return nil,create_err end
 return directory..(is_windows and "\\settings.ini" or "/settings.ini")
end
return M
