-- Regression tests for 2A03 unstable stores (AHX/SHX/SHY/TAS).
-- Run from the repository root: luajit tests/test_cpu_unstable_stores.lua

bit = require("bit")
dofile("utils.lua")
dofile("cpu.lua")

local function eq(actual, expected, label)
    assert(actual == expected, string.format("%s: expected $%04X, got $%04X",
        label, expected, actual))
end

local function run_case(opcode, mode, crossing)
    local events = {}
    local cpu = CPU:new({
        loglevel = 0,
        bus_trace = function(_, kind, addr, value)
            events[#events + 1] = { kind = kind, addr = addr, value = value }
        end
    })

    local bytes
    local pointer_low, pointer_high
    if mode == "indirect_y" then
        bytes = { opcode, 0x40 }
        pointer_low = crossing and 0xff or 0x00
        pointer_high = 0x12
        cpu:add_mappings(0x0040, function() return pointer_low end, CPU.UNDEFINED)
        cpu:add_mappings(0x0041, function() return pointer_high end, CPU.UNDEFINED)
    else
        bytes = { opcode, crossing and 0xff or 0x00, 0x12 }
    end

    for i = 1, #bytes do
        local address, value = 0x8000 + i - 1, bytes[i]
        cpu:add_mappings(address, function() return value end, CPU.UNDEFINED)
    end

    cpu._pc = 0x8000
    cpu._a = 0xff
    cpu._x = 0x0f
    cpu._y = 0x01
    cpu._sp = 0xfd

    cpu:run_once()

    local expected_value = 0x03 -- (base high $12 + 1) AND source register
    local expected_address = crossing and 0x0300 or 0x1201
    local store
    for i = 1, #events do
        if events[i].kind == "write" then store = events[i] end
    end
    assert(store, string.format("$%02X did not perform a write", opcode))
    eq(store.addr, expected_address, string.format("$%02X final write address", opcode))
    assert(store.value == expected_value, string.format(
        "$%02X write data: expected $%02X, got $%02X",
        opcode, expected_value, store.value))

    if crossing then
        local dummy_address = 0x1200
        local found_dummy = false
        for i = 1, #events do
            if events[i].kind == "read" and events[i].addr == dummy_address then
                found_dummy = true
            end
        end
        assert(found_dummy, string.format("$%02X missing wrong-page dummy read", opcode))
    end

    if opcode == 0x9b then
        assert(cpu._sp == 0x0f, "TAS must copy A AND X into stack pointer")
    end
end

-- AHX (SHA), absolute,Y and indirect,Y.
run_case(0x9f, "absolute", true)
run_case(0x9f, "absolute", false)
run_case(0x93, "indirect_y", true)
run_case(0x93, "indirect_y", false)

-- TAS (SHS), absolute,Y.
run_case(0x9b, "absolute", true)
run_case(0x9b, "absolute", false)

-- SHY absolute,X and SHX absolute,Y.
run_case(0x9c, "absolute", true)
run_case(0x9c, "absolute", false)
run_case(0x9e, "absolute", true)
run_case(0x9e, "absolute", false)

print("CPU unstable-store regression tests passed")
