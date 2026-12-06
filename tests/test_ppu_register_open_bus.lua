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
eq(ppu:peek_2xxx(), 0x1b, "write-only register read returns the low latch bits")

-- A write to a write-only register updates the shared I/O latch, and a later
-- read from another write-only register sees the same bus value.
ppu.io_latch = 0
ppu:poke_2xxx(nil, 0xa6)
eq(ppu:peek_2xxx(), 0xa6, "write-only register write updates PPU open bus")

print("PPU register open-bus tests passed")
