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
  if code==127 then return nil,"Required native file picker utility was not found." end
  return nil,"cancelled"
 end
 function M.choose(initial_directory,title_text,filter_label,filter_patterns,default_ext)
  local initial=(initial_directory and initial_directory~="") and (initial_directory:gsub("/+$","").."/") or nil
  if jit and jit.os=="OSX" then
   local script='set pickedFile to choose file with prompt "'..tostring(title_text or "Open NES cartridge"):gsub('"','\\"')..'"'
   if initial then script=script..' default location POSIX file "'..initial:gsub('"','\\"')..'"' end
   script=script..string.char(10)..'POSIX path of pickedFile'
   return execute_dialog("osascript -e "..quote(script))
  end
  local filters=filter_patterns or "*.nes *.fds *.nez *.unf *.unif"
  local command="if command -v zenity >/dev/null 2>&1; then zenity --file-selection --title="..quote(title_text or "Open NES cartridge")..
   (initial and " --filename="..quote(initial) or "").." --file-filter="..quote((filter_label or "NES cartridge images").." | "..filters)..
   " --file-filter='All files | *'; elif command -v kdialog >/dev/null 2>&1; then kdialog --getopenfilename "..
   quote(initial or ".").." "..quote((filter_label or "NES cartridge images").." ("..filters..")").."; else exit 127; fi"
  return execute_dialog(command)
 end
 return M
end
local ffi = require("ffi")
-- Windows native dialog implementation remains below.


ffi.cdef[[
typedef unsigned short LNP_WCHAR;
typedef unsigned long LNP_DWORD;
typedef unsigned short LNP_WORD;
typedef long LNP_LPARAM;
typedef struct {
 LNP_DWORD lStructSize;
 void *hwndOwner;
 void *hInstance;
 const LNP_WCHAR *lpstrFilter;
 LNP_WCHAR *lpstrCustomFilter;
 LNP_DWORD nMaxCustFilter;
 LNP_DWORD nFilterIndex;
 LNP_WCHAR *lpstrFile;
 LNP_DWORD nMaxFile;
 LNP_WCHAR *lpstrFileTitle;
 LNP_DWORD nMaxFileTitle;
 const LNP_WCHAR *lpstrInitialDir;
 const LNP_WCHAR *lpstrTitle;
 LNP_DWORD Flags;
 LNP_WORD nFileOffset;
 LNP_WORD nFileExtension;
 const LNP_WCHAR *lpstrDefExt;
 LNP_LPARAM lCustData;
 void *lpfnHook;
 const LNP_WCHAR *lpTemplateName;
 void *pvReserved;
 LNP_DWORD dwReserved;
 LNP_DWORD FlagsEx;
} LNP_OPENFILENAMEW;
int __stdcall GetOpenFileNameW(LNP_OPENFILENAMEW *);
LNP_DWORD __stdcall CommDlgExtendedError(void);
int __stdcall MultiByteToWideChar(unsigned int,unsigned long,const char*,int,LNP_WCHAR*,int);
int __stdcall WideCharToMultiByte(unsigned int,unsigned long,const LNP_WCHAR*,int,char*,int,const char*,int*);
void *__stdcall GetForegroundWindow(void);
]]

local comdlg = ffi.load("comdlg32")
local kernel = ffi.load("kernel32")
local user32 = ffi.load("user32")
local M = {}

local function to_wide(value)
 if not value or value == "" then return nil end
 local needed = kernel.MultiByteToWideChar(65001,0,value,-1,nil,0)
 if needed <= 0 then return nil end
 local out = ffi.new("LNP_WCHAR[?]",needed)
 if kernel.MultiByteToWideChar(65001,0,value,-1,out,needed) <= 0 then return nil end
 return out
end

local function to_utf8(value)
 local needed = kernel.WideCharToMultiByte(65001,0,value,-1,nil,0,nil,nil)
 if needed <= 0 then return nil end
 local out = ffi.new("char[?]",needed)
 if kernel.WideCharToMultiByte(65001,0,value,-1,out,needed,nil,nil) <= 0 then return nil end
 return ffi.string(out)
end

local function wide_filter(value)
 -- Filter strings are ASCII and contain embedded NUL separators.
 local out = ffi.new("LNP_WCHAR[?]",#value)
 for i=1,#value do out[i-1] = value:byte(i) end
 return out
end

function M.choose(initial_directory,title_text,filter_label,filter_patterns,default_ext)
 local filename = ffi.new("LNP_WCHAR[32768]")
 local filter = wide_filter(
  (filter_label or "NES cartridge images").."\0"..(filter_patterns or "*.nes;*.fds;*.nez;*.unf;*.unif").."\0" ..
  "All files\0*.*\0\0"
 )
 local title = to_wide(title_text or "Open Nintendo Entertainment System ROM")
 local initial = to_wide(initial_directory)
 local default_extension = to_wide(default_ext or "nes")
 local info = ffi.new("LNP_OPENFILENAMEW")
 info.lStructSize = ffi.sizeof(info)
 info.hwndOwner = user32.GetForegroundWindow()
 info.lpstrFilter = filter
 info.nFilterIndex = 1
 info.lpstrFile = filename
 info.nMaxFile = 32768
 info.lpstrInitialDir = initial
 info.lpstrTitle = title
 info.lpstrDefExt = default_extension
 -- OFN_FILEMUSTEXIST | OFN_PATHMUSTEXIST | OFN_EXPLORER | OFN_NOCHANGEDIR
 info.Flags = 0x1000 + 0x800 + 0x80000 + 0x8

 if comdlg.GetOpenFileNameW(info) == 0 then
  local code = tonumber(comdlg.CommDlgExtendedError())
  if code == 0 then return nil,"cancelled" end
  return nil,string.format("Windows file dialog failed (0x%08X)",code)
 end
 local path = to_utf8(filename)
 if not path or path == "" then return nil,"The selected path could not be converted to UTF-8" end
 return path
end

return M
