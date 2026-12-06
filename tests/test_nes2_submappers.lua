-- NES 2.0 mapper submapper behavior tests.
-- Run from the repository root with LuaJIT:
--   luajit tests/test_nes2_submappers.lua

bit = require("bit")
dofile("utils.lua")
CPU = { UNDEFINED = {} }
dofile("rom.lua")

local function make_rom(mapper, submapper, prg_banks)
    local bytes = {}
    local header = {
        0x4e, 0x45, 0x53, 0x1a,
        prg_banks, 0x00,
        mapper == 2 and 0x20 or 0x10,
        0x08,
        submapper * 0x10,
        0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
    }
    assert(#header == 16, "submapper fixture must contain a complete 16-byte header")
    for i = 1, 16 do bytes[i] = header[i] end

    local offset = 17
    for bank = 1, prg_banks do
        for i = 1, 0x4000 do
            bytes[offset] = bank
            offset = offset + 1
        end
    end

    local cpu = {
        add_mappings = function() end
    }
    local ppu = {
        nametables = function() end,
        set_chr_mem = function() end,
        update = function() end
    }
    local raw_header = "NES\x1a" .. string.rep("\0", 12)
    assert(#raw_header == 16, "raw iNES header signature must be 16 bytes")
    local rom = ROM.MAPPER_DB[mapper]:new(
        { romfile = "submapper-test.nes" }, cpu, ppu,
        "submapper-test.nes", bytes, raw_header
    )
    rom:reset()
    return rom
end

-- UxROM submapper 2 must AND the CPU write value with the ROM byte
-- currently visible at the write address before selecting a 16 KiB bank.
local uxrom = make_rom(2, 2, 4)
assert(uxrom.submapper == 2, "UxROM submapper metadata")
assert(uxrom.prg_ref[0x8001] == 1, "UxROM starts with bank zero")
uxrom:poke_8000(0x8000, 0x03) -- ROM byte is 0x01; effective value is 0x01
assert(uxrom.prg_ref[0x8001] == 2, "UxROM bus-conflict AND selects bank one")
assert(uxrom.prg_ref[0xc001] == 4, "UxROM upper window remains fixed to final bank")

-- MMC1 submapper 5 is a fixed-PRG board: serial writes must not bank PRG.
local mmc1 = make_rom(1, 5, 2)
assert(mmc1.fixed_prg, "MMC1 submapper 5 fixed-PRG board flag")
assert(mmc1.prg_ref[0x8001] == 1, "MMC1 fixed lower PRG half")
assert(mmc1.prg_ref[0xc001] == 2, "MMC1 fixed upper PRG half")
for _ = 1, 5 do
    mmc1:poke_prg(0xe000, 0x01)
end
assert(mmc1.prg_ref[0x8001] == 1, "MMC1 serial writes cannot change fixed lower PRG")
assert(mmc1.prg_ref[0xc001] == 2, "MMC1 serial writes cannot change fixed upper PRG")

print("NES 2.0 mapper submapper tests passed")
