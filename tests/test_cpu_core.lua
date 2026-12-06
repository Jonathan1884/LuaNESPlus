-- Focused regression tests for CPU core invariants.
-- Run with LuaJIT from the repository root: luajit tests/test_cpu_core.lua

bit = require("bit")
dofile("utils.lua")
dofile("cpu.lua")

local function eq(actual, expected, label)
    assert(actual == expected, string.format("%s: expected %s, got %s",
        label, tostring(expected), tostring(actual)))
end

local cpu = CPU:new({ loglevel = 0 })

-- Internal RAM is mirrored at every 2 KiB boundary; peek_ram must use the
-- same RAM-size constant as the mapper and must not reference an undefined name.
eq(cpu:peek_ram(0), 0xff, "RAM peek at zero")
eq(cpu:peek_ram(0x0800), 0xff, "RAM peek mirror")

-- The CPU data bus is 8-bit and all bus addresses wrap to 16 bits.
local stored_value
cpu:add_mappings(0x1234, function() return 0x5a end, function(_addr, value)
    stored_value = value
end)
eq(cpu:fetch(0x11234), 0x5a, "fetch wraps bus address")
cpu:store(0x11234, 0x1ff)
eq(stored_value, 0xff, "store wraps address and masks data")


-- CPU program counter wraps at the 16-bit address-bus boundary.
cpu:add_mappings(0xffff, function() return 0xea end, CPU.UNDEFINED)
cpu._pc = 0xffff
cpu:run_once()
eq(cpu._pc, 0x0000, "PC wrap after opcode at $FFFF")

-- Reset must clear execution and interrupt state even after the CPU has run.
cpu.clk = 1234
cpu.clk_total = 5678
cpu.clk_frame = 99
cpu.clk_target = 77
cpu.clk_nmi = 10
cpu.clk_irq = 20
cpu.irq_flags = CPU.IRQ_EXT + CPU.IRQ_DMC
cpu.jammed = true
cpu:reset()
eq(cpu.clk, 0, "reset clock")
eq(cpu.clk_total, 0, "reset total clock")
eq(cpu.clk_frame, 0, "reset frame clock")
eq(cpu.clk_target, 0, "reset target clock")
eq(cpu.clk_nmi, CPU.FOREVER_CLOCK, "reset NMI schedule")
eq(cpu.clk_irq, CPU.FOREVER_CLOCK, "reset IRQ schedule")
eq(cpu.irq_flags, 0, "reset IRQ flags")
eq(cpu.jammed, false, "reset jam state")

-- SEI masks IRQs; it must not enter the IRQ handler synchronously.
cpu.irq_flags = CPU.IRQ_EXT
cpu._p_i = 0
cpu.clk_irq = 123
local pc_before_sei = cpu._pc
cpu:_sei()
eq(cpu._p_i, 0x04, "SEI sets interrupt-disable flag")
eq(cpu.clk_irq, CPU.FOREVER_CLOCK, "SEI cancels scheduled IRQ")
eq(cpu._pc, pc_before_sei, "SEI does not dispatch IRQ immediately")

-- PLP changing I from clear to set must mask, not dispatch, a pending IRQ.
cpu._sp = 0xfc
cpu.ram[0x01fd] = 0x04
cpu._p_i = 0
cpu.irq_flags = CPU.IRQ_EXT
cpu.clk_irq = 123
local pc_before_plp = cpu._pc
cpu:_plp()
eq(cpu._p_i, 0x04, "PLP restores interrupt-disable flag")
eq(cpu.clk_irq, CPU.FOREVER_CLOCK, "PLP masks pending IRQ")
eq(cpu._pc, pc_before_plp, "PLP does not dispatch masked IRQ")

-- JAM/KIL locks instruction execution. The scheduler may advance clocks,
-- but the opcode at the jammed PC must never execute.
cpu.jammed = true
cpu._pc = 0x1234
cpu.clk = 10
cpu.clk_target = 24
cpu.opcode = nil
cpu.run_once(cpu)
eq(cpu._pc, 0x1234, "JAM holds program counter")
eq(cpu.opcode, nil, "JAM does not fetch another opcode")
eq(cpu.clk, 24, "JAM advances to scheduler boundary")

-- Partial configuration tables must still be safe for CPU:run().
local configured_cpu = CPU:new({ pc = 0x8000 })
eq(configured_cpu.conf.loglevel, 0, "default log level")

-- A debugger/configured entry point is also constrained to the 16-bit PC.
local boot_cpu = CPU:new({ loglevel = 0, pc = 0x12345 })
boot_cpu:boot()
eq(boot_cpu._pc, 0x2345, "boot PC is 16-bit")

-- PPU synchronization is selected per CPU, not through shared class state.
local cpu_a = CPU:new({ loglevel = 0 })
local cpu_b = CPU:new({ loglevel = 0 })
local sync_calls = 0
cpu_a:add_mappings(0x8000, function() return 0xea end, CPU.UNDEFINED)
cpu_b:add_mappings(0x8000, function() return 0xea end, CPU.UNDEFINED)
cpu_a._pc = 0x8000
cpu_b._pc = 0x8000
cpu_a.ppu_sync = true
cpu_a.ppu = {
    sync = function(_, clock)
        sync_calls = sync_calls + 1
        eq(clock, 24, "PPU sync receives executed CPU clock")
    end
}
cpu_a:run()
eq(sync_calls, 1, "PPU sync enabled on first CPU")
cpu_b:run()
eq(sync_calls, 1, "second CPU does not inherit PPU sync")

print("CPU core regression tests passed")
