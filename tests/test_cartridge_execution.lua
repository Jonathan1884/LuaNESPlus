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

local function make_cartridge(prg_banks, chr_banks, trainer, patch_prg, nes2)
    local bytes = {}
    local header = {
        0x4e, 0x45, 0x53, 0x1a,
        prg_banks, chr_banks,
        trainer and 0x04 or 0x00,
        nes2 and 0x08 or 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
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
        end
    end
    if patch_prg then patch_prg(prg) end

    for bank = 1, prg_banks do
        for i = 1, 0x4000 do
            bytes[offset + i] = prg[bank][i]
        end
        offset = offset + 0x4000
    end

    for bank = 1, chr_banks do
        for i = 1, 0x2000 do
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
local cpu, rom = make_cartridge(1, 0, false, function(prg)
    prg[1][1] = 0xa9
    prg[1][2] = 0x42
    prg[1][0x3ffd] = 0x00
    prg[1][0x3ffe] = 0x80
end)
eq(cpu:fetch(0x8000), 0xa9, "NROM-128 lower PRG window")
eq(cpu:fetch(0xc000), 0xa9, "NROM-128 mirrors PRG into upper window")
eq(rom.wrk[0], 0, "PRG-RAM powers up as zeroed writable storage")
cpu:store(0x8000, 0x00)
eq(cpu:fetch(0x8000), 0xa9, "NROM PRG-ROM ignores CPU writes")

-- A trainer occupies 512 bytes between the header and PRG data; it must not
-- shift the program or reset vector into the wrong CPU addresses.
local trainer_cpu, trainer_rom = make_cartridge(1, 0, true, function(prg)
    prg[1][1] = 0xa9
    prg[1][0x3ffd] = 0x00
    prg[1][0x3ffe] = 0x80
end)
eq(trainer_cpu:fetch(0x8000), 0xa9, "trainer is skipped before PRG-ROM")
eq(trainer_rom.trainer, true, "trainer metadata")

-- Exercise real instruction fetches from NROM, RAM reads/writes, arithmetic,
-- and writable cartridge PRG-RAM. The program is:
-- LDA #$42; STA $02; LDA $02; ADC #$01; STA $6000; LDA $6000; JMP $800E.
local program = {
    0xa9, 0x42,
    0x85, 0x02,
    0xa5, 0x02,
    0x69, 0x01,
    0x8d, 0x00, 0x60,
    0xad, 0x00, 0x60,
    0x4c, 0x0e, 0x80
}
local exec_cpu, exec_rom = make_cartridge(1, 0, false, function(prg)
    for i = 1, #program do prg[1][i] = program[i] end
    prg[1][0x3ffd] = 0x00
    prg[1][0x3ffe] = 0x80
end)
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
local bank_cpu, bank_rom = make_cartridge(2, 0, false, function(prg)
    prg[1][1] = 0x11
    prg[2][1] = 0x22
end)
eq(bank_cpu:fetch(0x8000), 0x11, "NROM-256 lower bank")
eq(bank_cpu:fetch(0xc000), 0x22, "NROM-256 upper bank")

-- Invalid NROM layouts must fail rather than silently mapping only part
-- of an oversized cartridge.
local ok = pcall(function() make_cartridge(3, 0, false) end)
assert(not ok, "NROM must reject more than two PRG banks")
ok = pcall(function() make_cartridge(1, 2, false) end)
assert(not ok, "NROM must reject more than one CHR bank")
local nes2_cpu, nes2_rom = make_cartridge(1, 0, false, nil, true)
eq(nes2_rom.nes2, true, "NES 2.0 header detected")
eq(nes2_rom.mapper, 0, "NES 2.0 mapper ID")
eq(nes2_rom.submapper, 0, "NES 2.0 submapper")
eq(nes2_rom.region, "NTSC", "NES 2.0 timing mode")
eq(nes2_rom.prg_rom_size, 0x4000, "NES 2.0 PRG-ROM size")
eq(nes2_cpu:fetch(0x8000), 0xea, "NES 2.0 NROM program mapped")

-- NES 2.0 exponent/multiplier encoding for a 16 KiB PRG-ROM.
local exponent_header = {
    0x4e, 0x45, 0x53, 0x1a, 0x38, 0x00, 0x00, 0x08,
    0x00, 0x0f, 0x00, 0x70, 0x00, 0x00, 0x00, 0x00
}
local exponent_bytes = {}
for i = 1, 16 do exponent_bytes[i] = exponent_header[i] end
for i = 1, 0x4000 do exponent_bytes[16 + i] = 0xea end
local exponent_cpu = CPU:new({ loglevel = 0 })
local exponent_ppu = {
    nametables = function() end,
    set_chr_mem = function() end
}
local exponent_rom = ROM:new({ romfile = "exponent.nes" }, exponent_cpu, exponent_ppu,
    "exponent.nes", exponent_bytes, "NES\x1a" .. string.rep("\0", 12))
eq(exponent_rom.prg_rom_size, 0x4000, "NES 2.0 exponent-form PRG size")

-- The extended mapper ID lives in the low nibble of NES 2.0 header byte 8.
local mapper_header = {
    0x4e, 0x45, 0x53, 0x1a, 0x01, 0x00, 0x00, 0x08,
    0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
}
local mapper_path = os.tmpname()
local mapper_file = assert(io.open(mapper_path, "wb"))
assert(mapper_file:write(string.char(unpack(mapper_header))))
assert(mapper_file:close())
local mapper_ok, mapper_error = pcall(ROM.load,
    { romfile = mapper_path }, CPU:new({ loglevel = 0 }), exponent_ppu)
os.remove(mapper_path)
assert(not mapper_ok and tostring(mapper_error):find("0x100", 1, true),
    "NES 2.0 extended mapper bits must be decoded before mapper lookup")

-- Nonzero submappers are rejected explicitly until mapper-specific variants
-- have dedicated implementations.
local submapper_bytes = {}
for i = 1, #exponent_bytes do submapper_bytes[i] = exponent_bytes[i] end
submapper_bytes[9] = 0x10
local submapper_ok, submapper_error = pcall(ROM.new,
    { romfile = "submapper.nes" }, CPU:new({ loglevel = 0 }), exponent_ppu,
    "submapper.nes", submapper_bytes, "NES\\x1a" .. string.rep("\\0", 12))
assert(not submapper_ok and tostring(submapper_error):find("submapper 1", 1, true),
    "unsupported NES 2.0 submappers must fail clearly")


local chr_cpu, chr_rom = make_cartridge(1, 1, false)
eq(chr_rom.chr_ram, false, "CHR-ROM cartridge flag")
eq(chr_rom.chr_ref[1], 0, "CHR-ROM bank is loaded")

-- CHR-RAM is allocated for cartridges with a zero CHR-ROM bank count.
eq(#rom.chr_ref, 0x2000, "NROM CHR-RAM allocation")
eq(rom.chr_ram, true, "NROM CHR-RAM flag")

print("NROM cartridge and CPU execution tests passed")
