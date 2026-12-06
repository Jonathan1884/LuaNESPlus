-- MMC3 PRG bank-mode changes swap two complete 8 KiB windows.
-- Run from the repository root with LuaJIT:
--   luajit tests/test_mmc3_bank_swap.lua

bit = require("bit")
dofile("utils.lua")
dofile("cpu.lua")
dofile("rom.lua")

local mapper_class = assert(ROM.MAPPER_DB[0x04], "MMC3 mapper must be registered")
local prg_ref = {}
for i = 1, 0x2000 do
    prg_ref[0x8000 + i] = i
    prg_ref[0xc000 + i] = i + 0x3000
end

local mapper = setmetatable({
    prg_ref = prg_ref,
    prg_bank_swap = false,
    chr_bank_swap = false,
    chr_ram = true
}, mapper_class._mt)

mapper:poke_8000(0x8000, 0x40)
assert(mapper.prg_bank_swap, "MMC3 PRG bank swap mode enabled")
assert(prg_ref[0x8001] == 0x3001, "first byte of lower window swaps")
assert(prg_ref[0xa000] == 0x5000, "last byte of lower window swaps")
assert(prg_ref[0xc001] == 1, "first byte of upper window swaps")
assert(prg_ref[0xe000] == 0x2000, "last byte of upper window swaps")

mapper:poke_8000(0x8000, 0x00)
assert(not mapper.prg_bank_swap, "MMC3 PRG bank swap mode disabled")
assert(prg_ref[0x8001] == 1, "lower PRG window restores")
assert(prg_ref[0xc001] == 0x3001, "upper PRG window restores")


-- update_prg receives a numeric CPU address. Exercise it with PRG bank
-- swapping enabled; this used to index addr as if it were a bit array.
local bank_a, bank_b = {}, {}
for i = 1, 0x2000 do
    bank_a[i] = 0x11
    bank_b[i] = 0x22
end
mapper.prg_banks = { bank_a, bank_b }
mapper.prg_ref = {}
mapper.prg_bank_swap = true
mapper:update_prg(0x8000, 0)
assert(mapper.prg_ref[0xc001] == 0x11, "swapped $8000 bank maps into $C000")
assert(mapper.prg_ref[0xe000] == 0x11, "swapped $8000 bank fills the full 8 KiB window")
mapper:update_prg(0xa000, 1)
assert(mapper.prg_ref[0xa001] == 0x22, "$A000 bank remains in the lower window")


-- MMC3 A12 filtering is three M2 falling edges, not a fixed sixteen PPU dots.
do
    local irq_count = 0
    local irq_cpu = {
        do_irq = function(_, line, clock)
            eq(line, CPU.IRQ_EXT, "MMC3 IRQ line")
            eq(clock, 172, "MMC3 IRQ timestamp")
            irq_count = irq_count + 1
        end
    }
    local mapper_irq = setmetatable({
        clock = 0,
        hold = CPU.RP2A03_CC * 3,
        persistant = true,
        count = 2,
        latch = 0,
        reload = false,
        enabled = true,
        cpu = irq_cpu
    }, mapper_class._mt)

    eq(mapper_irq.hold, 36, "NTSC MMC3 low-time filter in master clocks")
    mapper_irq:a12_signaled(100)
    eq(mapper_irq.count, 1, "first accepted A12 edge decrements counter")
    mapper_irq:a12_signaled(135)
    eq(mapper_irq.count, 1, "edge before three M2 cycles is filtered")
    mapper_irq:a12_signaled(172)
    eq(mapper_irq.count, 0, "edge after required low interval decrements counter")
    eq(irq_count, 1, "MMC3 IRQ fires when counter reaches zero")
end

print("MMC3 PRG bank swap tests passed")
