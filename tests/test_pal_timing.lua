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
assert(math.abs(CPU.ClockRates.Pal - 1662607.03125) < 0.000001,
    "PAL CPU frequency retains fractional precision")
assert(math.abs(CPU.MASTER_CLOCK_HZ - 26601712.5) < 0.000001,
    "PAL master clock frequency")
assert(math.abs(CPU.PPU_CLOCK_HZ - 5320342.5) < 0.000001,
    "PAL PPU dot clock frequency")
assert(math.abs(CPU.PPU_DOTS_PER_CPU_CYCLE - 3.2) < 0.000001,
    "PAL PPU dots per CPU cycle")
assert(PPU.RP2C02_CC == 5, "PAL PPU master-clock divider")
assert(math.abs(PPU.FRAME_RATE_HZ - 50.0069789) < 0.00001,
    "PAL frame rate is derived from 312 scanlines and the exact crystal")
assert(PPU.FRAME_DOTS_AVERAGE == 106392,
    "PAL frame has no alternating short dot")
assert(math.abs(PPU.CPU_CYCLES_PER_SCANLINE - 106.5625) < 0.000001,
    "PAL scanline duration retains its fractional CPU-cycle value")
assert(APU.MASTER_CLOCK_NUMERATOR == 425627400 and
    APU.MASTER_CLOCK_DENOMINATOR == 16, "PAL APU rational master-clock scale")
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

-- Exercise both header formats: NES 2.0 byte 13 and legacy iNES byte 10.
local function test_header_region(header, expected, label)
    local bytes = {}
    for i = 1, 16 do bytes[i] = header[i] end
    for i = 1, 0x4000 do bytes[16 + i] = 0xea end
    local raw_header = string.char(unpack(header))
    local fake_cpu = { add_mappings = function() end }
    local fake_ppu = {
        nametables = function() end,
        set_chr_mem = function() end
    }
    local cart = ROM:new({ romfile = "region-test.nes" }, fake_cpu, fake_ppu,
        "region-test.nes", bytes, raw_header)
    assert(cart.region == expected, label .. " header region")
end

local ines_header = {
    0x4e, 0x45, 0x53, 0x1a, 1, 0, 0, 0,
    0, 1, 0, 0, 0, 0, 0, 0
}
test_header_region(ines_header, "PAL", "iNES")

local nes2_header = {
    0x4e, 0x45, 0x53, 0x1a, 1, 0, 0, 0x08,
    0, 0, 0x70, 0, 1, 0, 0, 0
}
test_header_region(nes2_header, "PAL", "NES 2.0")

local header_path = os.tmpname()
local header_file = assert(io.open(header_path, "wb"))
assert(header_file:write(string.char(unpack(nes2_header))))
assert(header_file:close())
assert(ROM.detect_region(header_path) == "PAL", "region probe selects PAL before core construction")
os.remove(header_path)

CPU.configure_timing("NTSC")
PPU.configure_timing("NTSC")
APU.configure_timing("NTSC")
assert(CPU.RP2A03_CC == 12 and PPU.RP2C02_CC == 4, "NTSC profile can be restored")
assert(PPU.RP2C02_VSYNC == 262, "NTSC scanline count restored")
assert(math.abs(CPU.ClockRates.Ntsc - 1789772.7272727) < 0.000001,
    "NTSC CPU frequency retains fractional precision")
assert(math.abs(CPU.MASTER_CLOCK_HZ - (236250000 / 11)) < 0.000001,
    "NTSC master clock frequency")
assert(math.abs(CPU.PPU_CLOCK_HZ - (236250000 / 44)) < 0.000001,
    "NTSC PPU dot clock frequency")
assert(math.abs(PPU.FRAME_RATE_HZ - 60.0988139) < 0.00001,
    "NTSC frame rate accounts for the alternating skipped dot")
assert(PPU.FRAME_DOTS_AVERAGE == 89341.5,
    "NTSC average frame contains the half-dot odd-frame adjustment")
assert(math.abs(PPU.CPU_CYCLES_PER_SCANLINE - (341 * 4 / 12)) < 0.000001,
    "NTSC scanline duration retains its fractional CPU-cycle value")
assert(APU.MASTER_CLOCK_NUMERATOR == 236250000 and
    APU.MASTER_CLOCK_DENOMINATOR == 11,
    "NTSC APU uses the master-clock denominator, not the CPU divider")
assert(APU.CLK_NTSC_DIV == 11, "legacy NTSC APU denominator remains correct")
assert(Noise.LUT[3] == 16 and DMC.LUT[1] == 428 * 12, "NTSC APU tables restored")

print("PAL and NTSC timing profile tests passed")
