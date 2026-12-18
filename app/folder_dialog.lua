local M={}
if package.config:sub(1,1)~=string.char(92) then
 local function quote(s) return "'"..tostring(s or ""):gsub("'","'\\''").."'" end
 local function execute_dialog(command)
  local pipe,err=io.popen(command.." 2>/dev/null","r")
  if not pipe then return nil,err end
  local output=pipe:read("*a") or ""
  local ok,why,code=pipe:close()
  output=output:gsub("[\r\n]+$","")
  if output~="" then return output end
  if code==127 then return nil,"Required native folder picker utility was not found." end
  return nil
 end
 function M.choose(initial_directory)
  local initial=initial_directory and initial_directory~="" and initial_directory or "."
  if jit and jit.os=="OSX" then
   local script='set pickedFolder to choose folder with prompt "Choose games directory" default location POSIX file "'..initial:gsub('"','\\"')..'"'..string.char(10)..'POSIX path of pickedFolder'
   return execute_dialog("osascript -e "..quote(script))
  end
  local command="if command -v zenity >/dev/null 2>&1; then zenity --file-selection --directory --title='Choose games directory' --filename="..
   quote(initial:gsub("/+$","").."/").."; elif command -v kdialog >/dev/null 2>&1; then kdialog --getexistingdirectory "..
   quote(initial).." --title 'Choose games directory'; else exit 127; fi"
  return execute_dialog(command)
 end
 return M
end
local ffi=require("ffi")

ffi.cdef[[
typedef unsigned short WCHAR; typedef long HRESULT;
typedef struct {
 void *hwndOwner; void *pidlRoot; WCHAR *displayName; const WCHAR *title;
 unsigned int flags; void *callback; long lParam; int image;
} BROWSEINFOW;
HRESULT __stdcall CoInitializeEx(void*,unsigned long);
void __stdcall CoUninitialize(void);
void *__stdcall SHBrowseForFolderW(BROWSEINFOW*);
int __stdcall SHGetPathFromIDListW(void*,WCHAR*);
void __stdcall CoTaskMemFree(void*);
int __stdcall WideCharToMultiByte(unsigned int,unsigned long,const WCHAR*,int,char*,int,const char*,int*);
]]
local shell=ffi.load("shell32"); local ole=ffi.load("ole32"); local kernel=ffi.load("kernel32")
local M={}
function M.choose()
 local initialized=ole.CoInitializeEx(nil,2)
 local should_uninit=initialized>=0
 local display=ffi.new("WCHAR[260]")
 local info=ffi.new("BROWSEINFOW")
 info.displayName=display
 info.title=ffi.cast("const WCHAR*",nil)
 info.flags=0x1+0x40 -- BIF_RETURNONLYFSDIRS | BIF_NEWDIALOGSTYLE
 local pidl=shell.SHBrowseForFolderW(info)
 local path
 if pidl~=nil then
  local wide=ffi.new("WCHAR[260]")
  if shell.SHGetPathFromIDListW(pidl,wide)~=0 then
   local bytes=ffi.new("char[1040]")
   local count=kernel.WideCharToMultiByte(65001,0,wide,-1,bytes,1040,nil,nil)
   if count>0 then path=ffi.string(bytes) end
  end
  ole.CoTaskMemFree(pidl)
 end
 if should_uninit then ole.CoUninitialize() end
 return path
end
return M
