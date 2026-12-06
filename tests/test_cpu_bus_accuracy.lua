-- Bus-order regressions for 6502 control-flow instructions.
-- Run from the repository root with LuaJIT:
--   luajit tests/test_cpu_bus_accuracy.lua

bit = require("bit")
dofile("utils.lua")
dofile("cpu.lua")

local function eq(actual, expected, label)
    assert(actual == expected, string.format("%s: expected %s, got %s",
        label, tostring(expected), tostring(actual)))
end

local cpu = CPU:new({ loglevel = 0 })
local reads = {}
local memory = {
    [0x80fe] = 0x02, -- branch displacement
    [0x80ff] = 0xea, -- sequential-PC dummy read
    [0x8001] = 0xea  -- wrong-page dummy read after crossing to $8101
}
for addr, value in pairs(memory) do
    local mapped_addr, mapped_value = addr, value
    cpu:add_mappings(mapped_addr, function()
        reads[#reads + 1] = mapped_addr
        return mapped_value
    end, CPU.UNDEFINED)
end

cpu._pc = 0x80fe
cpu.clk = 0
cpu:branch_true()
eq(cpu._pc, 0x8101, "taken branch target")
eq(table.concat(reads, ","), "33022,33023,32769",
    "taken page-crossing branch performs offset, sequential and wrong-page reads")
eq(cpu.clk, CPU.CLK[4], "taken page-crossing branch consumes four cycles")

reads = {}
cpu:add_mappings(0x9000, function() reads[#reads + 1] = 0x9000; return 0x7f end, CPU.UNDEFINED)
cpu._pc = 0x9000
cpu.clk = 0
cpu:branch_false()
eq(cpu._pc, 0x9001, "untaken branch advances past displacement")
eq(table.concat(reads, ","), "36864", "untaken branch still reads displacement")
eq(cpu.clk, CPU.CLK[2], "untaken branch consumes two cycles")

-- JSR's observable bus order is low operand, stack dummy read, then high
-- operand. The pushed return address points at the high operand.
reads = {}
cpu:add_mappings(0x8000, function() return 0x34 end, CPU.UNDEFINED)
cpu:add_mappings(0x8001, function() return 0x12 end, CPU.UNDEFINED)
local original_fetch = cpu.fetch
cpu.fetch = function(self, addr)
    reads[#reads + 1] = addr
    return original_fetch(self, addr)
end
cpu._pc = 0x8000
cpu._sp = 0xfd
cpu.clk = 0
cpu:_jsr()
eq(cpu._pc, 0x1234, "JSR target")
eq(cpu._sp, 0xfb, "JSR pushes two return bytes")
eq(cpu.ram[0x01fd], 0x80, "JSR pushes return high byte")
eq(cpu.ram[0x01fc], 0x01, "JSR pushes return low byte")
eq(table.concat(reads, ","), "32768,509,32769",
    "JSR reads low operand, stack dummy address, and high operand in order")
eq(cpu.clk, CPU.CLK[6], "JSR consumes six cycles")

-- An implied NOP must read the next PC address during its second cycle.
reads = {}
cpu:add_mappings(0xa000, function() return 0xea end, CPU.UNDEFINED)
cpu:add_mappings(0xa001, function() return 0x5c end, CPU.UNDEFINED)
cpu._pc = 0xa000
cpu.clk = 0
cpu:run_once()
eq(table.concat(reads, ","), "40960,40961", "implied NOP performs its dummy PC read")
eq(cpu.clk, CPU.CLK[2], "implied NOP consumes two cycles")

-- CPU internal data bus holds its previous value on a callback that models
-- an undriven/open-bus read, and writes drive the bus immediately.
cpu.data = 0x5a
eq(cpu:fetch(0x5000), 0x5a, "unmapped CPU address returns held data bus")
cpu:add_mappings(0x1234, function() return nil end, CPU.UNDEFINED)
eq(cpu:fetch(0x1234), 0x5a, "undriven CPU read retains data bus")
cpu:store(0x1234, 0xa7)
eq(cpu.data, 0xa7, "CPU write updates internal data bus")


-- With MMC3 PPU synchronization enabled, each real CPU bus access advances
-- the PPU to that bus-cycle edge instead of waiting for instruction end.
do
    local sync_events = {}
    local sync_cpu = CPU:new({ loglevel = 0 })
    sync_cpu.ppu_sync = true
    sync_cpu.ppu = {
        sync = function(_, clock)
            sync_events[#sync_events + 1] = clock
        end
    }
    map_bytes(sync_cpu, 0xb000, { 0xea, 0x5a })
    sync_cpu._pc = 0xb000
    sync_cpu:run_once()
    eq(table.concat(sync_events, ","), "12,24",
        "PPU synchronizes before each implied instruction bus access")

    sync_events = {}
    sync_cpu._bus_cycle_clock = sync_cpu.clk
    sync_cpu:store(0x5000, 0xa5)
    eq(table.concat(sync_events, ","), tostring(sync_cpu.clk + CPU.RP2A03_CC),
        "PPU synchronizes before a CPU write callback")
    sync_cpu._bus_cycle_clock = nil
end

print("CPU bus accuracy tests passed")
