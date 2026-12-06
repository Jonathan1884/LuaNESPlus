-- Region timing profile tests. Run from the repository root:
--   luajit tests/test_pal_timing.lua

bit = require("bit")
dofile("utils.lua")
dofile("cpu.lua")
dofile("ppu.lua")

package.preload["table.clear"] = package.preload["table.clear"] or function()
    table.clear = function(t)
        for k in pairs(t) do t[k] = nil end
    end
    return true
end
dofile("apu.lua")
dofile("rom.lua")

CPU.configure_timing("PAL")
PPU.configure_timing("PAL")
APU.configure_timing("PAL")
assert(CPU.RP2A03_CC == 16, "PAL CPU divider")
assert(CPU.CLK[1] == 16, "PAL single CPU cycle in master-clock units")
assert(CPU.ClockRates.Pal == 1662607, "PAL CPU frequency")
assert(PPU.RP2C02_CC == 5, "PAL PPU master-clock divider")
assert(PPU.RP2C02_VINT == 70, "PAL vblank scanline count")
assert(PPU.RP2C02_VSYNC == 312, "PAL total scanline count")
assert(PPU.RP2C02_HVSYNC_1 == PPU.RP2C02_HVSYNC_0, "PAL has no NTSC short frame")
assert(APU.FRAME_CLOCKS[1] == 33252 * 16, "PAL APU 4-step frame IRQ schedule")
assert(APU.OSCILLATOR_CLOCKS[1][1] == 8313 * 16, "PAL APU quarter-frame period")
assert(APU.OSCILLATOR_CLOCKS[2][4] == (8314 + 8312) * 16, "PAL APU 5-step final interval")
assert(Noise.LUT[3] == 14 and Noise.LUT[16] == 3778, "PAL noise period table")
assert(DMC.LUT[1] == 398 * 16 and DMC.LUT[16] == 50 * 16, "PAL DMC period table")

local cpu = CPU:new({ loglevel = 0 })
assert(cpu.clk_rate == CPU.ClockRates.Pal, "new PAL CPU uses PAL clock rate")

CPU.configure_timing("NTSC")
PPU.configure_timing("NTSC")
APU.configure_timing("NTSC")
assert(CPU.RP2A03_CC == 12 and PPU.RP2C02_CC == 4, "NTSC profile can be restored")
assert(PPU.RP2C02_VSYNC == 262, "NTSC scanline count restored")
assert(Noise.LUT[3] == 16 and DMC.LUT[1] == 428 * 12, "NTSC APU tables restored")

print("PAL and NTSC timing profile tests passed")
