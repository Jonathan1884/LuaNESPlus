-- Regression tests for 2A03 unstable stores (AHX/SHX/SHY/TAS).
-- Run from the repository root: luajit tests/test_cpu_unstable_stores.lua

bit = require("bit")
local band = bit.band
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
    local flags_before = cpu:flags_pack()

    cpu:run_once()

    -- The masked data comes from a different source for each opcode:
    -- AHX = A & X, TAS = (A & X) copied to SP, SHX = X, SHY = Y.
    -- The unindexed base high byte is $12, so the mask is $13.
    local expected_value
    if opcode == 0x9f or opcode == 0x93 then
        expected_value = band(band(cpu._a, cpu._x), 0x13)
    elseif opcode == 0x9b then
        expected_value = band(cpu._sp, 0x13)
    elseif opcode == 0x9e then
        expected_value = band(cpu._x, 0x13)
    elseif opcode == 0x9c then
        expected_value = band(cpu._y, 0x13)
    end
    -- During a page crossing the masked data byte is also driven onto the
    -- high address bus. SHY therefore writes to $0100 in this test, not $0300.
    local expected_address = crossing and expected_value * 0x100 or 0x1201
    local store
    local write_count = 0
    for i = 1, #events do
        if events[i].kind == "write" then
            store = events[i]
            write_count = write_count + 1
        end
    end
    assert(store, string.format("$%02X did not perform a write", opcode))
    assert(write_count == 1, string.format("$%02X should perform exactly one final write", opcode))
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

    assert(cpu:flags_pack() == flags_before,
        string.format("$%02X must not modify processor flags", opcode))
    if opcode == 0x9b then
        assert(cpu._sp == 0x0f, "TAS must copy A AND X into stack pointer")
    else
        assert(cpu._a == 0xff and cpu._x == 0x0f and cpu._y == 0x01,
            string.format("$%02X must not modify A, X, or Y", opcode))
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
