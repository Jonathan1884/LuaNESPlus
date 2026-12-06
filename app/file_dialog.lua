-- Unicode-aware Windows native Open File dialog for NES cartridge images.
-- Returns UTF-8 path, or nil plus "cancelled"/an error message.
local ffi = require("ffi")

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
