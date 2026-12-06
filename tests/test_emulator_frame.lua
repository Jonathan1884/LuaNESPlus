-- Frontend PPU-to-SDL frame conversion tests.
-- Run with LuaJIT from the repository root:
--   luajit tests/test_emulator_frame.lua
local Emulator=require("app.emulator")
local palette={}
for i=1,512 do palette[i]={i%256,(i*3)%256,(i*7)%256} end
local ppu={palette=palette,output_pixels={}}
for i=1,256*240 do ppu.output_pixels[i]=palette[(i%4)+1] end
local pixels,compact=Emulator.frame_to_indexed(ppu)
assert(type(pixels)=="string" and #pixels==256*240,"frame must be exactly 256x240 indexed bytes")
assert(#compact==4,"duplicate colors should be compacted into a four-entry palette")
for i=1,256*240 do
 local expected=((i-1)%4)
 assert(pixels:byte(i)==expected,"palette index mismatch at pixel "..i)
end
local blank={palette=palette,output_pixels={}}
local blank_pixels,blank_palette=Emulator.frame_to_indexed(blank)
assert(#blank_pixels==256*240 and #blank_palette==1,"missing PPU pixels should use universal backdrop color")
print("Frontend emulator frame conversion tests passed")
