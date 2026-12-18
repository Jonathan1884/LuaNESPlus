-- POSIX filesystem adapter for Linux and macOS.
local ffi=require("ffi")
local is_macos=jit and jit.os=="OSX"
if is_macos then
 ffi.cdef[[
 typedef struct LNP_DIR LNP_DIR;
 typedef struct {
  unsigned long long d_ino;
  long long d_off;
  unsigned short d_reclen;
  unsigned char d_type;
  unsigned short d_namlen;
  char d_name[1024];
 } LNP_DIRENT;
 LNP_DIR *opendir(const char *);
 LNP_DIRENT *readdir(LNP_DIR *);
 int closedir(LNP_DIR *);
 ]]
else
 ffi.cdef[[
 typedef struct LNP_DIR LNP_DIR;
 typedef struct {
  unsigned long d_ino;
  long d_off;
  unsigned short d_reclen;
  unsigned char d_type;
  char d_name[256];
 } LNP_DIRENT;
 LNP_DIR *opendir(const char *);
 LNP_DIRENT *readdir(LNP_DIR *);
 int closedir(LNP_DIR *);
 ]]
end
local c=ffi.C
local M={}
function M.list(path)
 local dir=c.opendir(path)
 if dir==nil then return {} end
 local out={}
 while true do
  local entry=c.readdir(dir)
  if entry==nil then break end
  local name=ffi.string(entry.d_name)
  if name~="." and name~=".." then out[#out+1]=name end
 end
 c.closedir(dir)
 return out
end
function M.is_directory(path)
 local dir=c.opendir(path)
 if dir==nil then return false end
 c.closedir(dir)
 return true
end
function M.read_file(path)
 local f,err=io.open(path,"rb")
 if not f then return nil,err end
 local data=f:read("*a")
 f:close()
 return data
end
function M.copy_file(source,target)
 local input,err=io.open(source,"rb")
 if not input then return nil,err end
 local data=input:read("*a"); input:close()
 local output,why=io.open(target,"wb")
 if not output then return nil,why end
 local ok,write_err=output:write(data)
 local closed,close_err=output:close()
 if not ok then os.remove(target); return nil,write_err end
 if not closed then os.remove(target); return nil,close_err end
 return true
end
function M.delete_file(path)
 local ok,err=os.remove(path)
 if not ok then return nil,err end
 return true
end
function M.scan(root,archive_reader)
 return require("app.rom_catalog").scan(root,M,archive_reader)
end
return M
