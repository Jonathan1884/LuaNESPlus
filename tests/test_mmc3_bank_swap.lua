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

print("MMC3 PRG bank swap tests passed")
