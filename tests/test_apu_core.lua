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

-- The complete hardware length table is indexed by bits 7-3 of the
-- channel's high-period register, and every enabled write reloads the count.
local expected_lengths = {
    10, 254, 20, 2, 40, 4, 80, 6,
    160, 8, 60, 10, 14, 12, 26, 14,
    12, 16, 24, 18, 48, 20, 96, 22,
    192, 24, 72, 26, 32, 28, 64, 30
}
local length = LengthCounter:new()
length:enable(true)
for i = 0, 31 do
    length:write(i)
    eq(length.count, expected_lengths[i + 1], "length table entry " .. i)
end
length:write(1)
length:write(0)
eq(length.count, 10, "length counter reloads while already nonzero")
length:enable(false)
length:write(1)
eq(length.count, 0, "disabled length counter ignores reload")

-- DMC output timer edges must actually clock the delta-modulation shifter.
local dmc_cpu = { clear_irq = function() end }
local dmc_apu = {
    update = function() end,
    dmc_clock = 10,
    dmc = nil
}
local playback_dmc = DMC:new(dmc_cpu, dmc_apu)
dmc_apu.dmc = playback_dmc
playback_dmc.freq = 10
playback_dmc.out_active = true
playback_dmc.out_dac = 64
playback_dmc.out_buffer = 1
playback_dmc.out_shifter = 7
dmc_apu.clock_dmc = APU.clock_dmc
-- Supply the minimal APU state required by clock_dmc/update.
dmc_apu.fixed_clock = 1
dmc_apu.buffer = {}
dmc_apu.settings_rate = 44100
dmc_apu.rate_counter = 0
dmc_apu.rate_clock = 1
dmc_apu.frame_counter = 100000
dmc_apu.mixer = { sample = function() return 0 end }
dmc_apu.clock_dmc(dmc_apu, 10)
eq(playback_dmc.out_dac, 66, "DMC playback clocks the DAC on a timer edge")
eq(playback_dmc.cur_sample, 66 * APU.CHANNEL_OUTPUT_MUL,
    "DMC mixer level follows the updated DAC")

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

-- The noise channel feeds the TND mixer at the same 0..15 scale as
-- the triangle channel. Doubling it here overweights noise in the mixer.
do
    local noise = Noise:new({ update = function() end })
    noise.is_active = true
    noise.timer = 1
    noise.rate = 1
    noise.freq = 4
    noise.bits = 0x4000 -- bit zero clear: the noise DAC is open
    noise.envelope = { output = 15 }
    eq(noise:sample(), 15, "noise channel uses the standard 0..15 mixer level")
end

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

-- Triangle's linear-counter sequencer state must not shadow the inherited
-- status() method used by the $4015 register handler.
local triangle_status_probe = Triangle:new({})
triangle_status_probe:reset()
eq(type(triangle_status_probe.status), "function", "triangle status method remains callable")
eq(triangle_status_probe:status(), false, "triangle status starts inactive")
triangle_status_probe.length_counter.count = 1
eq(triangle_status_probe:status(), true, "triangle status reports a nonzero length counter")
eq(triangle_status_probe.linear_counter_status, "counting", "triangle sequencer state has a separate field")

-- $4015 reports live channel length counters and DMC bytes remaining; it
-- must call the status methods rather than treating method references as true.
eq(bit.band(apu:peek_4015(0x4015), 0x1f), 0, "$4015 starts with all channels inactive")
apu.pulse_0.length_counter.count = 10
apu.dmc.dma_length_counter = 1
eq(bit.band(apu:peek_4015(0x4015), 0x1f), 0x11, "$4015 reports pulse 1 and DMC active")
apu:poke_4015(0x4015, 0)
eq(bit.band(apu:peek_4015(0x4015), 0x1f), 0, "$4015 channel disable clears status")

apu.frame_irq_clock = 0
apu.frame_irq_repeat = 0
apu:poke_4017(0x4017, 0)
eq(irq_calls, 1, "$4017 services a due frame IRQ")

-- Reset must clear the actual sample-phase accumulator (rate_counter), not
-- the misspelled unused cycles_ratecounter field, and discard stale output.
apu.rate_counter = 12345
apu.output = { 0.25, 0.5 }
apu.buffer = { 0.75 }
apu:reset(false)
eq(apu.rate_counter, 0, "APU reset clears sample phase")
eq(#apu.output, 0, "APU reset clears queued output")
eq(#apu.buffer, 0, "APU reset clears buffered samples")

-- Changing the DMC rate must first bring the APU up to the current write
-- timestamp, so old elapsed time is processed with the old period.
local dmc_update_calls = 0
local timed_dmc = DMC:new({}, {
    update = function()
        dmc_update_calls = dmc_update_calls + 1
    end
})
timed_dmc:poke_0(0x4010, 0x0f)
eq(dmc_update_calls, 1, "DMC rate register synchronizes APU")

-- The frontend consumes one completed frame of audio exactly once.
apu.output = { 0.125, 0.25, 0.5 }
local frame_samples = apu:take_output()
eq(#frame_samples, 3, "APU exposes completed frame samples")
near(frame_samples[1], 0.125, 1e-12, "APU first output sample")
eq(#apu.output, 0, "APU output queue is detached after consumption")
eq(#apu:take_output(), 0, "APU does not replay consumed samples")


-- Audio output must contain only samples whose rational sample-clock edges
-- have elapsed. Do not pad every frame to settings_rate / 60.
do
    local exact_apu = {
        settings_rate = 44100,
        cpu = { current_clock = function() return 100 end },
        fixed_clock = 1,
        rate_counter = 0,
        rate_clock = 10,
        frame_counter = 1000,
        buffer = {},
        output = {},
        mixer = { sample = function() return 0.25 end }
    }
    APU.flush_sound(exact_apu)
    eq(#exact_apu.output, 10, "audio flush emits only elapsed sample-clock edges")
    eq(exact_apu.rate_counter, 100, "audio sample phase advances exactly to frame timestamp")
    eq(#exact_apu.buffer, 0, "audio flush transfers and clears the pending buffer")
end

-- Reads from write-only APU registers must not force a synthetic $40 onto
-- the CPU data bus. Use the real APU register mappings and CPU:fetch path.
do
    local bus_cpu = CPU:new({ loglevel = 0 })
    local bus_apu = APU:new({}, bus_cpu)
    bus_apu:reset_mapping()

    local write_only_registers = { 0x4000, 0x4001, 0x4008, 0x4010, 0x4013 }
    for i = 1, #write_only_registers do
        local address = write_only_registers[i]
        local expected = bit.band(0xa5 + i * 7, 0xff)
        bus_cpu.data_bus = expected
        eq(bus_cpu:fetch(address), expected,
            string.format("read from write-only APU register $%04X preserves CPU open bus", address))
        eq(bus_cpu.data_bus, expected,
            string.format("write-only APU register $%04X does not drive CPU data bus", address))
    end
end

print("APU core regression tests passed")
