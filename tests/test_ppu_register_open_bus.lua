-- PPU register open-bus regression tests.
-- Run from the repository root with LuaJIT:
--   luajit tests/test_ppu_register_open_bus.lua

bit = require("bit")
dofile("utils.lua")
dofile("cpu.lua")
dofile("ppu.lua")

local function eq(actual, expected, label)
    assert(actual == expected, string.format("%s: expected %s, got %s",
        label, tostring(expected), tostring(actual)))
end

local ppu = setmetatable({
    update = function() end,
    io_latch = 0x1b,
    vblank = true,
    sp_zero_hit = true,
    sp_overflow = false,
    scroll_toggle = true,
    vblanking = true
}, PPU._mt)

eq(ppu:peek_2002(), 0xdb, "PPUSTATUS combines status and open-bus bits")
eq(ppu.io_latch, 0xdb, "PPUSTATUS drives the returned value onto the latch")
eq(ppu.scroll_toggle, false, "PPUSTATUS resets the write toggle")
eq(ppu.vblank, false, "PPUSTATUS read clears vblank")
eq(ppu:peek_2xxx(), 0xdb, "write-only register read returns the PPU I/O latch")

-- A write to a write-only register updates the shared I/O latch, and a later
-- read from another write-only register sees the same bus value.
ppu.io_latch = 0
ppu:poke_2xxx(nil, 0xa6)
eq(ppu:peek_2xxx(), 0xa6, "write-only register write updates PPU open bus")

-- The RP2C02 I/O latch is dynamic charge, not permanent storage. Each
-- bit decays independently after roughly 600 ms of master-clock time.
local decay_cpu = { clk_total = 0, clk = 0 }
local decay_ppu = setmetatable({
    cpu = decay_cpu,
    io_latch = 0,
    io_latch_clocks = {}
}, PPU._mt)
decay_ppu:drive_io_latch(0xff)
decay_cpu.clk = CPU.MASTER_CLOCK_HZ * 0.59
eq(decay_ppu:update_io_latch(), 0xff, "PPU bus remains charged before decay threshold")
decay_cpu.clk = CPU.MASTER_CLOCK_HZ * 0.61
eq(decay_ppu:update_io_latch(), 0x00, "PPU bus bits decay after threshold")

print("PPU register open-bus tests passed")
