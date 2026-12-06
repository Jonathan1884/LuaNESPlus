-- End-to-end standalone cartridge launch and one-frame PPU presentation.
-- Run with LuaJIT from the repository root:
--   luajit tests/test_frontend_launch.lua
local Emulator=require("app.emulator")
local path=os.tmpname()
local file=assert(io.open(path,"wb"))
local header="NES\26"..string.char(1,0,0,0,0,0,0,0,0,0,0,0)
local prg=string.rep(string.char(0xea),0x4000)
-- NROM-128 reset vector at $FFFC points to $8000.
prg=prg:sub(1,0x3ffc)..string.char(0x00,0x80)..prg:sub(0x3fff)
assert(#header==16 and #prg==0x4000)
assert(file:write(header,prg))
assert(file:close())
local platform={presented=0}
function platform:present_indexed_frame(pixels,width,height,palette)
 assert(type(pixels)=="string" and #pixels==256*240,"renderer receives a 256x240 indexed frame")
 assert(width==256 and height==240,"NES output dimensions")
 assert(type(palette)=="table" and #palette>0,"renderer receives a compact RGB palette")
 self.presented=self.presented+1
 return true
end
local ok,emulator=pcall(Emulator.new,path,platform,{input_backend="keyboard_mouse",bindings={}})
if not ok then os.remove(path); error(emulator) end
local stepped,why=emulator:step()
assert(stepped,why or "NES frame did not execute")
assert(platform.presented==1,"one emulated frame must reach the renderer")
assert(emulator.frames==1,"emulator frame counter")
emulator:shutdown()
os.remove(path)
print("Frontend cartridge launch and PPU presentation test passed")
