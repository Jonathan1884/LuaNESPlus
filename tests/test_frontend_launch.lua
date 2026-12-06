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

-- Repeat the end-to-end launch using the NES 2.0 format marker. The same
-- NROM program should reach the PPU presentation path.
local nes2_path=os.tmpname()
local nes2_file=assert(io.open(nes2_path,"wb"))
local nes2_header="NES\\26"..string.char(1,0,0,8,0,0,0,0,0,0,0,0)
assert(nes2_file:write(nes2_header,prg))
assert(nes2_file:close())
local nes2_platform={presented=0}
function nes2_platform:present_indexed_frame(pixels,width,height,palette)
 assert(type(pixels)=="string" and #pixels==256*240,"NES 2.0 renderer receives a 256x240 indexed frame")
 self.presented=self.presented+1
 return true
end
local nes2_emulator=Emulator.new(nes2_path,nes2_platform,{input_backend="keyboard_mouse",bindings={}})
local nes2_stepped,nes2_error=nes2_emulator:step()
assert(nes2_stepped,nes2_error or "NES 2.0 frame did not execute")
assert(nes2_platform.presented==1,"NES 2.0 frame reaches renderer")
nes2_emulator:shutdown()
os.remove(nes2_path)
print("Frontend iNES/NES 2.0 cartridge launch and PPU presentation tests passed")
