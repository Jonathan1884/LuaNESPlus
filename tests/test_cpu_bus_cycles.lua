-- Cycle-level regression tests for the 2A03 bus foundation.
-- Run from the repository root with: luajit tests/test_cpu_bus_cycles.lua

bit = require("bit")
dofile("utils.lua")
dofile("cpu.lua")

local function eq(actual, expected, label)
    assert(actual == expected, string.format("%s: expected %s, got %s",
        label, tostring(expected), tostring(actual)))
end

local function make_cpu()
    local events = {}
    local cpu = CPU:new({
        loglevel = 0,
        bus_trace = function(_, kind, addr, value, clock)
            events[#events + 1] = {
                kind = kind, addr = addr, value = value, clock = clock
            }
        end
    })
    return cpu, events
end

local function map_bytes(cpu, start, bytes)
    for i = 1, #bytes do
        local value = bytes[i]
        cpu:add_mappings(start + i - 1, function() return value end, CPU.UNDEFINED)
    end
end

local function check_read(event, addr, clock, label)
    eq(event.kind, "read", label .. " kind")
    eq(event.addr, addr, label .. " address")
    eq(event.clock, clock, label .. " clock")
end

-- Implied instructions perform a real second-cycle read from the next PC.
do
    local cpu, events = make_cpu()
    map_bytes(cpu, 0x8000, { 0xaa, 0xea })
    cpu._pc = 0x8000
    cpu._a = 0x42
    cpu:run_once()

    eq(#events, 2, "TAX bus event count")
    check_read(events[1], 0x8000, 12, "TAX opcode fetch")
    check_read(events[2], 0x8001, 24, "TAX dummy read")
    eq(cpu._x, 0x42, "TAX result")
    eq(cpu.clk, 24, "TAX two-cycle timing")
    eq(cpu.data_bus, 0xea, "TAX leaves dummy-read value on data bus")
end

-- The CPU data-bus latch survives unmapped reads and is refreshed by writes.
do
    local cpu = CPU:new({ loglevel = 0 })
    cpu.data_bus = 0xa5
    eq(cpu:fetch(0x5000), 0xa5, "unmapped read returns open bus")
    cpu:store(0x5000, 0x3c)
    eq(cpu.data_bus, 0x3c, "CPU write updates data-bus latch")
    eq(cpu:fetch(0x5001), 0x3c, "unmapped read retains last bus value")
end

-- Accumulator-mode shifts also use the two-cycle implied bus sequence.
do
    local cpu, events = make_cpu()
    map_bytes(cpu, 0x8000, { 0x0a, 0xea })
    cpu._pc = 0x8000
    cpu._a = 0x81
    cpu:run_once()
    eq(#events, 2, "ASL A bus event count")
    check_read(events[1], 0x8000, 12, "ASL A opcode")
    check_read(events[2], 0x8001, 24, "ASL A dummy read")
    eq(cpu._a, 0x02, "ASL A result")
    eq(cpu._p_c, 1, "ASL A carry")
    eq(cpu.clk, 24, "ASL A two-cycle timing")
end

-- A non-taken branch consumes only its opcode and displacement cycles.
do
    local cpu, events = make_cpu()
    map_bytes(cpu, 0x8000, { 0xd0, 0x02, 0xea })
    cpu._pc = 0x8000
    cpu._p_nz = 0
    cpu:run_once()
    eq(#events, 2, "not-taken branch bus event count")
    check_read(events[1], 0x8000, 12, "not-taken branch opcode")
    check_read(events[2], 0x8001, 24, "not-taken branch displacement")
    eq(cpu._pc, 0x8002, "not-taken branch sequential PC")
    eq(cpu.clk, 24, "not-taken branch timing")
end

-- Taken branch: opcode, displacement, then sequential-PC dummy read.
do
    local cpu, events = make_cpu()
    map_bytes(cpu, 0x8000, { 0xd0, 0x02, 0xea, 0xea, 0xea })
    cpu._pc = 0x8000
    cpu._p_nz = 1
    cpu:run_once()

    eq(#events, 3, "taken branch bus event count")
    check_read(events[1], 0x8000, 12, "branch opcode")
    check_read(events[2], 0x8001, 24, "branch displacement")
    check_read(events[3], 0x8002, 36, "branch dummy read")
    eq(cpu._pc, 0x8004, "taken branch target")
    eq(cpu.clk, 36, "taken branch timing")
end

-- A page-crossing branch performs the extra wrong-page read.
do
    local cpu, events = make_cpu()
    map_bytes(cpu, 0x80fd, { 0xd0, 0x02 })
    cpu:add_mappings(0x80ff, function() return 0xea end, CPU.UNDEFINED)
    cpu:add_mappings(0x8001, function() return 0xea end, CPU.UNDEFINED)
    cpu._pc = 0x80fd
    cpu._p_nz = 1
    cpu:run_once()

    eq(#events, 4, "cross-page branch bus event count")
    check_read(events[1], 0x80fd, 12, "cross-page branch opcode")
    check_read(events[2], 0x80fe, 24, "cross-page branch displacement")
    check_read(events[3], 0x80ff, 36, "cross-page sequential dummy read")
    check_read(events[4], 0x8001, 48, "cross-page wrong-page read")
    eq(cpu._pc, 0x8101, "cross-page branch target")
    eq(cpu.clk, 48, "cross-page branch timing")
end

-- JSR's stack dummy read and return-address writes occur in hardware order.
do
    local cpu, events = make_cpu()
    map_bytes(cpu, 0x8000, { 0x20, 0x34, 0x12 })
    cpu._pc = 0x8000
    cpu._sp = 0xfd
    cpu:run_once()

    eq(#events, 6, "JSR bus event count")
    check_read(events[1], 0x8000, 12, "JSR opcode")
    check_read(events[2], 0x8001, 24, "JSR target low")
    check_read(events[3], 0x01fd, 36, "JSR stack dummy read")
    eq(events[4].kind, "write", "JSR return high write kind")
    eq(events[4].addr, 0x01fd, "JSR return high address")
    eq(events[4].value, 0x80, "JSR return high value")
    eq(events[4].clock, 48, "JSR return high clock")
    eq(events[5].kind, "write", "JSR return low write kind")
    eq(events[5].addr, 0x01fc, "JSR return low address")
    eq(events[5].value, 0x02, "JSR return low value")
    eq(events[5].clock, 60, "JSR return low clock")
    check_read(events[6], 0x8002, 72, "JSR target high")
    eq(cpu._pc, 0x1234, "JSR target")
    eq(cpu._sp, 0xfb, "JSR stack pointer")
    eq(cpu.ram[0x01fd], 0x80, "JSR stacked return high")
    eq(cpu.ram[0x01fc], 0x02, "JSR stacked return low")
    eq(cpu.clk, 72, "JSR six-cycle timing")
end

-- Removing the obsolete vector-read JAM helpers must not affect the real
-- undocumented JAM/KIL opcode handler.
do
    local cpu = CPU:new({ loglevel = 0 })
    cpu._pc = 0x8001
    cpu:_jam()
    eq(cpu._pc, 0x8000, "JAM handler locks PC to the opcode")
    eq(cpu.jammed, true, "JAM handler enters halted state")
end

-- Debug execution must report a missing opcode handler cleanly, just like
-- the normal execution path, rather than indexing nil and throwing a vague error.
do
    local cpu = CPU:new({ loglevel = 0 })
    map_bytes(cpu, 0x8000, { 0x02 })
    cpu._pc = 0x8000
    cpu.dbgPrintState = function() end
    local saved = CPU.DISPATCH[0x02]
    CPU.DISPATCH[0x02] = nil
    local ok, err = pcall(function() cpu:_run_once_dbg() end)
    CPU.DISPATCH[0x02] = saved
    eq(ok, false, "debug runner rejects missing opcode handler")
    assert(tostring(err):find("Unimplemented 2A03 opcode $02 at $8000", 1, true),
        "debug runner should report opcode and address")
    eq(cpu._bus_cycle_clock, nil, "debug runner clears bus-cycle clock on dispatch error")
end

print("CPU bus-cycle foundation tests passed")
