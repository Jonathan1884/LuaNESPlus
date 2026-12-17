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

-- The RP2C02 I/O latch is dynamic charge, not permanent storage. Hardware
-- measurements put the first observable decay in roughly the 3-30 ms range;
-- this core uses the conservative 30 ms end of that range.
local decay_cpu = { clk_total = 0, clk = 0 }
local decay_ppu = setmetatable({
    cpu = decay_cpu,
    io_latch = 0,
    io_latch_clocks = {}
}, PPU._mt)
decay_ppu:drive_io_latch(0xff)
decay_cpu.clk = CPU.MASTER_CLOCK_HZ * 0.029
eq(decay_ppu:update_io_latch(), 0xff, "PPU bus remains charged before decay threshold")
decay_cpu.clk = CPU.MASTER_CLOCK_HZ * 0.031
eq(decay_ppu:update_io_latch(), 0x00, "PPU bus bits decay after threshold")

-- Reads from write-only PPU registers still synchronize the PPU by one dot.
local sync_updates = 0
local sync_ppu = setmetatable({
    update = function(_, clocks)
        eq(clocks, PPU.RP2C02_CC, "write-only read advances one PPU dot")
        sync_updates = sync_updates + 1
    end,
    io_latch = 0x6d,
    io_latch_clocks = {}
}, PPU._mt)
eq(sync_ppu:peek_2xxx(), 0x6d, "write-only register returns current open bus")
eq(sync_updates, 1, "write-only register read synchronizes PPU")

-- OAMDATA reads during blanking also synchronize before sampling OAM.
local oam_updates = 0
local oam_ppu = setmetatable({
    update = function(_, clocks)
        eq(clocks, PPU.RP2C02_CC, "OAMDATA read advances one PPU dot")
        oam_updates = oam_updates + 1
    end,
    cpu = {
        clk_total = 0, clk = 0,
        current_clock = function() return 0 end,
        next_frame_clock = function() return 1000000 end
    },
    any_show = false,
    regs_oam = 0,
    sp_ram = { [1] = 0x93 },
    io_latch = 0,
    io_latch_clocks = {}
}, PPU._mt)
eq(oam_ppu:peek_2004(), 0x93, "OAMDATA returns addressed OAM byte")
eq(oam_updates, 1, "OAMDATA read synchronizes PPU")

-- $4014 is write-only: its read handler must leave the CPU data bus alone.
do
    local open_bus_cpu = CPU:new({ loglevel = 0 })
    open_bus_cpu:add_mappings(0x4014,
        function(addr) return ppu:peek_4014(addr) end, CPU.UNDEFINED)

    open_bus_cpu.data_bus = 0xa5
    eq(open_bus_cpu:fetch(0x4014), 0xa5,
        "read from write-only $4014 preserves CPU open bus")
    eq(open_bus_cpu.data_bus, 0xa5,
        "$4014 read does not drive CPU data bus")

    open_bus_cpu.data_bus = 0x3c
    eq(open_bus_cpu:fetch(0x4014), 0x3c,
        "$4014 open bus follows the most recent CPU bus value")
end

-- OAM DMA must perform real source-page reads instead of a direct RAM
-- copy, so mapped I/O pages and the CPU data bus observe all 256 reads.
local dma_reads = 0
local dma_first_address
local dma_cpu = {
    clk = 0,
    clk_total = 0,
    odd_clock = function() return false end,
    update = function() end,
    current_clock = function() return 0 end,
    next_frame_clock = function() return 1000000 end,
    steal_clocks = function(self, clocks) self.clk = self.clk + clocks end,
    fetch = function(_, addr)
        dma_reads = dma_reads + 1
        if not dma_first_address then dma_first_address = addr end
        return bit.band(addr, 0xff)
    end
}
local dma_ppu = setmetatable({
    cpu = dma_cpu,
    update = function() end,
    regs_oam = 0,
    sp_ram = {},
    io_latch = 0,
    io_latch_clocks = {},
    any_show = false,
    scanline = 240
}, PPU._mt)
dma_ppu:poke_4014(0x4014, 0x05)
dma_ppu:poke_4014(0x4014, 0x06)
eq(dma_reads, 0, "RMW writes to $4014 defer OAM DMA until instruction end")
assert(dma_ppu:run_pending_oam_dma(), "pending OAM DMA should execute")
eq(dma_reads, 256, "two $4014 writes trigger only one 256-byte DMA")
eq(dma_first_address, 0x0600, "OAM DMA uses the second $4014 write as page number")
eq(dma_cpu.clk, CPU.CLK[1] * 513, "even-cycle OAM DMA consumes 513 CPU cycles")
eq(dma_ppu.sp_ram[1], 0x00, "OAM DMA copies first byte")
eq(dma_ppu.sp_ram[256], 0xff, "OAM DMA copies last byte")
eq(dma_ppu.regs_oam, 0, "OAM DMA wraps OAM address")

print("PPU register open-bus tests passed")
