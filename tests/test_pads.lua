-- Controller serial protocol and mapping lifecycle tests.
-- Run from the repository root with LuaJIT:
--   luajit tests/test_pads.lua

bit = require("bit")
dofile("utils.lua")
dofile("pads.lua")

local function eq(actual, expected, label)
    assert(actual == expected, string.format("%s: expected %s, got %s",
        label, tostring(expected), tostring(actual)))
end

local pad = Pad:new()
pad.buttons = 0xa5
pad:poke(1)
eq(pad:peek(), 1, "strobe-high read always reports current A button")
pad:poke(0)

local expected = { 1, 0, 1, 0, 0, 1, 0, 1 }
for i = 1, 8 do
    eq(pad:peek(), expected[i], "controller serial bit " .. i)
end
for i = 1, 5 do
    eq(pad:peek(), 1, "controller shifts in ones after eight reads")
end

-- A held strobe continuously reflects A instead of consuming the stream.
pad:poke(1)
pad.buttons = 0
eq(pad:peek(), 0, "strobe reads A=0")
pad.buttons = 1
eq(pad:peek(), 1, "strobe tracks A while high")

local cpu = {
    mappings = {},
    update_count = 0,
    add_mappings = function(self, address, peek, poke)
        self.mappings[address] = { peek = peek, poke = poke }
    end,
    update = function(self)
        self.update_count = self.update_count + 1
    end
}
local apu = { poke_4017 = function() end }
local pads = Pads:new({}, cpu, apu)
pads:reset()
local first_peek = cpu.mappings[0x4016].peek
local first_poke = cpu.mappings[0x4016].poke
pads:reset()
assert(cpu.mappings[0x4016].peek == first_peek,
    "controller read callback is reused across resets")
assert(cpu.mappings[0x4016].poke == first_poke,
    "controller write callback is reused across resets")

pads:keydown(1, Pad.A)
pads:keydown(2, Pad.B)
pads:poke_4016(0x4016, 1)
eq(pads:peek_401x(0x4016), 0x41, "port one reads controller one's A button")
eq(pads:peek_401x(0x4017), 0x40, "port two reads controller two's A button")
eq(cpu.update_count, 2, "controller reads synchronize the CPU")
pads:poke_4016(0x4016, 0)
eq(pads:peek_401x(0x4016), 0x41, "controller one latches A")
eq(pads:peek_401x(0x4017), 0x40, "controller two independently latches A=0")

local ok = pcall(function() pads:keydown(3, Pad.A) end)
assert(not ok, "invalid controller index is rejected")
ok = pcall(function() pads:keyup(1, 8) end)
assert(not ok, "invalid button index is rejected")

print("Controller serial and mapping tests passed")
