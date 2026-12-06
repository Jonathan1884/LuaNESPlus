-- Dendy clone timing profile tests. Run from the repository root:
--   luajit tests/test_dendy_timing.lua

bit=require("bit")
dofile("utils.lua")
dofile("cpu.lua")
dofile("ppu.lua")
package.preload["table.clear"]=package.preload["table.clear"] or function()
 table.clear=function(t) for k in pairs(t) do t[k]=nil end end
 return true
end
dofile("apu.lua")
dofile("rom.lua")

CPU.configure_timing("Dendy")
PPU.configure_timing("Dendy")
APU.configure_timing("Dendy")
assert(CPU.RP2A03_CC==15,"Dendy CPU divider")
assert(PPU.RP2C02_CC==5,"Dendy PPU divider")
assert(math.abs(CPU.MASTER_CLOCK_HZ-26601712.5)<0.000001,"Dendy PAL master clock")
assert(math.abs(CPU.CPU_CLOCK_HZ-1773447.5)<0.000001,"Dendy CPU clock")
assert(math.abs(CPU.PPU_CLOCK_HZ-5320342.5)<0.000001,"Dendy PPU dot clock")
assert(math.abs(CPU.PPU_DOTS_PER_CPU_CYCLE-3)<0.000001,"Dendy has three PPU dots per CPU cycle")
assert(PPU.RP2C02_VSLEEP==51,"Dendy has 51 post-render scanlines")
assert(PPU.RP2C02_VINT==20,"Dendy keeps the NTSC-length vblank after NMI")
assert(PPU.RP2C02_VSYNC==312,"Dendy has 312 total scanlines")
assert(PPU.FRAME_DOTS_AVERAGE==106392,"Dendy does not use the NTSC odd-frame dot skip")
assert(PPU.RP2C02_HVSYNC_1==PPU.RP2C02_HVSYNC_0,"Dendy frame lengths are equal")
assert(math.abs(PPU.FRAME_RATE_HZ-50.0069789)<0.00001,"Dendy frame rate")
assert(math.abs(PPU.CPU_CYCLES_PER_SCANLINE-(341*5/15))<0.000001,"Dendy scanline CPU duration")
assert(APU.TIMING_REGION=="Dendy","APU receives Dendy profile")
assert(APU.FRAME_CLOCKS[1]==29830*15,"Dendy uses NTSC-like APU frame sequencing at the Dendy CPU divider")
assert(Noise.LUT[3]==16,"Dendy uses NTSC-like noise periods")
assert(DMC.LUT[1]==428*15,"Dendy uses NTSC-like DMC periods scaled by its CPU divider")
local header_path=os.tmpname()
local header={0x4e,0x45,0x53,0x1a,1,0,0,0x08,0,0,0,0,3,0,0,0}
local file=assert(io.open(header_path,"wb"))
assert(file:write(string.char(unpack(header))))
assert(file:close())
assert(ROM.detect_region(header_path)=="Dendy","NES 2.0 header detects Dendy")
os.remove(header_path)

CPU.configure_timing("NTSC")
PPU.configure_timing("NTSC")
APU.configure_timing("NTSC")
assert(PPU.RP2C02_VSYNC==262,"NTSC timing restores cleanly")
print("Dendy timing profile tests passed")
