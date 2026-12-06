-- NES construction, reset, and frame lifecycle tests.
-- Run with LuaJIT from the repository root: luajit tests/test_nes_core.lua

bit = require("bit")
dofile("utils.lua")
dofile("nes.lua")

local function eq(actual, expected, label)
    assert(actual == expected, string.format("%s: expected %s, got %s",
        label, tostring(expected), tostring(actual)))
end

-- Invalid options must fail before allocating the emulation core.
local cpu_new_calls = 0
local old_cpu_new = CPU.new
CPU.new = function(...)
    cpu_new_calls = cpu_new_calls + 1
    return old_cpu_new(...)
end
local ok = pcall(function()
    NES:new({})
end)
assert(not ok, "missing ROM filename must be rejected")
eq(cpu_new_calls, 0, "invalid options must fail before CPU construction")
CPU.new = old_cpu_new

-- Reset clears output queues and starts the frame counter from zero.
local calls = {}
local function record(name)
    calls[#calls + 1] = name
end
local fake_cpu = {
    reset = function() record("cpu.reset") end,
    boot = function() record("cpu.boot") end,
    apu = { reset = function() record("apu.reset") end },
    ppu = { reset = function() record("ppu.reset") end }
}
local fake_rom = {
    reset = function() record("rom.reset") end,
    load_battery = function() record("rom.load_battery") end
}
local fake_pads = { reset = function() record("pads.reset") end }
local nes = setmetatable({
    cpu = fake_cpu,
    rom = fake_rom,
    pads = fake_pads,
    frame = 91
}, NES._mt)

nes:reset()
eq(nes.frame, 0, "reset clears the emulated frame counter")
eq(table.concat(calls, ","), "cpu.reset,apu.reset,ppu.reset,rom.reset,pads.reset,cpu.boot,rom.load_battery",
    "reset component order")

-- A frame is presented to each subsystem in a deterministic order.
calls = {}
fake_cpu.ppu.setup_frame = function() record("ppu.setup_frame") end
fake_cpu.run = function() record("cpu.run") end
fake_cpu.ppu.vsync = function() record("ppu.vsync") end
fake_cpu.apu.vsync = function() record("apu.vsync") end
fake_cpu.vsync = function() record("cpu.vsync") end
fake_rom.vsync = function() record("rom.vsync") end
nes:run_once()
eq(nes.frame, 1, "run_once advances exactly one frame")
eq(table.concat(calls, ","), "ppu.setup_frame,cpu.run,ppu.vsync,apu.vsync,cpu.vsync,rom.vsync",
    "frame subsystem order")

print("NES core regression tests passed")
