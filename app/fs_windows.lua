-- Win32 directory adapter used by the ROM library scanner (LuaJIT x86).
local ffi=require("ffi")
local Formats=require("app.rom_formats")
ffi.cdef[[
typedef void *HANDLE; typedef unsigned long DWORD; typedef int BOOL; typedef char CHAR;
typedef struct { DWORD low,high; } FILETIME;
DWORD __stdcall GetFileAttributesA(const char*);
typedef struct {
 DWORD attributes; FILETIME creation,access,write;
 DWORD size_high,size_low,reserved0,reserved1;
 CHAR filename[260]; CHAR alternate[14];
} WIN32_FIND_DATAA;
HANDLE __stdcall FindFirstFileA(const char*,WIN32_FIND_DATAA*);
BOOL __stdcall FindNextFileA(HANDLE,WIN32_FIND_DATAA*);
BOOL __stdcall FindClose(HANDLE);
]]
local k=ffi.load("kernel32")
local M={}
function M.list(path)
 local pattern=path:gsub("[/\\\\]+$","").."\\\\*"
 local data=ffi.new("WIN32_FIND_DATAA[1]")
 local handle=k.FindFirstFileA(pattern,data)
 if handle==ffi.cast("HANDLE",-1) then return {} end
 local out={}
 repeat
  local name=ffi.string(data[0].filename)
  if name~="." and name~=".." then out[#out+1]=name end
 until k.FindNextFileA(handle,data)==0
 k.FindClose(handle)
 return out
end
function M.is_directory(path)
 local attributes=k.GetFileAttributesA(path)
 if attributes==0xFFFFFFFF then return false end
 return require("bit").band(tonumber(attributes),0x10)~=0
end
function M.scan(root,archive_reader) return require("app.rom_catalog").scan(root,M,archive_reader) end
return M
