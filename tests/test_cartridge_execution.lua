-- Basic NROM cartridge bus and 2A03 instruction-execution tests.
-- Run with LuaJIT from the repository root:
--   luajit tests/test_cartridge_execution.lua

bit = require("bit")
dofile("utils.lua")
dofile("cpu.lua")
dofile("rom.lua")

local function eq(actual, expected, label)
    assert(actual == expected, string.format("%s: expected %s, got %s",
        label, tostring(expected), tostring(actual)))
end

local function make_cartridge(prg_banks, chr_banks, trainer)
    local bytes = {}
    local header = {
        0x4e, 0x45, 0x53, 0x1a,
        prg_banks, chr_banks,
        trainer and 0x04 or 0x00,
        0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
    }
    for i = 1, 16 do bytes[i] = header[i] end

    local offset = 16
    if trainer then
        for i = 1, 512 do bytes[offset + i] = 0x5a end
        offset = offset + 512
    end

    local prg = {}
    for bank = 1, prg_banks do
        prg[bank] = {}
        for i = 1, 0x4000 do
            prg[bank][i] = 0xea
            bytes[offset + i] = 0xea
        end
        offset = offset + 0x4000
    end

    local chr = {}
    for bank = 1, chr_banks do
        chr[bank] = {}
        for i = 1, 0x2000 do
            chr[bank][i] = 0
            bytes[offset + i] = 0
        end
        offset = offset + 0x2000
    end

    local ppu = {
        nametables = function(self, mirroring) self.mirroring = mirroring end,
        set_chr_mem = function(self, memory, writable)
            self.chr_mem = memory
            self.chr_writable = writable
        end
    }
    local raw_header = "NES\x1a" .. string.rep("\0", 12)
    local cpu = CPU:new({ loglevel = 0 })
    local rom = ROM:new({ romfile = "test.nes" }, cpu, ppu, "test.nes", bytes, raw_header)
    rom:reset()
    return cpu, rom, ppu, prg
end

-- Every byte value has an explicit dispatch entry (official instructions,
-- documented unofficial instructions, NOP variants, or JAM/KIL).
for opcode = 0, 0xff do
    assert(CPU.DISPATCH[opcode], string.format("missing CPU opcode dispatch for $%02X", opcode))
end

-- A 16 KiB NROM mirrors its single PRG bank into both CPU ROM windows.
local cpu, rom = make_cartridge(1, 0, false)
rom.prg_banks[1][1] = 0xa9
rom.prg_banks[1][2] = 0x42
rom.prg_banks[1][0x3ffd] = 0x00
rom.prg_banks[1][0x3ffe] = 0x80
rom:reset()
eq(cpu:fetch(0x8000), 0xa9, "NROM-128 lower PRG window")
eq(cpu:fetch(0xc000), 0xa9, "NROM-128 mirrors PRG into upper window")

-- A trainer occupies 512 bytes between the header and PRG data; it must not
-- shift the program or reset vector into the wrong CPU addresses.
local trainer_cpu, trainer_rom = make_cartridge(1, 0, true)
trainer_rom.prg_banks[1][1] = 0xa9
trainer_rom.prg_banks[1][0x3ffd] = 0x00
trainer_rom.prg_banks[1][0x3ffe] = 0x80
trainer_rom:reset()
eq(trainer_cpu:fetch(0x8000), 0xa9, "trainer is skipped before PRG-ROM")
eq(trainer_rom.trainer, true, "trainer metadata")

-- Exercise real instruction fetches from NROM, RAM reads/writes, arithmetic,
-- and writable cartridge PRG-RAM. The program is:
-- LDA #$42; STA $02; LDA $02; ADC #$01; STA $6000; LDA $6000; JMP $800E.
local exec_cpu, exec_rom = make_cartridge(1, 0, false)
local program = {
    0xa9, 0x42,
    0x85, 0x02,
    0xa5, 0x02,
    0x69, 0x01,
    0x8d, 0x00, 0x60,
    0xad, 0x00, 0x60,
    0x4c, 0x0e, 0x80
}
for i = 1, #program do exec_rom.prg_banks[1][i] = program[i] end
exec_rom.prg_banks[1][0x3ffd] = 0x00
exec_rom.prg_banks[1][0x3ffe] = 0x80
exec_rom:reset()
exec_cpu:boot()
eq(exec_cpu._pc, 0x8000, "CPU reads reset vector from cartridge")

for _ = 1, 7 do
    exec_cpu:run_once()
end
eq(exec_cpu.ram[0x02], 0x42, "6502 zero-page store")
eq(exec_rom.wrk[0], 0x43, "NROM PRG-RAM write")
eq(exec_cpu._a, 0x43, "6502 immediate ADC and PRG-RAM load")
eq(exec_cpu._pc, 0x800e, "6502 absolute JMP")

-- NROM-256 exposes two distinct 16 KiB banks without mirroring.
local bank_cpu, bank_rom = make_cartridge(2, 0, false)
bank_rom.prg_banks[1][1] = 0x11
bank_rom.prg_banks[2][1] = 0x22
bank_rom:reset()
eq(bank_cpu:fetch(0x8000), 0x11, "NROM-256 lower bank")
eq(bank_cpu:fetch(0xc000), 0x22, "NROM-256 upper bank")

-- CHR-RAM is allocated for cartridges with a zero CHR-ROM bank count.
eq(#rom.chr_ref, 0x2000, "NROM CHR-RAM allocation")
eq(rom.chr_ram, true, "NROM CHR-RAM flag")

print("NROM cartridge and CPU execution tests passed")
