-- Focused regression tests for APU mixer, DMC, and frame-counter behavior.
-- Run with LuaJIT from the repository root: luajit tests/test_apu_core.lua

bit = require("bit")
package.preload["table.clear"] = package.preload["table.clear"] or function() return true end
dofile("utils.lua")
dofile("cpu.lua")
dofile("apu.lua")

local function eq(actual, expected, label)
    assert(actual == expected, string.format("%s: expected %s, got %s",
        label, tostring(expected), tostring(actual)))
end

local function near(actual, expected, epsilon, label)
    assert(math.abs(actual - expected) <= epsilon,
        string.format("%s: expected %.12f, got %.12f", label, expected, actual))
end

-- DMC DAC stepping must not leak a temporary into the global namespace.
local dmc = DMC:new({}, {})
dmc.out_active = true
dmc.out_dac = 64
dmc.out_buffer = 1
_G.n = nil
eq(dmc:clock_dac(), true, "DMC DAC changes when the next bit is one")
eq(dmc.out_dac, 66, "DMC DAC increments by two")
eq(dmc.out_buffer, 0, "DMC output shifter advances")
eq(rawget(_G, "n"), nil, "DMC clock does not create global n")

-- The nonlinear TND mixer must include DMC and use the standard 100-ohm
-- denominator term. DMC's internal sample is scaled by CHANNEL_OUTPUT_MUL.
local function channel(value)
    return { sample = function() return value end }
end
local pulse0, pulse1 = channel(0), channel(0)
local triangle, noise = channel(15), channel(15)
local quiet_dmc = channel(0)
local loud_dmc = channel(127 * APU.CHANNEL_OUTPUT_MUL)
local quiet_mixer = MIXER:new(pulse0, pulse1, triangle, noise, quiet_dmc)
local loud_mixer = MIXER:new(pulse0, pulse1, triangle, noise, loud_dmc)
local tnd_without_dmc = 15 / 8227 + 15 / 12241
local expected_quiet = 159.79 / ((1 / tnd_without_dmc) + 100)
local tnd_with_dmc = tnd_without_dmc + 127 / 22638
local expected_loud = 159.79 / ((1 / tnd_with_dmc) + 100)
near(quiet_mixer:sample(), expected_quiet, 1e-12, "TND mixer base output")
near(loud_mixer:sample(), expected_loud, 1e-12, "TND mixer includes DMC")
assert(expected_loud > expected_quiet, "DMC contribution must increase TND output")

-- A zero TND input must produce exact silence rather than NaN or infinity.
local silent_mixer = MIXER:new(channel(0), channel(0), channel(0), channel(0), channel(0))
eq(silent_mixer:sample(), 0, "silent TND mixer output")

-- Writing $4017 while a frame IRQ is due must call the APU's method. This
-- previously attempted to call an undefined global function and crashed.
local irq_calls = 0
local fake_cpu = {
    update = function() return 0 end,
    odd_clock = function() return false end,
    do_irq = function(_, line, clock)
        eq(line, CPU.IRQ_FRAME, "frame IRQ line")
        eq(clock, 0, "frame IRQ scheduled clock")
        irq_calls = irq_calls + 1
    end,
    clear_irq = function() return 0 end
}
local apu = APU:new({}, fake_cpu)
apu.update = function() end
apu.frame_irq_clock = 0
apu.frame_irq_repeat = 0
apu:poke_4017(0x4017, 0)
eq(irq_calls, 1, "$4017 services a due frame IRQ")

print("APU core regression tests passed")
